import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sift/discovery.dart';
import 'package:sift/gallery.dart';
import 'package:sift/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class Clip extends Media {
  Clip(int i, this.source, {this.gate})
    : super(
        AssetEntity(
          id: 'clip-$i',
          typeInt: 2,
          width: 640,
          height: 480,
          modifiedDateSecond: 1,
        ),
        source.lengthSync(),
      );
  final File source;
  final Completer<void>? gate;
  int reads = 0;
  @override
  Future<File?> file({bool original = false}) async {
    reads++;
    if (gate != null) await gate!.future;
    return source;
  }
}

class Clips extends Gallery {
  Clips(this.items);
  final List<Media> items;
  @override
  Future<GalleryResult> load({
    bool ask = false,
    void Function(List<Media>)? firstPage,
  }) async => (
    permission: PermissionState.authorized,
    media: items,
    albums: <AssetPathEntity>[],
  );
}

Future<void> until(bool Function() ready) async {
  final timer = Stopwatch()..start();
  while (!ready()) {
    if (timer.elapsed.inSeconds > 12) fail('timed out waiting for scan');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  sqfliteFfiInit();
  test(
    'video matches appear during hashing, other file contents excluded and cache survives restart',
    () async {
      final dir = await Directory.systemTemp.createTemp('sift_scan');
      final a = await File('${dir.path}/a').writeAsBytes([1, 2, 3]);
      final b = await File('${dir.path}/b').writeAsBytes([3, 2, 1]);
      final gate = Completer<void>();
      final clips = [Clip(1, a), Clip(2, a), Clip(3, b, gate: gate)];
      Future<Sift> open() async {
        final s = await Sift.open(
          factory: databaseFactoryFfi,
          path: '${dir.path}/test.db',
          gallery: Clips(clips),
        );
        await s.refresh();
        s.discovery.watch(s, SmartMode.duplicates);
        s.discovery.start();
        return s;
      }

      final first = await open();
      await until(() => clips.last.reads == 1);
      expect(
        first.discovery.groups[SmartMode.duplicates]!.values.single.length,
        2,
      );
      expect(first.discovery.busy(SmartMode.duplicates), true);
      gate.complete();
      await until(() => !first.discovery.busy(SmartMode.duplicates));
      expect(first.discovery.groups[SmartMode.duplicates]!.length, 2);
      first.discovery.dispose();
      await first.db.close();
      final second = await open();
      await until(() => !second.discovery.busy(SmartMode.duplicates));
      expect(clips.map((m) => m.reads), [1, 1, 1]);
      expect(
        second.discovery.groups[SmartMode.duplicates]!.values.first.length,
        2,
      );
      second.discovery.dispose();
      await second.db.close();
      await dir.delete(recursive: true);
    },
  );
}
