// Prints timings with --dart-define=SIFT_SPEED=true. Not a pass or fail check.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sift/analysis.dart';
import 'package:sift/gallery.dart';
import 'package:sift/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class Shelf extends Gallery {
  @override
  Future<GalleryResult> load({
    bool ask = false,
    void Function(List<Media>)? firstPage,
  }) async => (
    permission: PermissionState.authorized,
    media: [
      for (int i = 0; i < 20000; i++)
        Media(
          AssetEntity(
            id: '$i',
            typeInt: 1,
            width: 900,
            height: 1100,
            createDateSecond: 1766350000 - i * 9000,
          ),
          3000000 + i,
        ),
    ],
    albums: <AssetPathEntity>[],
  );
}

void main() {
  test('timings', () async {
    sqfliteFfiInit();
    final s = await Sift.open(factory: databaseFactoryFfi, gallery: Shelf());
    await s.refresh();
    await s.decide({for (final m in s.media.take(8000)) m: Decision.keep});
    void time(String name, int runs, void Function() work) {
      for (int i = 0; i < runs; i++) {
        work();
      }
      final t = Stopwatch()..start();
      for (int i = 0; i < runs; i++) {
        work();
      }
      // ignore: avoid_print
      print('SPEED $name ${(t.elapsedMicroseconds / runs).round()} us');
    }

    time('home-totals', 40, () {
      s.progress(s.media);
      s.progress(s.memories);
      s.progress(s.months.values.first);
    });
    final jpeg = File('assets/coast.jpg').readAsBytesSync();
    time('blur-analysis', 15, () => features(jpeg));
    // ignore: avoid_print
    print('SPEED focus ${features(jpeg)}');
    await s.db.close();
  }, skip: !const bool.fromEnvironment('SIFT_SPEED'));
}
