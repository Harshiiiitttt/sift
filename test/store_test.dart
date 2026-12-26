import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sift/gallery.dart';
import 'package:sift/store.dart';
import 'package:sift/discovery.dart';
import 'package:sift/totals.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Media sample(int id, {int revision = 5}) => Media(
  AssetEntity(
    id: '$id',
    typeInt: id == 3 ? 2 : 1,
    width: 1040,
    height: 1300,
    modifiedDateSecond: revision,
    createDateSecond: 9,
  ),
  id * 100,
);

class FakeGallery extends Gallery {
  List<Media> list = [sample(1), sample(2), sample(3)];
  int calls = 0;
  int allow = 0;
  @override
  Future<GalleryResult> load({
    bool ask = false,
    void Function(List<Media>)? firstPage,
  }) async => (
    permission: PermissionState.authorized,
    media: list,
    albums: <AssetPathEntity>[],
  );
  @override
  Future<Set<String>> remove(List<Media> requested) async {
    calls++;
    final removed = requested.take(allow).map((m) => m.key).toSet();
    list.removeWhere((m) => removed.contains(m.key));
    return removed;
  }
}

void main() {
  sqfliteFfiInit();
  late Sift s;
  late FakeGallery gallery;
  late Directory temp;
  Future<Sift> open() => Sift.open(
    factory: databaseFactoryFfi,
    gallery: gallery,
    path: '${temp.path}/test.db',
  );
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('sift_test_');
    gallery = FakeGallery();
    s = await open();
    await s.refresh();
  });
  tearDown(() async {
    await s.db.close();
    await temp.delete(recursive: true);
  });
  test(
    'opens after an upgrade, also when an earlier version was in between',
    () async {
      await s.db.insert('scans', {'media': 'a', 'visual': 7, 'focus': 40.0});
      for (final kept in [true, false]) {
        // An older app writes its own number, and never drops the column.
        if (!kept) await s.db.execute('ALTER TABLE scans DROP COLUMN bytes');
        await s.db.execute('PRAGMA user_version=4');
        await s.db.close();
        s = await open();
        final row = (await s.db.query('scans', where: "media='a'")).single;
        expect((row['visual'], row['bytes']), (7, null));
      }
    },
  );

  test('favourites persist independently of review and deletion', () async {
    final video = s.media.last;
    await s.favourite([video], true);
    expect(s.reviewed, 0);
    final round = (await s.start('Test', [video], 10))!;
    await s.decide({video: Decision.star}, round: round);
    await s.undo(round);
    expect(s.favourites.contains(video.key), true);
    await s.decide({video: Decision.trash}, round: round);
    await s.db.close();
    s = await open();
    await s.refresh();
    expect(s.marked.types, '1 video');
    expect(s.marked.size, 300);
    expect(s.favourites.single, video.key);
    await s.favourite([video], false);
    expect(s.pending.single.key, video.key);
    gallery.allow = 1;
    final receipt = MediaTotals();
    await s.deleteSelected(
      {video.key},
      onConfirmed: (items) {
        for (final m in items) {
          receipt.change(m, 1);
        }
      },
    );
    expect(receipt.videos, 1);
    expect(receipt.size, 300);
    expect(s.marked.count, 0);
  });
  test('a growing queue preserves order, cap and restart progress', () async {
    final r = (await s.start(blurFeed, s.images.take(1), 2, feed: blurFeed))!;
    await s.decide({s.images.first: Decision.keep}, round: r);
    await s.extend(r, s.media);
    await s.extend(r, s.media);
    expect(r.keys.length, 2);
    await s.db.close();
    s = await open();
    await s.refresh();
    final restored = s.unfinished.single;
    expect(restored.source, blurFeed);
    expect(restored.growing, false);
    expect(s.upcoming(restored).single.key, s.media[1].key);
  });
  test('resume, undo, and reset never touch original files', () async {
    await s.set('videos', false);
    final r = (await s.start('Recent', s.media, 10))!;
    expect(r.keys.length, 2);
    await s.decide({s.media.first: Decision.trash}, round: r, elapsed: 7);
    expect(s.pending.length, 1);
    expect(s.today, 1);
    await s.db.close();
    s = await open();
    await s.refresh();
    final saved = s.unfinished.single;
    expect(saved.elapsed, 7);
    expect(s.upcoming(saved).first.id, '2');
    await s.undo(saved);
    expect(s.today, 0);
    expect(s.pending, isEmpty);
    await s.decide({s.media.first: Decision.star}, round: saved);
    await s.db.close();
    s = await open();
    await s.refresh();
    expect(s.states.values.single, Decision.star);
    await s.reset();
    expect(s.rounds, isEmpty);
    expect(s.states, isEmpty);
    expect(s.flag('videos', true), false);
    expect(gallery.calls, 0);
    expect(gallery.list.length, 3);
  });
  test(
    'cancel, partial success, restore, and deletion totals after restart',
    () async {
      await s.decide({for (final m in s.media) m: Decision.trash});
      final keys = s.pending.map((m) => m.key).toSet();
      expect(await s.deleteSelected(keys), 0);
      expect(s.pending.length, 3);
      expect(s.recovered, 0);
      gallery.allow = 1;
      expect(await s.deleteSelected(keys), 1);
      expect(s.deleted, 1);
      expect(s.recovered, 100);
      expect(s.pending.length, 2);
      await s.decide({s.pending.first: Decision.keep});
      await s.db.close();
      s = await open();
      await s.refresh();
      expect(s.deleted, 1);
      expect(s.recovered, 100);
      expect(s.pending.single.id, '3');
      expect(s.today, 3);
    },
  );
  test(
    'replaced or inaccessible files are never passed to the delete API',
    () async {
      final original = s.media.first;
      await s.decide({original: Decision.trash});
      gallery.list = [sample(1, revision: 9)];
      await s.refresh();
      expect(s.pending, isEmpty);
      expect(await s.deleteSelected({original.key}), 0);
      expect(gallery.calls, 0);
    },
  );
  test(
    'session completion supports final undo and protects later edits',
    () async {
      final r = (await s.start('Recent', s.media, 1))!;
      final m = s.media.first;
      await s.decide({m: Decision.keep}, round: r);
      await s.finish(r, 5);
      await s.reopenAndUndo(r);
      expect(s.unfinished.single.count, 0);
      await s.decide({m: Decision.trash}, round: r);
      await s.decide({m: Decision.keep});
      expect(s.canUndo(r), false);
    },
  );
}
