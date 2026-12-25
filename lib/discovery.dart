import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sqflite/sqflite.dart';
import 'analysis.dart';
import 'gallery.dart';
import 'store.dart';
import 'thumbnail_cache.dart';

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
// Photos measuring less than this are offered as blurry.
const blurLimit = 85;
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
  // Duplicates go first. Few files share a size, so they are soon settled.
  static const _warmup = [
    SmartMode.duplicates,
    SmartMode.blur,
    SmartMode.screenshots,
  ];
  // A file the system never hands over must not hold up the rest.
  static const _patience = Duration(seconds: 20);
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

  // A second worker joins while somebody waits for the results.
  final _workers = <Future<FeatureWorker>>[];
  int _turn = 0;
  Future<Features> _features(Uint8List data) async {
    final wanted = _active.isEmpty ? 1 : 2;
    if (_workers.length < wanted) _workers.add(FeatureWorker.start());
    return (await _workers[_turn++ % _workers.length]).read(data);
  }

  void _closeWorkers() {
    for (final worker in _workers) {
      worker.then((w) => w.close(), onError: (_) {});
    }
    _workers.clear();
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
  // Rows already looked for in the database, found or not.
  final _looked = <String>{};
  final _sizes = <int, List<Media>>{};
  final _visual = SimilarIndex();
  final _todo = {for (final mode in SmartMode.values) mode: <Media>[]};
  final _position = <SmartMode, int>{}, _errors = <SmartMode, int>{};
  final _seen = <String>{}, _unreadable = <String>{};
  // The gallery does not know the size of these. They are measured before they
  // are compared, so one of them never means reading the whole library.
  final _measured = <String, int>{};
  // Files of one size with the same ends, which only a full read can settle.
  final _edges = <String, List<Media>>{};
  final _matched = <String>{};
  // Sizes with a full hash from before ends were compared.
  final _direct = <int>{};
  int _photos = 0, _screens = 0;
  // Work interrupted by an opened category, picked up again later.
  final _parked = <String, Future<RowData>>{};
  Completer<void>? _pause;
  Timer? _resting;
  List<Media>? _library;
  int _read = 0, _epoch = 0;
  // The gallery changed, and known results are being sorted again.
  bool _resorting = false;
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
          (_running && _unsaved.contains(_column(m))));
  bool _waiting(SmartMode m) => _left(m) > 0;
  int _left(SmartMode m) => _todo[m]!.length - (_position[m] ?? 0);
  // Files checked so far, or null until the gallery has been read.
  ({int done, int total})? progress(SmartMode m) {
    if (s.loading || _read < s.media.length) return null;
    final total = switch (m) {
      SmartMode.blur || SmartMode.similar => _photos,
      SmartMode.screenshots => _screens,
      SmartMode.duplicates => _todo[m]!.length,
    };
    return (done: total - _left(m), total: total);
  }

  void start() {
    if (_enabled) return;
    _enabled = true;
    s.addListener(_changed);
    wake();
  }

  void _changed() {
    error = null;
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
    _reset();
    _cache.clear();
    _looked.clear();
    _dirty.clear();
    _unsaved.clear();
    _measured.clear();
    _parked.clear();
    _resorting = false;
  }

  // Sorts a changed gallery again. What was learnt about each file is kept.
  void _reset() {
    _epoch++;
    _read = _photos = _screens = 0;
    _library = null;
    _unreadable.clear();
    _edges.clear();
    _matched.clear();
    _direct.clear();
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
    s.removeListener(_changed);
    _enabled = false;
    _epoch++;
    _interrupt();
    if (!_running) _closeWorkers();
    super.dispose();
  }

  void wake() {
    if (!_enabled || paused || s.deleting) return;
    if (!s.access) {
      if (_library != null) clear();
      return;
    }
    if (_library != null && !identical(_library, s.media)) {
      _reset();
      _resorting = true;
    }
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
      if ((row['focus'] as num) < blurLimit) _add(SmartMode.blur, blurFeed, m);
      final anchor = _visual.add(m.key, hash);
      if (anchor != null) {
        (groups[SmartMode.similar]![anchor] ??= [s.byKey[anchor]!]).add(m);
      }
    }
    if (row['bytes'] case final int size) {
      _measured[m.key] = size;
      if (size > 0) _peer(m, size);
    }
    if (row['edge'] != null && _seen.contains(m.key)) {
      _meet(m, row['edge'] as String);
    }
    if (row['hash'] != null) {
      _add(SmartMode.duplicates, row['hash'] as String, m);
    }
    if (row['category'] != null) {
      _add(SmartMode.screenshots, row['category'] as String, m);
    }
  }

  int _size(Media m) => m.size > 0 ? m.size : _measured[m.key] ?? 0;
  // Another file is as large as this one, so it could be a copy.
  void _candidate(Media m) {
    if (!_seen.add(m.key)) return;
    final row = _cache[m.scanKey];
    final edge = row?['edge'] as String?;
    if (row?['hash'] != null) {
      if (edge != null) {
        _meet(m, edge);
      } else if (_size(m) > wholeFile && _direct.add(_size(m))) {
        // Nothing but a full hash can be compared with this one.
        for (final peer in _sizes[_size(m)] ?? const <Media>[]) {
          if (_seen.contains(peer.key)) _match(peer);
        }
      }
    } else if (edge != null) {
      _meet(m, edge);
    } else {
      _todo[SmartMode.duplicates]!.add(m);
    }
  }

  void _meet(Media m, String edge) {
    final alike = _edges['${_size(m)}/$edge'] ??= [];
    alike.add(m);
    if (alike.length == 2) _match(alike.first);
    if (alike.length > 1 || _direct.contains(_size(m))) _match(m);
  }

  void _match(Media m) {
    if (_cache[m.scanKey]?['hash'] != null || !_matched.add(m.key)) return;
    _todo[SmartMode.duplicates]!.add(m);
  }

  void _peer(Media m, int size) {
    final peers = _sizes[size] ??= [];
    if (peers.isNotEmpty) {
      if (peers.length == 1) _candidate(peers.first);
      _candidate(m);
    }
    peers.add(m);
  }

  void _enqueue(Media m) {
    final row = _cache[m.scanKey] ?? {};
    _accept(m, row);
    if (!m.video) {
      _photos++;
      if (row['visual'] == null) {
        _todo[SmartMode.blur]!.add(m);
        _todo[SmartMode.similar]!.add(m);
      }
    }
    if (m.screenshot) {
      _screens++;
      if (row['category'] == null) _todo[SmartMode.screenshots]!.add(m);
    }
    final known = _measured[m.key];
    if (m.size > 0) {
      _peer(m, m.size);
    } else if (known == null) {
      _todo[SmartMode.duplicates]!.add(m);
    } else if (known > 0) {
      _peer(m, known);
    }
  }

  // The next thing to find out about a file, named after where it is kept.
  String _stage(Media m, SmartMode mode) {
    if (mode != SmartMode.duplicates) return _column(mode);
    final size = _size(m);
    if (size == 0) return 'bytes';
    return size > wholeFile &&
            !_matched.contains(m.key) &&
            !_direct.contains(size)
        ? 'edge'
        : 'hash';
  }

  bool _settled(Media m, String stage) => stage == 'bytes'
      ? _measured.containsKey(m.key)
      : _cache[m.scanKey]?[stage] != null;

  Future<RowData> _analyze(Media m, String stage) async {
    if (stage == 'bytes' || stage == 'edge' || stage == 'hash') {
      final f = await m.file(original: true).timeout(_patience);
      if (f == null) throw StateError('Unavailable');
      return {
        stage: switch (stage) {
          'bytes' => await f.length(),
          'edge' => await compute(fileEdges, f.path),
          _ => await compute(fileDigest, f.path),
        },
      };
    }
    final ocr = stage == 'category';
    final data = await m.thumbnail(ocr ? 1280 : 320).timeout(_patience);
    if (data == null) throw StateError('Unavailable');
    if (ocr) {
      final text = await device
          .invokeMethod<String>('read', data)
          .timeout(_patience);
      return {'category': classify('${m.title}\n${text ?? ""}')};
    }
    final info = await _features(data);
    // Blurry photos are about to be looked at, in this very size.
    if (info.focus < blurLimit) unawaited(PreviewCache.keep(m, 320, data));
    return {'visual': info.hash, 'focus': info.focus};
  }

  String _id(Media m, SmartMode mode) => '${_stage(m, mode)}/${m.scanKey}';

  // Starts on the files after the current one, while it is being read.
  void _ahead(SmartMode mode, int count) {
    final queue = _todo[mode]!;
    final from = (_position[mode] ?? 0) + 1;
    for (int i = from; i < queue.length && i < from + count; i++) {
      final m = queue[i], stage = _stage(m, mode);
      if (_settled(m, stage) || _unreadable.contains(m.scanKey)) continue;
      _parked.putIfAbsent(
        '$stage/${m.scanKey}',
        () => _analyze(m, stage)..ignore(),
      );
    }
  }

  // Whether the next file was started together with the one just finished.
  bool _underway(SmartMode mode) {
    final m = _todo[mode]!.elementAtOrNull(_position[mode] ?? 0);
    return m != null && _parked.containsKey(_id(m, mode));
  }

  // Returns null when an opened category should run before this item.
  Future<RowData?> _work(Media m, SmartMode mode, bool warming) async {
    final stage = _stage(m, mode), id = _id(m, mode);
    final work = _parked.remove(id) ?? _analyze(m, stage);
    // Photos wait mostly on the system, and long files on the disk.
    if (!warming) {
      _ahead(mode, _column(mode) == 'visual' ? 5 : 1);
    } else if (_untilQuiet <= Duration.zero && !_paired) {
      _ahead(mode, 1);
    }
    _paired = warming && !_paired;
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
    _parked[id] = work..ignore();
    return null;
  }

  // Warmup takes files two at a time, then rests.
  bool _paired = false;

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
          final keys = [
            for (final m in page)
              if (!_looked.contains(m.scanKey)) m.scanKey,
          ];
          if (keys.isNotEmpty) {
            final rows = await s.db.query(
              'scans',
              where: 'media IN (${List.filled(keys.length, "?").join(",")})',
              whereArgs: keys,
            );
            if (epoch != _epoch) break;
            for (final row in rows) {
              _cache.putIfAbsent(row['media'] as String, () => row);
            }
            _looked.addAll(keys);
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
          final column = _column(mode), stage = _stage(item, mode);
          if (!_settled(item, stage)) {
            analyzed = true;
            try {
              final part = await _work(item, mode, warming);
              if (epoch != _epoch) break;
              if (part == null) continue;
              // A measured size belongs to the gallery, not to the results.
              if (stage != 'bytes') {
                final row = {'media': key, ...?_cache[key], ...part};
                _dirty[key] = row;
                _unsaved.add(column);
                _cache[key] = row;
              }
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
        // Half-sorted results would make a full page shrink and refill.
        final sorted = _read >= s.media.length;
        final again = _resorting;
        if (sorted) _resorting = false;
        if (again ? sorted : due || first && !early) {
          first = false;
          timer.reset();
          _announced
            ..reset()
            ..start();
          notifyListeners();
        }
        if (epoch != _epoch) break;
        if (analyzed &&
            warming &&
            _active.isEmpty &&
            !_warmup.any((m) => _waiting(m) && _underway(m))) {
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
      error = 'The scan was interrupted.';
    } finally {
      _running = false;
      if (!_enabled || paused || !SmartMode.values.any(_waiting)) {
        _closeWorkers();
      }
      if (_enabled) {
        notifyListeners();
        if (error == null) wake();
      }
    }
  }
}
