import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sqflite/sqflite.dart';
import 'gallery.dart';
import 'totals.dart';
import 'discovery.dart';

final siftProvider = ChangeNotifierProvider<Sift>(
  (ref) => throw StateError('Database not opened'),
);
const sizes = {
  25: '25 items',
  50: '50 items',
  100: '100 items',
  0: 'Unlimited',
};

// How far a card travels before a swipe counts, as a share of its width.
const sensitivities = {'relaxed': .36, 'balanced': .28, 'sensitive': .21};

// Confirmed deletions, added up, that earn an achievement.
const milestones = [
  100000000,
  500000000,
  1000000000,
  2000000000,
  5000000000,
  10000000000,
];
int milestoneFor(int freed) =>
    milestones.lastWhere((m) => m <= freed, orElse: () => 0);
String milestoneLabel(int size) => bytes(size).replaceFirst('.0', '');

enum Decision { keep, trash, star }

typedef RowData = Map<String, Object?>;

class Round {
  Round(
    this.id,
    this.label,
    this.keys,
    this.started,
    this.elapsed,
    this.done,
    this.actions,
  );
  final int id, started;
  final String label;
  final List<String> keys;
  final List<RowData> actions;
  int elapsed;
  bool done;
  int archivedCount = 0;
  int get count => archivedCount + actions.length;
  int get marked =>
      actions.where((a) => a['decision'] == Decision.trash.name).length;
  int get savings => actions
      .where((a) => a['decision'] == Decision.trash.name)
      .fold(0, (n, a) => n + (a['bytes'] as int));
  int cursor = 0;
  String? source;
  int cap = 0;
  late final knownKeys = keys.toSet();
  bool get growing => source != null && (cap == 0 || keys.length < cap);
}

class Sift extends ChangeNotifier {
  Sift(this.db, this.gallery) {
    _index([]);
    gallery.catalog = Catalog(db);
    gallery.onPermission = (value) {
      permission = value;
      if (!value.hasAccess || value.isLimited) {
        _index([]);
        albums = [];
        notifyListeners();
      }
    };
  }
  late final discovery = Discovery(this);
  @override
  void dispose() {
    discovery.dispose();
    super.dispose();
  }

