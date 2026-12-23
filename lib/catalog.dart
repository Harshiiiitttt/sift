part of 'gallery.dart';

// The native inventory contains only identifiers and change signatures.
// File bodies and thumbnails are never read here.
typedef Revision = ({String id, int modified, int size, int generation});
typedef Progress = void Function(List<Media> page);

class Catalog {
  Catalog(this.db);
  final Database db;
  String? _token;
  List<Media>? _live;
  Map<String, Media> _byId = {};

  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('ALTER TABLE scans ADD COLUMN category TEXT');
    await db.execute(
      'CREATE TABLE catalog(id TEXT PRIMARY KEY, modified INTEGER, bytes INTEGER, generation INTEGER, taken INTEGER, month TEXT, data TEXT)',
    );
    await db.execute(
      'CREATE INDEX catalog_date ON catalog(taken DESC,id DESC)',
    );
    await db.execute('CREATE INDEX catalog_month ON catalog(month)');
    await db.execute('CREATE TABLE catalog_state(token TEXT)');
    await db.execute('CREATE INDEX event_session ON events(session,id)');
    await db.execute('CREATE INDEX sessions_open ON sessions(done,id)');
  }

  static Map<String, Object?> encode(Media m) {
    final a = m.asset;
    return {
      'id': m.id,
      'modified': a.modifiedDateSecond ?? 0,
      'bytes': m.size,
      'generation': m.generation,
      'taken': a.createDateSecond ?? 0,
      'month': m.month,
      'data': jsonEncode([
        a.typeInt,
        a.width,
        a.height,
        a.duration,
        a.orientation,
        a.title,
        a.relativePath,
        a.mimeType,
        a.subtype,
        a.createDateSecond,
        a.modifiedDateSecond,
      ]),
    };
  }

  static Media decode(Map<String, Object?> row) {
    final d = jsonDecode(row['data'] as String) as List;
    return Media(
      AssetEntity(
        id: row['id'] as String,
        typeInt: d[0],
        width: d[1],
        height: d[2],
        duration: d[3],
        orientation: d[4],
        title: d[5],
        relativePath: d[6],
        mimeType: d[7],
        subtype: d[8],
        createDateSecond: d[9],
        modifiedDateSecond: d[10],
      ),
      row['bytes'] as int,
      generation: row['generation'] as int,
      storedMonth: row['month'] as String,
    );
  }

  Future<void> clear() async {
    _live = null;
    _token = null;
    _byId = {};
    final b = db.batch()
      ..delete('catalog')
      ..delete('catalog_state');
    await b.commit(noResult: true);
  }

  Future<List<Media>> sync({
    required String? token,
    required Future<List<Revision>> Function() inventory,
    required Future<List<Media>> Function(List<Revision>) fetch,
    required Progress publish,
  }) async {
    if (token != null && token == _token && _live != null) return _live!;
    final saved = await db.query('catalog_state', limit: 1);
    final same =
        token != null && saved.isNotEmpty && saved.first['token'] == token;
    final items = <Media>[];
    final next = <String, Media>{};
    void append(List<Media> page) {
      items.addAll(page);
      for (final m in page) {
        next[m.id] = m;
      }
      if (_live == null) publish(page);
    }

    if (same) {
      int offset = 0;
      while (true) {
        final n = offset == 0 ? 40 : 400;
        final page = await db.query(
          'catalog',
          orderBy: 'taken DESC,id DESC',
          limit: n,
          offset: offset,
        );
        append(page.map(decode).toList());
        if (page.length < n) break;
        offset += page.length;
        await Future<void>.delayed(Duration.zero);
      }
    } else {
      final revisions = await inventory();
      // Invalidate the old token before the first write. An interrupted import
      // resumes by comparing revisions instead of accepting a partial snapshot.
      await db.delete('catalog_state');
      bool complete = true;
      for (int i = 0; i < revisions.length;) {
        final page = revisions.sublist(
          i,
          min(revisions.length, i + (i == 0 ? 40 : 320)),
        );
        i += page.length;
        final ids = page.map((r) => r.id).toList();
        final rows = _live == null
            ? await db.query(
                'catalog',
                where: 'id IN (${List.filled(ids.length, "?").join(",")})',
                whereArgs: ids,
              )
            : const <Map<String, Object?>>[];
        final existing = {for (final row in rows) row['id']: decode(row)};
        final changed = <Revision>[];
        for (final r in page) {
          final m = _byId[r.id] ?? existing[r.id];
          if (m == null || !matches(m, r)) {
            changed.add(r);
          } else {
            existing[r.id] = m;
          }
        }
        final fresh = changed.isEmpty ? <Media>[] : await fetch(changed);
        if (fresh.length != changed.length) complete = false;
        for (final r in changed) {
          existing.remove(r.id);
        }
        for (final m in fresh) {
          existing[m.id] = m;
        }
        append([
          for (final id in ids)
            if (existing[id] != null) existing[id]!,
        ]);
        if (fresh.isNotEmpty) {
          final b = db.batch();
          for (final m in fresh) {
            b.insert(
              'catalog',
              encode(m),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
          await b.commit(noResult: true);
        }
        await Future<void>.delayed(Duration.zero);
      }
      final stale = (await db.query(
        'catalog',
        columns: ['id'],
      )).map((r) => r['id'] as String).where((id) => !next.containsKey(id));
      final end = db.batch();
      for (final id in stale) {
        end.delete('catalog', where: 'id=?', whereArgs: [id]);
      }
      if (complete && token != null) {
        end.insert('catalog_state', {'token': token});
      }
      await end.commit(noResult: true);
      if (!complete) token = null;
    }
    _token = token;
    _live = items;
    _byId = next;
    return items;
  }

  static bool matches(Media m, Revision r) =>
      (m.asset.modifiedDateSecond ?? 0) == r.modified &&
      m.generation == r.generation &&
      (r.size < 0 || m.size == r.size);
}
