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

// One work queue per catalog. A visible category takes priority over warmup,
// which prepares every category at a gentle pace while nothing is open.
class Discovery extends ChangeNotifier {
  Discovery(this.s);
  final Sift s;
  // A blur scan also stores the fingerprints used to find similar photos.
  static const _warmup = [
    SmartMode.blur,
    SmartMode.screenshots,
    SmartMode.duplicates,
  ];
  static const _rest = Duration(milliseconds: 32);
  // Long enough to cover a fling or a transition after the finger lifts.
  static const _quiet = Duration(milliseconds: 1800);
  // Results are announced in batches, at most this often while a scan runs.
  static const _batch = 300;
  final _announced = Stopwatch();
  final _touched = Stopwatch();
  void touch() => _touched
    ..reset()
    ..start();
  Duration get _untilQuiet =>
      _touched.isRunning ? _quiet - _touched.elapsed : Duration.zero;
  // Lets totals be reused until the results change.
  int version = 0;
  @override
  void notifyListeners() {
    version++;
    super.notifyListeners();
  }

  Future<FeatureWorker>? _worker;
  void _closeWorker() {
    _worker?.then((w) => w.close(), onError: (_) {});
    _worker = null;
    _parked.clear();
  }

  static String _column(SmartMode mode) => switch (mode) {
    SmartMode.duplicates => 'hash',
    SmartMode.screenshots => 'category',
    SmartMode.blur || SmartMode.similar => 'visual',
  };
  final groups = {
    for (final mode in SmartMode.values) mode: <String, List<Media>>{},
  };
  final _active = <Object, SmartMode>{};
  final _dirty = <String, RowData>{};
  final _unsaved = <String>{};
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
    if (_dirty.isEmpty) _unsaved.clear();
  }

  final _cache = <String, RowData>{};
  final _sizes = <int, List<Media>>{};
  final _visual = SimilarIndex();
  final _todo = {for (final mode in SmartMode.values) mode: <Media>[]};
  final _position = <SmartMode, int>{}, _errors = <SmartMode, int>{};
  final _seen = <String>{}, _unreadable = <String>{};
  // Files that can only be compared because another size is unknown. They are
  // hashed when Duplicates is opened, never during warmup.
  final _unsized = <String, Media>{};
  // Work interrupted by an opened category, picked up again later.
  final _parked = <String, Future<RowData>>{};
  Completer<void>? _pause;
  Timer? _resting;
  List<Media>? _library;
  int _read = 0, _epoch = 0;
  bool suspendWarmup = false;
  bool _running = false, _enabled = false, paused = false;
  String? error;
  int failed(SmartMode m) => _errors[m] ?? 0;
  // How sharp a photo measured, higher being sharper. Null until it is scanned.
  double? sharpness(Media m) =>
      (_cache[m.scanKey]?['focus'] as num?)?.toDouble();
  bool busy(SmartMode m) =>
      error == null &&
      (s.loading ||
          _read < s.media.length ||
          _waiting(m) ||
          (m == SmartMode.duplicates && _unsized.isNotEmpty) ||
          (_running && _unsaved.contains(_column(m))));
  bool _waiting(SmartMode m) => (_position[m] ?? 0) < _todo[m]!.length;
  void start() {
    if (_enabled) return;
    _enabled = true;
    s.addListener(wake);
    wake();
  }

  void watch(Object owner, SmartMode mode) {
    _active[owner] = mode;
    error = null;
    _interrupt();
    wake();
  }

  void leave(Object owner) {
    if (_active.remove(owner) != null) wake();
  }

  void _interrupt() {
    _resting?.cancel();
    _resting = null;
    final pause = _pause;
    _pause = null;
    if (pause != null && !pause.isCompleted) pause.complete();
  }

  // Rests between background items, ending early if a category is opened.
  Future<void> _breathe() {
    final pause = _pause = Completer<void>();
    final wait = _untilQuiet;
    _resting = Timer(wait > _rest ? wait : _rest, _interrupt);
    return pause.future;
  }

  void clear() {
    _epoch++;
    _read = 0;
    _library = null;
    _cache.clear();
    _dirty.clear();
    _unsaved.clear();
    _unreadable.clear();
    _unsized.clear();
    _parked.clear();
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
    _interrupt();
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
    final m = _next();
    if (_read >= s.media.length && m == null && _dirty.isEmpty) return;
    if (_active.isEmpty && suspendWarmup) return;
    _running = true;
    scheduleMicrotask(_pump);
  }

  void handoff(List<Media> prior, List<Media> next) {
    if (identical(_library, prior)) _library = next;
  }

  SmartMode? _next() {
    final mode = _active.values.lastOrNull;
    if (mode == null) {
      return suspendWarmup ? null : _warmup.where(_waiting).firstOrNull;
    }
    if (mode == SmartMode.duplicates && _unsized.isNotEmpty) {
      for (final m in _unsized.values.toList()) {
        _candidate(m);
      }
      _unsized.clear();
    }
    return _waiting(mode) ? mode : null;
  }

  // Blurry and Similar share one analysis, so finishing it advances both.
  void _advance(SmartMode mode) {
    _position[mode] = (_position[mode] ?? 0) + 1;
    if (_column(mode) != 'visual') return;
    for (final twin in const [SmartMode.blur, SmartMode.similar]) {
      final queue = _todo[twin]!;
      int n = _position[twin] ?? 0;
      while (n < queue.length &&
          (_unreadable.contains(queue[n].scanKey) ||
              _cache[queue[n].scanKey]?['visual'] != null)) {
        n++;
      }
      _position[twin] = n;
    }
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

  void _candidate(Media m, {bool unsized = false}) {
    if (_cache[m.scanKey]?['hash'] != null || _seen.contains(m.key)) return;
    if (unsized) {
      _unsized[m.key] = m;
    } else {
      _unsized.remove(m.key);
      _seen.add(m.key);
      _todo[SmartMode.duplicates]!.add(m);
    }
  }

  void _enqueue(Media m) {
    final row = _cache[m.scanKey] ?? {};
    _accept(m, row);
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
          _candidate(item, unsized: true);
        }
      }
    }
    if (m.size != 0 && peers.isNotEmpty) {
      if (peers.length == 1) _candidate(peers.first);
      _candidate(m);
    } else if (_sizes.containsKey(0)) {
      _candidate(m, unsized: true);
    }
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
    final info = await (await (_worker ??= FeatureWorker.start())).read(data);
    return {'visual': info.hash, 'focus': info.focus};
  }

  // Returns null when an opened category should run before this item.
  Future<RowData?> _work(Media m, SmartMode mode, bool warming) async {
    final id = '${_column(mode)}/${m.scanKey}';
    final work = _parked.remove(id) ?? _analyze(m, mode);
    if (!warming) return work;
    final pause = _pause = Completer<void>();
    final epoch = _epoch;
    final part = await Future.any<RowData?>([
      work,
      pause.future.then((_) => null),
    ]);
    if (part != null || epoch != _epoch) return part;
    final urgent = _active.values.lastOrNull;
    if (urgent != null && _column(urgent) == _column(mode)) return work;
    _parked[id] = work;
    return null;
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
        final warming = _active.isEmpty;
        bool analyzed = false;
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
          final mode = _next();
          if (mode == null) break;
          final item = _todo[mode]![_position[mode] ?? 0];
          final key = item.scanKey;
          final column = _column(mode);
          if (_cache[key]?[column] == null) {
            analyzed = true;
            try {
              final part = await _work(item, mode, warming);
              if (epoch != _epoch) break;
              if (part == null) continue;
              final row = {'media': key, ...?_cache[key], ...part};
              _dirty[key] = row;
              _unsaved.add(column);
              _cache[key] = row;
              _accept(item, part);
            } catch (_) {
              if (epoch != _epoch) break;
              _errors[mode] = failed(mode) + 1;
              if (column == 'visual') {
                _unreadable.add(key);
                final twin = mode == SmartMode.blur
                    ? SmartMode.similar
                    : SmartMode.blur;
                _errors[twin] = failed(twin) + 1;
              }
            }
          }
          _advance(mode);
        }
        // Repaint less often when nobody is waiting for the results.
        final due = timer.elapsedMilliseconds >= (warming ? 1000 : _batch);
        if (_dirty.length >= 12 || due) await _flush();
        // A scan can stop and start many times a second, so the first result
        // of a run also waits its turn.
        final early =
            _announced.isRunning && _announced.elapsedMilliseconds < _batch;
        if (due || first && !early) {
          first = false;
          timer.reset();
          _announced
            ..reset()
            ..start();
          notifyListeners();
        }
        if (epoch != _epoch) break;
        if (analyzed && warming && _active.isEmpty) {
          do {
            await _breathe();
          } while (epoch == _epoch &&
              _active.isEmpty &&
              !paused &&
              _untilQuiet > Duration.zero);
        } else {
          await Future<void>.delayed(Duration.zero);
        }
      }
      if (epoch == _epoch) await _flush();
    } catch (_) {
      error = 'Analysis interrupted. Reopen this category to retry.';
    } finally {
      _running = false;
      _closeWorker();
      if (_enabled) {
        notifyListeners();
        if (error == null) wake();
      }
    }
  }
}