  final favourites = <String>{};
  MediaTotals marked = MediaTotals();
  final Database db;
  Future<void> favourite(Iterable<Media> items, bool enabled) async {
    if (deleting) return;
    final keys = items.map((m) => m.key).where(byKey.containsKey).toSet();
    final batch = db.batch();
    for (final key in keys) {
      if (enabled) {
        batch.insert('favourites', {
          'media': key,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      } else {
        batch.delete('favourites', where: 'media=?', whereArgs: [key]);
      }
    }
    await batch.commit(noResult: true);
    if (enabled) {
      favourites.addAll(keys);
    } else {
      favourites.removeAll(keys);
    }
    notifyListeners();
  }

  static Future<void> _upgrade3(Database db) async {
    await db.execute('CREATE TABLE favourites(media TEXT PRIMARY KEY)');
    await db.execute(
      "INSERT INTO favourites SELECT media FROM events WHERE id IN (SELECT max(id) FROM events GROUP BY media) AND decision='star' AND media NOT IN (SELECT media FROM removals)",
    );
    await db.execute(
      'ALTER TABLE events ADD COLUMN addedStar INTEGER DEFAULT 0',
    );
    await db.execute("UPDATE events SET addedStar=1 WHERE decision='star'");
    await db.execute('ALTER TABLE sessions ADD COLUMN source TEXT');
    await db.execute('ALTER TABLE sessions ADD COLUMN cap INTEGER DEFAULT 0');
  }

  static Future<void> _upgrade4(Database db) =>
      db.execute('ALTER TABLE scans ADD COLUMN edge TEXT');

  // Sizes the gallery could not give, so they are measured only once.
  static Future<void> _upgrade5(Database db) async {
    // Going back to an earlier version resets the number but not the table.
    final columns = await db.rawQuery('PRAGMA table_info(scans)');
    if (columns.any((c) => c['name'] == 'bytes')) return;
    await db.execute('ALTER TABLE scans ADD COLUMN bytes INTEGER');
  }

  final Gallery gallery;
  final prefs = <String, dynamic>{};
  final states = <String, Decision>{};
  final reviews = <String, int>{};
  final rounds = <Round>[];
  final activity = <String, int>{};
  Map<String, Media> byKey = {};
  List<Media> media = [];
  List<AssetPathEntity> albums = [];
  Map<String, List<Media>> months = {};
  List<Media> images = [], large = [], memories = [];
  late DateTime _cutoff;
  int deleted = 0, recovered = 0, photos = 0, totalBytes = 0, unknownSizes = 0;
  // The part of totalBytes held by videos.
  int videoBytes = 0;
  PermissionState? permission;
  bool loading = false, deleting = false;
  // The gallery is being read for the first time, and arrives in pages.
  bool _filling = false;
  String? error;
  bool _again = false;
  Completer<void>? _indexing;
  Future<void> get indexReady => _indexing?.future ?? Future.value();
  bool get access => permission?.hasAccess == true;
  int get goal => prefs['goal'] ?? 20;
  // The smaller sizes of earlier versions now mean the smallest one offered.
  // A session already under way keeps the items it was started with.
  int get limit => switch (prefs['limit']) {
    0 => 0,
    final int n when n >= 25 => n,
    _ => 25,
  };
  int get today => activity[dayKey(DateTime.now())] ?? 0;
  bool flag(String key, [bool fallback = false]) => prefs[key] ?? fallback;
  final _pending = <String, Media>{};
  List<Media> get pending => _pending.values.toList(growable: false);
  final _progress = Map<List<Media>, int>.identity();
  int reviewed = 0, videos = 0, revision = 0;
  // Changes with every update, so derived values know when to refresh.
  int version = 0;
  @override
  void notifyListeners() {
    version++;
    super.notifyListeners();
  }

  // Shares of the library that add up to 1. Marked items leave the photo and
  // video shares, so nothing is counted twice.
  ({double photos, double videos, double marked}) get storage {
    if (totalBytes <= 0) return (photos: 0, videos: 0, marked: 0);
    final markedVideo = _pending.values
        .where((m) => m.video)
        .fold(0, (n, m) => n + m.size);
    double share(int size) => size.clamp(0, totalBytes) / totalBytes;
    return (
      photos: share(totalBytes - videoBytes - (marked.size - markedVideo)),
      videos: share(videoBytes - markedVideo),
      marked: share(marked.size),
    );
  }

  int reviewedIn(Iterable<Media> group) => identical(group, media)
      ? reviewed
      : _progress[group] ??
            group.where((m) => states.containsKey(m.key)).length;
  // Reviewed items that are now protected, so left out of what is offered.
  int _hidden = 0;
  void _progressFor(Media m, int delta) {
    reviewed += delta;
    final listed = !isProtected(m);
    if (!listed) _hidden += delta;
    final month = listed ? months[m.month] : null;
    if (month != null) _progress[month] = (_progress[month] ?? 0) + delta;
    if (listed && !m.video) {
      _progress[images] = (_progress[images] ?? 0) + delta;
      if (m.date.isBefore(_cutoff)) {
        _progress[memories] = (_progress[memories] ?? 0) + delta;
      }
    }
    if (listed && m.size >= 50000000) {
      _progress[large] = (_progress[large] ?? 0) + delta;
    }
    if (states[m.key] == Decision.trash) {
      if (!_pending.containsKey(m.key)) marked.change(m, 1);
      _pending[m.key] = m;
    } else {
      if (_pending.remove(m.key) != null) marked.change(m, -1);
    }
  }

  // Protection is stored by asset id, so it survives edits and applies from the
  // first page of the next launch.
  final _shield = <String>{};
  int shielded = 0;
  Set<String> get protectedAlbums => {
    for (final id in prefs['protectedAlbums'] as List? ?? const [])
      id as String,
  };
  Map<String, dynamic> get _protectedMedia =>
      prefs['protectedMedia'] as Map<String, dynamic>? ?? const {};
  bool isProtected(Media m) => _shield.contains(m.id);
  void _loadShield() {
    _shield.clear();
    for (final id in protectedAlbums) {
      _shield.addAll((_protectedMedia[id] as List? ?? const []).cast<String>());
    }
  }

  Future<List<String>> _members(AssetPathEntity album) async =>
      (await gallery.album(album)).map((k) => k.split('|').first).toList()
        ..sort();

  Future<void> protect(AssetPathEntity album, bool enabled) async {
    final members = enabled ? await _members(album) : const <String>[];
    // Read the current lists after the wait. Another album may have changed.
    await _saveProtection(
      {...protectedAlbums}..remove(album.id),
      {..._protectedMedia}..remove(album.id),
      enabled ? {album.id: members} : const {},
    );
    _index(media);
    notifyListeners();
  }

  Future<void> _saveProtection(
    Set<String> ids,
    Map<String, dynamic> media,
    Map<String, List<String>> added,
  ) async {
    final values = {
      'protectedAlbums': [...ids, ...added.keys],
      'protectedMedia': {...media, ...added},
    };
    final batch = db.batch();
    for (final e in values.entries) {
      batch.insert('prefs', {
        'name': e.key,
        'value': jsonEncode(e.value),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    prefs.addAll(values);
    _loadShield();
    await batch.commit(noResult: true);
  }

  // Picks up photos added to or removed from protected albums. On failure the
  // last known members stay protected.
  Future<bool> _refreshShield() async {
    final known = protectedAlbums;
    if (known.isEmpty || !access) return false;
    try {
      final paths = await gallery.folders();
      albums = paths;
      _albumsDirty = false;
      final fresh = <String, List<String>>{
        for (final path in paths)
          if (known.contains(path.id)) path.id: await _members(path),
      };
      final before = {..._shield};
      await _saveProtection(
        protectedAlbums.difference(fresh.keys.toSet()),
        // Keep any album protected while this was reading.
        {
          for (final e in _protectedMedia.entries)
            if (!known.contains(e.key)) e.key: e.value,
        },
        {
          for (final e in fresh.entries)
            if (protectedAlbums.contains(e.key)) e.key: e.value,
        },
      );
      return before.length != _shield.length || !before.containsAll(_shield);
    } catch (_) {
      return false;
    }
  }

  // Photos taken on today's date in earlier years, still to be reviewed.
  List<Media> _anniversaries = const [];
  String _anniversaryKey = '';
  List<Media> get onThisDay => memoriesOn(DateTime.now());
  // The same day in earlier years, whether or not it has been reviewed.
  List<Media> get anniversaries {
    memoriesOn(DateTime.now());
    return _anniversaries;
  }

  // Whether a session could still offer this item.
  bool isOpen(Media m) => !states.containsKey(m.key) && _listed(m);
  bool _listed(Media m) =>
      !isProtected(m) && (!m.video || flag('videos', true));
  // Progress through everything a session could offer from these items.
  ({int done, int total}) progress(Iterable<Media> items) {
    // Whole lists keep a running count, so a large gallery is not read through
    // each time Home is updated.
    if (flag('videos', true)) {
      if (identical(items, media)) {
        return (done: reviewed - _hidden, total: media.length - shielded);
      }
      if (items is List<Media>) {
        if (_progress[items] case final done?) {
          return (done: done, total: items.length);
        }
      }
    }
    int done = 0, total = 0;
    for (final m in items) {
      if (!_listed(m)) continue;
      total++;
      if (states.containsKey(m.key)) done++;
    }
    return (done: done, total: total);
  }

  // Everything from the last [days] a session could still offer, newest first.
  // One day means today. The gallery is in that order, so only its start is
  // looked at, and again only after a change.
  final _recent = <int, (Object, List<Media>)>{};
  List<Media> recent(int days) {
    final now = DateTime.now();
    final key = (version, dayKey(now));
    if (_recent[days] case (final Object last, final items) when last == key) {
      return items;
    }
    final since = days == 1
        ? DateTime(now.year, now.month, now.day)
        : now.subtract(Duration(days: days));
    final items = [
      for (final m in media.takeWhile((m) => !m.date.isBefore(since)))
        if (isOpen(m)) m,
    ];
    _recent[days] = (key, items);
    return items;
  }

  List<Media> memoriesOn(DateTime now) {
    final key = '$revision/${dayKey(now)}';
    if (key != _anniversaryKey) {
      _anniversaryKey = key;
      _anniversaries = [
        for (final m in images)
          if (m.date.month == now.month &&
              m.date.day == now.day &&
              m.date.year < now.year)
            m,
      ];
    }
    return [
      for (final m in _anniversaries)
        if (!states.containsKey(m.key)) m,
    ];
  }

  // Highest cleanup milestone so far, and the one passed by the last deletion.
  int get milestone => milestoneFor(recovered);
  // When each achievement was earned, by size. One reached before this was kept
  // has the day found in the deletion history, or null when there is none.
  Map<String, dynamic> get _unlocks =>
      prefs['achievements'] as Map<String, dynamic>? ?? const {};
  // Once earned, an achievement is kept.
  bool earned(int size) => size <= recovered || _unlocks.containsKey('$size');
  int get earnedCount => milestones.where(earned).length;
  int? get nextMilestone => milestones.where((m) => !earned(m)).firstOrNull;
  DateTime? earnedOn(int size) =>
      DateTime.tryParse(_unlocks['$size'] as String? ?? '');

  // Records achievements earned before their dates were kept. The history says
  // on which day the total passed each one, so nothing is made up.
  Future<void> _backfill() async {
    final missing = [
      for (final m in milestones)
        if (m <= recovered && !_unlocks.containsKey('$m')) m,
    ];
    if (missing.isEmpty) return;
    final days = <int, String?>{for (final m in missing) m: null};
    int total = 0;
    for (final row in await db.query('removals', orderBy: 'day, rowid')) {
      final before = total;
      total += row['bytes'] as int;
      for (final m in missing) {
        if (before < m && total >= m) days[m] = row['day'] as String?;
      }
    }
    await set('achievements', {
      ..._unlocks,
      for (final e in days.entries) '${e.key}': e.value,
    });
  }

  // Achievements earned but not yet celebrated.
  List<int> get newBadges {
    final seen = prefs['badges'] as List? ?? const [];
    return [
      for (final m in milestones)
        if (earned(m) && !seen.contains(m)) m,
    ];
  }

  Future<void> celebrated(Iterable<int> shown) => set(
    'badges',
    {...(prefs['badges'] as List? ?? const []).cast<int>(), ...shown}.toList(),
  );
  int reached = 0;
  // Every achievement the last deletion earned, the smallest first.
  List<int> unlocked = const [];

  // Something to stand for a past session: the first of its items still here.
  Future<Media?> face(Round r) async {
    for (final row in await db.rawQuery(
      'SELECT media FROM events WHERE session=? ORDER BY id LIMIT 200',
      [r.id],
    )) {
      if (byKey[row['media']] case final m?) return m;
    }
    return null;
  }

  // Finished sessions keep only a count in memory, so read their decisions.
  Future<Map<String, Decision>> decisions(Round r) async => {
    for (final e in await db.query(
      'events',
      columns: ['media', 'decision'],
      where: 'session=?',
      whereArgs: [r.id],
      orderBy: 'id',
    ))
      e['media'] as String: Decision.values.byName(e['decision'] as String),
  };

  // Confirmed deletions for each month, as 'yyyy-MM'.
  Future<Map<String, ({int count, int size})>> removedByMonth() async => {
    for (final e in await db.rawQuery(
      'SELECT substr(day,1,7) month, count(*) n, sum(bytes) size FROM removals GROUP BY month',
    ))
      e['month'] as String: (count: e['n'] as int, size: e['size'] as int),
  };

  double get swipeRatio =>
      sensitivities[prefs['sensitivity']] ?? sensitivities['balanced']!;

  Iterable<Round> get unfinished =>
      rounds.where((r) => !r.done && (opening(r) || upcoming(r).isNotEmpty));
  // Whether the item a session stopped at is still to be read from the gallery.
  // A random session reaches all over it, so after a launch this can take a
  // moment longer than the first photos do.
  bool opening(Round r) {
    if (!_filling || r.done) return false;
    for (int i = r.cursor; i < r.keys.length; i++) {
      if (states.containsKey(r.keys[i])) continue;
      final m = byKey[r.keys[i]];
      if (m == null) return true;
      if (!isProtected(m)) return false;
    }
    return false;
  }

  // The session to continue: the one last opened, or else the newest.
  Round? get current {
    final open = unfinished;
    return open.where((r) => r.id == prefs['session']).firstOrNull ??
        open.firstOrNull;
  }

  void opened(Round r) {
    if (prefs['session'] == r.id) return;
    prefs['session'] = r.id;
    db.insert('prefs', {
      'name': 'session',
      'value': '${r.id}',
    }, conflictAlgorithm: ConflictAlgorithm.replace).ignore();
    notifyListeners();
  }

  Iterable<Media> upcoming(Round r) sync* {
    for (int i = r.cursor; i < r.keys.length; i++) {
      final m = byKey[r.keys[i]];
      if (m != null && !states.containsKey(m.key) && !isProtected(m)) {
        yield m;
      }
    }
  }

  static Future<Sift> open({
    DatabaseFactory? factory,
    Gallery? gallery,
    String? path,
  }) async {
    if (factory == null) {
      final directory = Platform.isIOS
          ? (await device.invokeMethod<String>('storage'))!
          : await getDatabasesPath();
      path = '$directory/sift.db';
    }
    final db = await (factory ?? databaseFactory).openDatabase(
      path ?? inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 5,
        onUpgrade: (db, old, version) async {
          if (old < 2) await Catalog.create(db);
          if (old < 3) await _upgrade3(db);
          if (old < 4) await _upgrade4(db);
          if (old < 5) await _upgrade5(db);
        },
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE prefs (name TEXT PRIMARY KEY, value TEXT)',
          );
          await db.execute(
            'CREATE TABLE sessions (id INTEGER PRIMARY KEY, label TEXT, items TEXT, started INTEGER, elapsed INTEGER DEFAULT 0, done INTEGER DEFAULT 0)',
          );
          await db.execute(
            'CREATE TABLE events (id INTEGER PRIMARY KEY, media TEXT, decision TEXT, bytes INTEGER, day TEXT, session INTEGER, video INTEGER)',
          );
          await db.execute('CREATE INDEX event_media ON events(media)');
          await db.execute(
            'CREATE TABLE removals (media TEXT PRIMARY KEY, bytes INTEGER, day TEXT)',
          );
          await db.execute(
            'CREATE TABLE scans (media TEXT PRIMARY KEY, hash TEXT, visual INTEGER, focus REAL)',
          );
          await Catalog.create(db);
          await _upgrade3(db);
          await _upgrade4(db);
          await _upgrade5(db);
        },
      ),
    );
    final model = Sift(db, gallery ?? Gallery());
    for (final p in await db.query('prefs')) {
      model.prefs[p['name'] as String] = jsonDecode(p['value'] as String);
    }
    model._loadShield();
    await model._history();
    try {
      await model._backfill();
    } catch (_) {
      // Tried again next time. What was earned still counts.
    }
    return model;
  }

  Future<void> _history() async {
    favourites.addAll(
      (await db.query('favourites')).map((e) => e['media'] as String),
    );
    final grouped = <int, List<RowData>>{};
    // Load one current decision per revision. Historical actions are only
    // needed for undo in open sessions, not for the statistics list.
    for (final a in await db.rawQuery('''
      SELECT last.id,last.media,last.decision,first.day,first.video
      FROM (SELECT min(id) lo,max(id) hi FROM events GROUP BY media) ids
      JOIN events last ON last.id=ids.hi JOIN events first ON first.id=ids.lo
    ''')) {
      _record(a);
    }
    for (final a in await db.rawQuery(
      'SELECT e.* FROM sessions s JOIN events e ON e.session=s.id WHERE s.done=0 ORDER BY e.id',
    )) {
      (grouped[a['session'] as int] ??= []).add(a);
    }
    for (final row in await db.rawQuery(
      'SELECT s.*, (SELECT count(*) FROM events e WHERE e.session=s.id) n FROM sessions s ORDER BY id DESC',
    )) {
      final id = row['id'] as int;
      final done = row['done'] == 1;
      rounds.add(
        Round(
            id,
            row['label'] as String,
            done ? [] : List<String>.from(jsonDecode(row['items'] as String)),
            row['started'] as int,
            row['elapsed'] as int,
            done,
            grouped[id] ?? [],
          )
          ..source = row['source'] as String?
          ..cap = (row['cap'] as int)
          ..archivedCount = done ? row['n'] as int : 0,
      );
    }
    for (final row in await db.query('removals')) {
      recovered += row['bytes'] as int;
      deleted++;
      states.remove(row['media']);
    }
  }

  void _record(RowData row) {
    final key = row['media'] as String;
    final date = row['day'] as String;
    if (!reviews.containsKey(key)) {
      activity[date] = (activity[date] ?? 0) + 1;
      if (row['video'] == 0) photos++;
    }
    reviews[key] = row['id'] as int;
    states[key] = Decision.values.byName(row['decision'] as String);
  }

  Future<void> set(String key, dynamic value) async {
    await db.insert('prefs', {
      'name': key,
      'value': jsonEncode(value),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    prefs[key] = value;
    notifyListeners();
  }

  void _index(List<Media> list) {
    media = [];
    byKey = {};
    months = {};
    _pending.clear();
    marked = MediaTotals();
    _progress.clear();
    images = [];
    large = [];
    memories = [];
    _progress[images] = _progress[large] = _progress[memories] = 0;
    final now = DateTime.now();
    _cutoff = DateTime(now.year - 2, now.month, now.day);
    _hidden = 0;
    videos = reviewed = totalBytes = videoBytes = unknownSizes = shielded = 0;
    _append(list);
    media = list;
  }

  void _append(List<Media> list) {
    revision++;
    final oldLarge = large.length;
    media.addAll(list);
    for (final m in list) {
      byKey[m.key] = m;
      // Protected media stays in the library but out of every cleanup list.
      if (isProtected(m)) {
        shielded++;
      } else {
        if (!m.video) {
          images.add(m);
          if (m.date.isBefore(_cutoff)) memories.add(m);
        }
        if (m.size >= 50000000) large.add(m);
        final month = months[m.month] ??= [];
        month.add(m);
        _progress[month] ??= 0;
      }
      if (states.containsKey(m.key)) _progressFor(m, 1);
      if (m.video) {
        videos++;
        videoBytes += m.size;
      }
      totalBytes += m.size;
      if (m.size <= 0) unknownSizes++;
    }
    if (large.length > oldLarge && large.length > 1) {
      large.sort((a, b) => b.size.compareTo(a.size));
    }
  }

  bool _albumsDirty = true;
  Future<void> loadAlbums() async {
    if (!_albumsDirty || !access) return;
    final paths = await gallery.folders();
    if (!access) return;
    albums = paths;
    _albumsDirty = false;
    notifyListeners();
  }

  Future<void> refresh({bool ask = false}) async {
    if (loading || deleting) {
      _again = true;
      return;
    }
    loading = true;
    _indexing = Completer<void>();
    _albumsDirty = true;
    final progressive = _filling = media.isEmpty;
    final repaint = Stopwatch()..start();
    gallery.onPage = (page) {
      if (!progressive) return;
      final first = media.isEmpty;
      _append(page);
      if (first || repaint.elapsedMilliseconds >= 180) {
        repaint.reset();
        notifyListeners();
      }
    };
    error = null;
    notifyListeners();
    try {
      final result = await gallery.load(
        ask: ask,
        firstPage: (items) {
          if (media.isEmpty) {
            _index(items);
            notifyListeners();
          }
        },
      );
      permission = result.permission;
      if (result.albums.isNotEmpty) albums = result.albums;
      if (progressive &&
          media.length == result.media.length &&
          media.isNotEmpty) {
        discovery.handoff(media, result.media);
        media = result.media;
      } else if (!identical(media, result.media)) {
        _index(result.media);
      }
      if (await _refreshShield()) _index(media);
    } catch (_) {
      error = 'Could not read the gallery. Check access and try again.';
      _index([]);
      albums = [];
    } finally {
      gallery.onPage = null;
      loading = _filling = false;
      _indexing?.complete();
      _indexing = null;
      notifyListeners();
    }
    if (_again) {
      _again = false;
      unawaited(refresh());
    }
  }

  Future<Round?> start(
    String label,
    Iterable<Media> source,
    int limit, {
    String? feed,
  }) async {
    final eligible = source.where(
      (m) =>
          !states.containsKey(m.key) &&
          !isProtected(m) &&
          (!m.video || flag('videos', true)),
    );
    final keys = (limit == 0 ? eligible : eligible.take(limit))
        .map((m) => m.key)
        .toList();
    if (keys.isEmpty) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = await db.insert('sessions', {
      'label': label,
      'items': jsonEncode(keys),
      'started': now,
      'source': feed,
      'cap': limit,
    });
    final r = Round(id, label, keys, now, 0, false, [])
      ..source = feed
      ..cap = limit;
    rounds.insert(0, r);
    notifyListeners();
    return r;
  }

  Future<void> extend(Round r, Iterable<Media> items) async {
    if (r.done || !r.growing) return;
    final extra = <String>{};
    for (final m in items) {
      if (r.cap > 0 && r.keys.length + extra.length >= r.cap) break;
      if (byKey[m.key]?.scanKey == m.scanKey &&
          !r.knownKeys.contains(m.key) &&
          !states.containsKey(m.key) &&
          !isProtected(m) &&
          (!m.video || flag('videos', true))) {
        extra.add(m.key);
      }
    }
    if (extra.isEmpty) return;
    final changed = await db.update(
      'sessions',
      {
        'items': jsonEncode([...r.keys, ...extra]),
      },
      where: 'id=? AND done=0',
      whereArgs: [r.id],
    );
    if (changed == 0 || r.done) return;
    r.keys.addAll(extra);
    r.knownKeys.addAll(extra);
    notifyListeners();
  }

  // Session time, decisions and the undo history commit together.
  Future<void> decide(
    Map<Media, Decision> choices, {
    Round? round,
    int elapsed = 0,
  }) async {
    if (choices.isEmpty || deleting) return;
    if (round != null &&
        (round.done ||
            choices.length != 1 ||
            upcoming(round).firstOrNull?.key != choices.keys.first.key)) {
      throw StateError('The gallery changed.');
    }
    final rows = <RowData>[];
    final day = dayKey(DateTime.now());
    final batch = db.batch();
    for (final e in choices.entries) {
      final m = e.key;
      final row = {
        'media': m.key,
        'decision': e.value.name,
        'bytes': m.size,
        'day': day,
        'session': round?.id,
        'video': m.video ? 1 : 0,
        'addedStar': e.value == Decision.star && !favourites.contains(m.key)
            ? 1
            : 0,
      };
      rows.add(row);
      batch.insert('events', row);
    }
    if (round != null) {
      batch.update(
        'sessions',
        {'elapsed': elapsed},
        where: 'id=?',
        whereArgs: [round.id],
      );
    }
    for (final row in rows) {
      if (row['addedStar'] == 1) {
        batch.insert('favourites', {
          'media': row['media'],
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
    final ids = await batch.commit();
    for (int i = 0; i < rows.length; i++) {
      final row = {...rows[i], 'id': ids[i]};
      if (row['addedStar'] == 1) favourites.add(row['media'] as String);
      final m = byKey[row['media']];
      final prior = states.containsKey(row['media']);
      _record(row);
      if (m != null) _progressFor(m, prior ? 0 : 1);
      if (round != null) {
        round.actions.add(row);
        round.elapsed = elapsed;
        // Never past an item that is only missing because it has not loaded.
        while (round.cursor < round.keys.length &&
            states.containsKey(round.keys[round.cursor])) {
          round.cursor++;
        }
      }
    }
    notifyListeners();
  }

  bool canUndo(Round r) =>
      r.actions.isNotEmpty &&
      byKey.containsKey(r.actions.last['media']) &&
      reviews[r.actions.last['media']] == r.actions.last['id'];
  Future<void> undo(Round r) async {
    if (!canUndo(r)) return;
    final row = r.actions.last;
    final key = row['media'] as String;
    final batch = db.batch()
      ..delete('events', where: 'id=?', whereArgs: [row['id']]);
    if (row['addedStar'] == 1) {
      batch.delete('favourites', where: 'media=?', whereArgs: [key]);
    }
    await batch.commit(noResult: true);
    if (row['addedStar'] == 1) favourites.remove(key);
    r.actions.removeLast();
    r.cursor = math.min(r.cursor, r.keys.indexOf(key));
    states.remove(key);
    if (byKey[key] != null) _progressFor(byKey[key]!, -1);
    reviews.remove(key);
    final day = row['day'] as String;
    activity[day] = activity[day]! - 1;
    if (row['video'] == 0) photos--;
    notifyListeners();
  }

  Future<void> reopenAndUndo(Round r) async {
    if (!canUndo(r)) return;
    await db.update(
      'sessions',
      {'done': 0, 'items': jsonEncode(r.keys)},
      where: 'id=?',
      whereArgs: [r.id],
    );
    r.done = false;
    await undo(r);
  }

  Future<void> finish(Round r, int elapsed) async {
    await db.update(
      'sessions',
      {'done': 1, 'elapsed': elapsed, 'items': '[]'},
      where: 'id=?',
      whereArgs: [r.id],
    );
    r.done = true;
    r.elapsed = elapsed;
    notifyListeners();
  }

  Future<int> deleteSelected(
    Set<String> selection, {
    void Function(List<Media>)? onConfirmed,
    // The gallery has answered for the last time, before it is read again.
    VoidCallback? onSettled,
  }) async {
    if (deleting || loading) return 0;
    final chosen = pending.where((m) => selection.contains(m.key)).toList();
    if (chosen.isEmpty) return 0;
    deleting = true;
    reached = 0;
    unlocked = const [];
    final previous = recovered;
    notifyListeners();
    int count = 0;
    try {
      for (int i = 0; i < chosen.length; i += 200) {
        final group = chosen.skip(i).take(200).toList();
        final result = await gallery.remove(group);
        final confirmed = group.where((m) => result.contains(m.key)).toList();
        final b = db.batch();
        for (final m in confirmed) {
          b.insert('removals', {
            'media': m.key,
            'bytes': m.size,
            'day': dayKey(DateTime.now()),
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
          b.delete('favourites', where: 'media=?', whereArgs: [m.key]);
          b.delete('scans', where: 'media=?', whereArgs: [m.scanKey]);
        }
        await b.commit(noResult: true);
        for (final m in confirmed) {
          favourites.remove(m.key);
          states.remove(m.key);
          recovered += m.size;
          deleted++;
          count++;
        }
        onConfirmed?.call(confirmed);
        if (confirmed.length != group.length) break;
      }
    } catch (_) {
      error = 'Some items could not be deleted.';
    } finally {
      deleting = false;
      _again = false;
      unlocked = [
        for (final m in milestones)
          if (previous < m && m <= recovered && !_unlocks.containsKey('$m')) m,
      ];
      if (unlocked.isNotEmpty) {
        reached = milestone;
        final now = DateTime.now().toIso8601String();
        try {
          await set('milestone', reached);
          await set('achievements', {
            ..._unlocks,
            for (final m in unlocked) '$m': now,
          });
        } catch (_) {
          // Recalculated from the deletion history next time.
        }
      }
      _index(
        media
            .where(
              (m) => !selection.contains(m.key) || states.containsKey(m.key),
            )
            .toList(),
      );
      notifyListeners();
      onSettled?.call();
      await refresh();
    }
    return count;
  }

  Future<void> reset() async {
    final batch = db.batch();
    discovery.clear();
    for (final table in [
      'favourites',
      'events',
      'sessions',
      'removals',
      'scans',
    ]) {
      batch.delete(table);
    }
    const earned = ['milestone', 'badges', 'achievements', 'session'];
    for (final name in earned) {
      batch.delete('prefs', where: 'name=?', whereArgs: [name]);
    }
    await batch.commit(noResult: true);
    favourites.clear();
    rounds.clear();
    states.clear();
    reviews.clear();
    activity.clear();
    _index(media);
    earned.forEach(prefs.remove);
    recovered = deleted = photos = reached = 0;
    unlocked = const [];
    notifyListeners();
  }
}
