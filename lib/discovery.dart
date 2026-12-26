import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:photo_manager/photo_manager.dart' show PermissionState;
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

// Every category moves ahead at once, in three lanes that share a small number
// of places: whole files, small previews, and the text in screenshots. A
// category that is open goes first, and nothing new starts while the screen is
// in use.
class Discovery extends ChangeNotifier {
  Discovery(this.s);
  final Sift s;
  // One for each kind of analysis. A preview is analysed once, for both its
  // sharpness and the fingerprint that finds photos like it.
  static const _lanes = [
    SmartMode.duplicates,
    SmartMode.blur,
    SmartMode.screenshots,
  ];
  // How many files are worked on at once in the background.
  static final _places = Platform.numberOfProcessors >= 6 ? 3 : 2;
  int _placed = 0;
  // A file the system never hands over must not hold up the rest.
  static const _patience = Duration(seconds: 20);
  static const _rest = Duration(milliseconds: 24);
  // Between other files while a category is open and has the priority.
  static const _aside = Duration(milliseconds: 160);
  // Long enough to cover a transition after the finger lifts. Scrolling counts
  // as use for as long as it lasts.
  static const _quiet = Duration(milliseconds: 1200);
  // Results are announced in batches, at most this often while a scan runs.
  static const _batch = 300;
  final _announced = Stopwatch();
  final _touched = Stopwatch();
  // The screen is in use. Background work already under way is held too.
  void touch() {
    _touched
      ..reset()
      ..start();
    if (_holding != null || _staff.isEmpty || _active.isNotEmpty) return;
    for (final worker in _staff) {
      worker.hold();
    }
    _holding = Timer(_quiet, _release);
  }

  Timer? _holding;
  void _release() {
    final wait = _untilQuiet;
    if (wait > Duration.zero && _active.isEmpty) {
      _holding = Timer(wait, _release);
      return;
    }
    _holding?.cancel();
    _holding = null;
    for (final worker in _staff) {
      worker.release();
    }
  }

  Duration get _untilQuiet =>
      _touched.isRunning ? _quiet - _touched.elapsed : Duration.zero;
  // Lets totals be reused until the results change.
  int version = 0;
  @override
  void notifyListeners() {
    version++;
    super.notifyListeners();
  }

  // The first takes previews and the second files, so that a long video never
  // stands in the way. Both take previews while somebody waits for them.
  final _workers = <int, Future<ScanWorker>>{};
  final _staff = <ScanWorker>{};
  int _turn = 0;
  Future<ScanWorker> _worker(int i) => _workers[i] ??= () async {
    final worker = await ScanWorker.start();
    _staff.add(worker);
    if (_holding != null) worker.hold();
    return worker;
  }();
  Future<Features> _features(Uint8List data) async =>
      (await _worker(_active.isEmpty ? 0 : _turn++ % 2)).read(data);

