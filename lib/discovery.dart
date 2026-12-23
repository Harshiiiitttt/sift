import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sqflite/sqflite.dart';
import 'analysis.dart';
import 'gallery.dart';
import 'store.dart';

enum SmartMode {
  screenshots(
    'Screenshots',
    'Sort by text on your device',
    LucideIcons.scanLine,
  ),
  duplicates(
    'Duplicate photos & videos',
    'Compare identical file contents',
    LucideIcons.copy,
  ),
  similar(
    'Similar photos',
    'Compare lookalikes side by side',
    LucideIcons.galleryHorizontalEnd,
  ),
  blur('Blurry photos', 'Check for soft focus', LucideIcons.focus);

  const SmartMode(this.title, this.hint, this.icon);
  final String title, hint;
  final IconData icon;
}

const largeFeed = 'Large files · 50 MB+';
const blurFeed = 'Potentially blurry';
SmartMode? modeFor(String? feed) => feed == null || feed == largeFeed
    ? null
    : feed == blurFeed
    ? SmartMode.blur
    : SmartMode.screenshots;

// One work queue per catalog. A visible category takes priority over warmup.
class Discovery extends ChangeNotifier {
  Discovery(this.s);
  final Sift s;
  final groups = {
    for (final mode in SmartMode.values) mode: <String, List<Media>>{},
  };
  final _active = <Object, SmartMode>{};
  final _dirty = <String, RowData>{};
  Future<void> _flush() async {
    if (_dirty.isEmpty) return;
    final pending = Map.of(_dirty);
    final batch = s.db.batch();
    for (final row in pending.values) {
      batch.insert('scans', row, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
    for (final e in pending.entries) {
      if (identical(_dirty[e.key], e.value)) _dirty.remove(e.key);
    }
  }

  final _cache = <String, RowData>{};
  final _sizes = <int, List<Media>>{};
  final _visual = SimilarIndex();
  final _todo = {for (final mode in SmartMode.values) mode: <Media>[]};
  final _position = <SmartMode, int>{}, _errors = <SmartMode, int>{};
  final _seen = <String>{};
  List<Media>? _library;
  int _read = 0, _epoch = 0, _warmLimit = 0, _photos = 0;
  bool suspendWarmup = false;
  bool _running = false, _enabled = false, paused = false;
  String? error;
  int failed(SmartMode m) => _errors[m] ?? 0;
  bool busy(SmartMode m) =>
      error == null &&
      (s.loading ||
          _read < s.media.length ||
          (_position[m] ?? 0) < _todo[m]!.length ||
          (_running && _dirty.isNotEmpty));
  void start() {
    if (_enabled) return;
    _enabled = true;
    s.addListener(wake);
    wake();
  }

  void watch(Object owner, SmartMode mode) {
    _active[owner] = mode;
    error = null;
    wake();
  }

  void leave(Object owner) => _active.remove(owner);
  void clear() {
    _epoch++;
    _read = 0;
    _warmLimit = 0;
    _photos = 0;
    _library = null;
    _cache.clear();
    _dirty.clear();
    _sizes.clear();
    _seen.clear();
    _visual.clear();
    _position.clear();
    _errors.clear();
    for (final g in groups.values) {
      g.clear();
    }
    for (final q in _todo.values) {
      q.clear();
    }
  }

  @override
  void dispose() {
    s.removeListener(wake);
    _enabled = false;
    _epoch++;
    super.dispose();
  }

  void wake() {
    if (!_enabled || paused || s.deleting) return;
    if (!s.access) {
      if (_library != null) clear();
      return;
    }
    if (_library != null && !identical(_library, s.media)) clear();
    _library = s.media;
    if (_running) return;
    final m = _next;
    if (_read >= s.media.length && m == null && _dirty.isEmpty) return;
    if (_active.isEmpty && suspendWarmup) return;
    _running = true;
    scheduleMicrotask(_pump);
  }

  void handoff(List<Media> prior, List<Media> next) {
    if (identical(_library, prior)) _library = next;
  }

  SmartMode? get _next {
    final mode = _active.values.lastOrNull ?? SmartMode.blur;
    final n = _position[mode] ?? 0;
    if (_active.isEmpty && (suspendWarmup || n >= _warmLimit)) return null;
    return n < _todo[mode]!.length ? mode : null;
  }

  void _add(SmartMode mode, String key, Media m) =>
      (groups[mode]![key] ??= []).add(m);
  void _accept(Media m, RowData row) {
    final hash = row['visual'] as int?;
    if (hash != null) {
      if ((row['focus'] as num) < 85) _add(SmartMode.blur, blurFeed, m);
      final anchor = _visual.add(m.key, hash);
      if (anchor != null) {
        (groups[SmartMode.similar]![anchor] ??= [s.byKey[anchor]!]).add(m);
      }
    }
    if (row['hash'] != null) {
      _add(SmartMode.duplicates, row['hash'] as String, m);
    }
    if (row['category'] != null) {
      _add(SmartMode.screenshots, row['category'] as String, m);
    }
  }

  void _candidate(Media m) {
    if (_cache[m.scanKey]?['hash'] == null && _seen.add(m.key)) {
      _todo[SmartMode.duplicates]!.add(m);
    }
  }

  void _enqueue(Media m) {
    final row = _cache[m.scanKey] ?? {};
    _accept(m, row);
    if (!m.video && _photos++ < 20 && row['visual'] == null) {
      _warmLimit++;
    }
    if (!m.video && row['visual'] == null) {
      _todo[SmartMode.blur]!.add(m);
      _todo[SmartMode.similar]!.add(m);
    }
    if (m.screenshot && row['category'] == null) {
      _todo[SmartMode.screenshots]!.add(m);
    }
    final peers = _sizes[m.size] ??= [];
    if (m.size == 0 && peers.isEmpty) {
      for (final list in _sizes.values) {
        for (final item in list) {
          _candidate(item);
        }
      }
    }
    if (peers.length == 1) _candidate(peers.first);
    if (peers.isNotEmpty || _sizes.containsKey(0)) _candidate(m);
    peers.add(m);
  }

  Future<RowData> _analyze(Media m, SmartMode mode) async {
    if (mode == SmartMode.duplicates) {
      final f = await m.file(original: true);
      if (f == null) throw StateError('Unavailable');
      return {'hash': await compute(fileDigest, f.path)};
    }
    final ocr = mode == SmartMode.screenshots;
    final data = await m.thumbnail(ocr ? 1280 : 320);
    if (data == null) throw StateError('Unavailable');
    if (ocr) {
      final text = await device.invokeMethod<String>('read', data);
      return {'category': classify('${m.title}\n${text ?? ""}')};
    }
    final info = await compute(features, data);
    return {'visual': info.hash, 'focus': info.focus};
  }

  Future<void> _pump() async {
    final epoch = _epoch;
    final timer = Stopwatch()..start();
    bool first = true;
    try {
      while (epoch == _epoch &&
          _enabled &&
          !paused &&
          !s.deleting &&
          s.access &&
          (_active.isNotEmpty || !suspendWarmup)) {
        if (_read < s.media.length) {
          final page = s.media.skip(_read).take(_read == 0 ? 40 : 240).toList();
          final rows = await s.db.query(
            'scans',
            where: 'media IN (${List.filled(page.length, "?").join(",")})',
            whereArgs: page.map((m) => m.scanKey).toList(),
          );
          if (epoch != _epoch) break;
          for (final row in rows) {
            _cache[row['media'] as String] = row;
          }
          for (final item in page) {
            _enqueue(item);
          }
          _read += page.length;
        } else {
          final mode = _next;
          if (mode == null) break;
          final i = _position[mode] ?? 0;
          final item = _todo[mode]![i];
          final key = item.scanKey;
          final column = switch (mode) {
            SmartMode.duplicates => 'hash',
            SmartMode.screenshots => 'category',
            _ => 'visual',
          };
          if (_cache[key]?[column] == null) {
            try {
              final part = await _analyze(item, mode);
              if (epoch != _epoch) break;
              final row = {'media': key, ...?_cache[key], ...part};
              _dirty[key] = row;
              _cache[key] = row;
              _accept(item, part);
            } catch (_) {
              if (epoch != _epoch) break;
              _errors[mode] = failed(mode) + 1;
            }
          }
          _position[mode] = i + 1;
        }
        if (_dirty.length >= 12 || timer.elapsedMilliseconds >= 180) {
          await _flush();
        }
        if (first || timer.elapsedMilliseconds >= 180) {
          first = false;
          timer.reset();
          notifyListeners();
        }
        await Future<void>.delayed(Duration.zero);
      }
      if (epoch == _epoch) await _flush();
    } catch (_) {
      error = 'Analysis interrupted. Reopen this category to retry.';
    } finally {
      _running = false;
      if (_enabled) {
        notifyListeners();
        if (error == null) wake();
      }
    }
  }
}
