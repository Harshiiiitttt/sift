import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sift/gallery.dart';
import 'package:sift/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Media item(Revision r) => Media(
  AssetEntity(
    id: r.id,
    typeInt: int.parse(r.id) % 10 == 0 ? 2 : 1,
    width: 800,
    height: 1000,
    createDateSecond: 1750000000 - int.parse(r.id) * 4000,
    modifiedDateSecond: r.modified,
  ),
  r.size,
  generation: r.generation,
);

class SlowGallery extends Gallery {
  final rest = Completer<void>();
  final first = Completer<void>();
  @override
  Future<GalleryResult> load({
    bool ask = false,
    void Function(List<Media>)? firstPage,
  }) async {
    onPermission!(PermissionState.authorized);
    final items = List.generate(
      3000,
      (i) => item((id: '$i', modified: 2, generation: 4, size: 1000)),
    );
    onPage!(items.take(40).toList());
    first.complete();
    await rest.future;
    onPage!(items.skip(40).toList());
    return (
      permission: PermissionState.authorized,
      media: items,
      albums: <AssetPathEntity>[],
    );
  }
}

void main() {
  sqfliteFfiInit();
  test('5,000 items, warm launch, delta scan and limited scope', () async {
    final s = await Sift.open(factory: databaseFactoryFfi);
    addTearDown(s.db.close);
    var catalog = Catalog(s.db);
    final data = List<Revision>.generate(
      5000,
      (i) => (id: '$i', modified: 12, generation: 3, size: 9200),
    );
    int fetched = 0, reads = 0;
    final pages = <int>[];
    Future<List<Media>> sync(String? token) => catalog.sync(
      token: token,
      inventory: () async {
        reads++;
        return data;
      },
      fetch: (rows) async {
        fetched += rows.length;
        return rows.map(item).toList();
      },
      publish: (p) => pages.add(p.length),
    );
    final initial = await sync('volume/1');
    expect(initial.length, 5000);
    expect(pages.first, 40);
    expect(identical(initial, await sync('volume/1')), isTrue);
    catalog = Catalog(s.db);
    final cached = await sync('volume/1');
    expect(cached.map((m) => m.key), initial.map((m) => m.key));
    expect(fetched, 5000);
    expect(reads, 1);
    data.removeLast();
    data[1] = (id: '1', modified: 13, generation: 4, size: 100);
    data.add((id: '5000', modified: 2, generation: 5, size: 200));
    await sync('volume/2');
    expect(fetched, 5002);
    expect(
      (await s.db.query('catalog', where: 'id=?', whereArgs: ['4999'])),
      isEmpty,
    );
    data.removeRange(10, data.length);
    expect((await sync(null)).length, 10);
    expect((await s.db.query('catalog')).length, 10);
    await catalog.clear();
    expect((await s.db.query('catalog')), isEmpty);
  });
  test('start, mark, then undo while remaining pages arrive', () async {
    final g = SlowGallery();
    final s = await Sift.open(factory: databaseFactoryFfi, gallery: g);
    addTearDown(s.db.close);
    final refresh = s.refresh();
    await g.first.future;
    expect(s.access, true);
    expect(s.loading, true);
    expect(s.media.length, 40);
    final r = (await s.start('Recent', s.media, 20))!;
    await s.decide({s.media.first: Decision.trash}, round: r);
    expect(s.pending.length, 1);
    g.rest.complete();
    await refresh;
    expect(s.reviewed, 1);
    expect(s.reviewedIn(s.months.values.first), 1);
    expect(s.totalBytes, 3000000);
    expect(s.videos, 300);
    expect(s.images.length, 2700);
    await s.undo(r);
    expect(s.reviewed, 0);
    expect(s.pending, isEmpty);
  });
  test('interrupted page imports never validate a partial snapshot', () async {
    final s = await Sift.open(factory: databaseFactoryFfi);
    addTearDown(s.db.close);
    final revisions = List<Revision>.generate(
      500,
      (i) => (id: '$i', modified: 2, generation: 4, size: 1000),
    );
    var reads = 0;
    Future<List<Media>> syncCatalog({bool interrupt = false}) =>
        Catalog(s.db).sync(
          token: 'volume/5',
          inventory: () async => revisions,
          fetch: (page) async {
            if (interrupt && reads > 0) throw StateError('interrupted');
            reads += page.length;
            return page.map(item).toList();
          },
          publish: (_) {},
        );
    await expectLater(syncCatalog(interrupt: true), throwsStateError);
    expect(await s.db.query('catalog_state'), isEmpty);
    expect(reads, 40);
    expect((await syncCatalog()).length, 500);
    expect(reads, 500);
    expect((await syncCatalog()).length, 500);
    expect(reads, 500);
  });
}