  void _closeWorkers() {
    _holding?.cancel();
    _holding = null;
    for (final worker in _workers.values) {
      worker.then((w) => w.close(), onError: (_) {});
    }
    _workers.clear();
    _staff.clear();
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
  final _saved = Stopwatch()..start();
  Future<void> _flush() async {
    _saved.reset();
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
  int _photos = 0;
  // Known by name and place alone, before any of their text has been read.
  List<Media> screens = [];
  // Work started early, or left when the gallery changed, to be picked up.
  final _parked = <String, Future<RowData>>{};
  // Lanes waiting for their next turn.
  final _resting = <Completer<void>>{};
  List<Media>? _library;
  int _read = 0, _epoch = 0;
  // The gallery changed, and known results are being sorted again.
  bool _resorting = false;
  bool suspendWarmup = false;
  bool _running = false, _enabled = false, paused = false;
  bool get running => _running;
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
      SmartMode.screenshots => screens.length,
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
    if (_holding != null) _release();
    _interrupt();
    wake();
  }

  void leave(Object owner) {
    if (_active.remove(owner) != null) wake();
  }

  void _interrupt() {
    for (final rest in _resting.toList()) {
      if (!rest.isCompleted) rest.complete();
    }
  }

  // Rests between background files, ending early if a category is opened.
  Future<void> _breathe(Duration time) async {
    final rest = Completer<void>();
    final timer = Timer(time, () {
      if (!rest.isCompleted) rest.complete();
    });
    _resting.add(rest);
    await rest.future;
    timer.cancel();
    _resting.remove(rest);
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
    _read = _photos = 0;
    screens = [];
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
    if (!_going) return;
    if (_read >= s.media.length && !_lanes.any(_due) && _dirty.isEmpty) return;
    _running = true;
    scheduleMicrotask(_pump);
  }

  void handoff(List<Media> prior, List<Media> next) {
    if (identical(_library, prior)) _library = next;
  }

  // Whether the category being looked at gets its results from this lane.
  bool _wanted(SmartMode lane) {
    final open = _active.values.lastOrNull;
    return open != null && _column(open) == _column(lane);
  }

  bool _due(SmartMode lane) =>
      _waiting(lane) && (_wanted(lane) || !suspendWarmup);
  bool get _going =>
      _enabled &&
      !paused &&
      !s.deleting &&
      s.access &&
      error == null &&
      (_active.isNotEmpty || !suspendWarmup);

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
    if (row['bytes'] case final int size) _measured[m.key] = size;
    _accept(m, row);
    if (!m.video) {
      _photos++;
      if (row['visual'] == null) {
        _todo[SmartMode.blur]!.add(m);
        _todo[SmartMode.similar]!.add(m);
      }
    }
    if (m.screenshot) {
      screens.add(m);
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
          'edge' => await (await _worker(1)).edges(f.path),
          _ => await (await _worker(1)).digest(f.path),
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

  // Sorts the next page of the gallery by what is already known about it.
  Future<void> _sort(int epoch) async {
    final page = s.media.skip(_read).take(_read == 0 ? 40 : 600).toList();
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
      if (epoch != _epoch) return;
      for (final row in rows) {
        _cache.putIfAbsent(row['media'] as String, () => row);
      }
      _looked.addAll(keys);
    }
    for (final item in page) {
      _enqueue(item);
    }
    _read += page.length;
  }

  // Whether a lane may start another file now.
  bool _free(SmartMode lane) =>
      _wanted(lane) ||
      !s.loading &&
          _untilQuiet <= Duration.zero &&
          _placed < (_active.isEmpty ? _places : 1);

  Future<void> _run(SmartMode lane, int epoch) async {
    final column = _column(lane);
    while (epoch == _epoch && _going && _due(lane) && _read >= s.media.length) {
      final item = _todo[lane]![_position[lane] ?? 0];
      final stage = _stage(item, lane);
      if (_settled(item, stage)) {
        _advance(lane);
        continue;
      }
      if (!_free(lane)) {
        final wait = _untilQuiet;
        await _breathe(wait > _rest * 2 ? wait : _rest * 2);
        continue;
      }
      final wanted = _wanted(lane), key = item.scanKey;
      if (!wanted) _placed++;
      try {
        final work = _parked.remove('$stage/$key') ?? (_analyze(item, stage));
        // Photos wait mostly on the system, and long files on the disk.
        if (wanted) {
          _ahead(
            lane,
            column != 'visual' || _untilQuiet > Duration.zero ? 1 : 5,
          );
        }
        final part = await work;
        if (epoch != _epoch) {
          // Kept for when the changed gallery comes to this file.
          _parked.putIfAbsent('$stage/$key', () => Future.value(part));
          return;
        }
        final row = {'media': key, ...?_cache[key], ...part};
        _dirty[key] = row;
        _unsaved.add(column);
        _cache[key] = row;
        if (part['bytes'] case final int size) {
          _measured[item.key] = size;
          if (size > 0) _peer(item, size);
        }
        _accept(item, part);
      } catch (_) {
        if (epoch != _epoch) return;
        _errors[lane] = failed(lane) + 1;
        if (column == 'visual') {
          _unreadable.add(key);
          _errors[SmartMode.similar] = failed(SmartMode.similar) + 1;
        }
      } finally {
        if (!wanted) _placed--;
      }
      _advance(lane);
      // Often enough that little is lost if the app is closed.
      if (_dirty.length >= 24 || _saved.elapsedMilliseconds > 1500) {
        await _flush();
      }
      _announce();
      await _breathe(
        _wanted(lane)
            ? Duration.zero
            : _active.isEmpty
            ? _rest
            : _aside,
      );
    }
    // Finished, even if another lane has a long way to go.
    if (epoch == _epoch && !_waiting(lane)) {
      await _flush();
      _announce(now: true);
    }
  }

  // Tells the screen, less often when nobody is waiting for the results.
  void _announce({bool now = false}) {
    // Half-sorted results would make a full page shrink and refill.
    if (_resorting && _read < s.media.length) return;
    final gap = _active.isEmpty ? 800 : _batch;
    if (!now &&
        !_resorting &&
        _announced.isRunning &&
        _announced.elapsedMilliseconds < gap) {
      return;
    }
    _resorting = false;
    _announced
      ..reset()
      ..start();
    notifyListeners();
  }

  // Forgets files that have left the device. A limited selection says nothing
  // about the rest, so their results wait for access to return.
  List<Media>? _pruned;
  Future<void> _prune(int epoch) async {
    if (identical(_pruned, s.media) ||
        s.loading ||
        s.permission != PermissionState.authorized) {
      return;
    }
    _pruned = s.media;
    final here = {for (final m in s.media) m.scanKey};
    final gone = [
      for (final row in await s.db.query('scans', columns: ['media']))
        if (!here.contains(row['media'])) row['media'],
    ];
    if (gone.isEmpty || epoch != _epoch) return;
    final batch = s.db.batch();
    for (final key in gone) {
      batch.delete('scans', where: 'media=?', whereArgs: [key]);
      _cache.remove(key);
      _looked.remove(key);
    }
    await batch.commit(noResult: true);
  }

  Future<void> _pump() async {
    final epoch = _epoch;
    try {
      while (epoch == _epoch &&
          _going &&
          (_read < s.media.length || _lanes.any(_due))) {
        if (_read < s.media.length) {
          await _sort(epoch);
          _announce();
          await Future<void>.delayed(Duration.zero);
        } else {
          await Future.wait([for (final lane in _lanes) _run(lane, epoch)]);
        }
      }
      if (epoch == _epoch) {
        await _flush();
        if (_read >= s.media.length && !_lanes.any(_waiting)) {
          await _prune(epoch);
        }
      }
    } catch (_) {
      error = 'The scan was interrupted.';
    } finally {
      _running = false;
      if (!_enabled || paused || !_lanes.any(_waiting)) _closeWorkers();
      if (_enabled) {
        _resorting = _resorting && _read < s.media.length;
        notifyListeners();
        if (error == null) wake();
      }
    }
  }
}
