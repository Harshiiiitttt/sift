import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:photo_manager/photo_manager.dart';
import 'package:sift/analysis.dart';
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

class Shot extends Media {
  Shot(int i, this.png, int size, this.log, {this.source, bool screen = false})
    : super(
        AssetEntity(
          id: 'shot-$i',
          typeInt: 1,
          width: 64,
          height: 64,
          title: screen ? 'Screenshot_$i' : 'Photo $i',
          modifiedDateSecond: 1,
        ),
        size,
      );
  final Uint8List png;
  final File? source;
  final List<String> log;
  @override
  Future<Uint8List?> thumbnail(int side) async {
    log.add(side == 1280 ? 'text' : 'visual');
    return png;
  }

  @override
  Future<File?> file({bool original = false}) async {
    log.add('hash');
    return source;
  }
}

class Clips extends Gallery {
  Clips(this.items);
  List<Media> items;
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

  group('background warmup', () {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    late Directory dir;
    late List<String> log;
    late File file;
    final png = Uint8List.fromList(
      img.encodePng(img.Image(width: 64, height: 64)),
    );
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('sift_warm');
      file = await File('${dir.path}/a').writeAsBytes([1, 2, 3]);
      log = [];
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        device,
        (call) async => 'Grand total 12.90',
      );
    });
    tearDown(() async {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(device, null);
      await dir.delete(recursive: true);
    });
    Future<Sift> open(List<Media> items) async {
      final s = await Sift.open(
        factory: databaseFactoryFfi,
        path: '${dir.path}/warm.db',
        gallery: Clips(items),
      );
      await s.refresh();
      return s;
    }

    bool ready(Sift s) => !SmartMode.values.any(s.discovery.busy);

    test('prepares every category, in order, and keeps the results', () async {
      // More photos than the old 20-item cap, and two files of equal size.
      final items = [
        for (int i = 0; i < 24; i++)
          Shot(i, png, i < 2 ? 3 : 100 + i, log, source: file, screen: i >= 22),
      ];
      final s = await open(items);
      s.discovery.start();
      await until(() => ready(s));
      expect(log, [
        ...List.filled(2, 'hash'),
        ...List.filled(24, 'visual'),
        ...List.filled(2, 'text'),
      ]);
      int found(SmartMode m) =>
          s.discovery.groups[m]!.values.fold(0, (n, g) => n + g.length);
      expect(found(SmartMode.blur), 24);
      expect(found(SmartMode.similar), 24);
      expect(found(SmartMode.screenshots), 2);
      expect(found(SmartMode.duplicates), 2);
      s.discovery.dispose();
      await s.db.close();

      log.clear();
      final again = await open(items);
      again.discovery.start();
      await until(() => ready(again));
      expect(log, isEmpty);
      expect(again.discovery.groups[SmartMode.similar]!.values.single, items);
      again.discovery.dispose();
      await again.db.close();
    });

    test('waits for sessions and yields to an opened category', () async {
      final s = await open([
        for (int i = 0; i < 12; i++)
          Shot(i, png, 100 + i, log, screen: i == 11),
      ]);
      s.discovery.suspendWarmup = true;
      s.discovery.start();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(log, isEmpty);
      s.discovery.suspendWarmup = false;
      s.discovery.wake();
      await until(() => log.isNotEmpty);
      s.discovery.watch(s, SmartMode.screenshots);
      await until(() => !s.discovery.busy(SmartMode.screenshots));
      expect(log.indexOf('text'), lessThanOrEqualTo(2));
      // Closing it resumes the rest without another trigger.
      s.discovery.leave(s);
      await until(() => ready(s));
      expect(log.where((e) => e == 'visual').length, 12);
      s.discovery.dispose();
      await s.db.close();
    });

    test('gives way while the screen is in use', () async {
      final s = await open([
        for (int i = 0; i < 6; i++) Shot(i, png, 100 + i, log),
      ]);
      s.discovery.touch();
      s.discovery.start();
      await Future<void>.delayed(const Duration(milliseconds: 700));
      // The item already in hand finishes. The rest wait for a quiet moment.
      expect(log.length, lessThanOrEqualTo(1));
      await until(() => ready(s));
      expect(log.length, 6);
      s.discovery.dispose();
      await s.db.close();
    });

    test('a file of unknown size is measured, not compared with all', () async {
      // The first two hold three bytes, though only one is listed that way.
      final s = await open([
        Shot(0, png, 0, log, source: file),
        Shot(1, png, 3, log, source: file),
        for (int i = 2; i < 40; i++) Shot(i, png, i * 10, log, source: file),
      ]);
      s.discovery.start();
      await until(() => !s.discovery.busy(SmartMode.duplicates));
      expect(
        s.discovery.groups[SmartMode.duplicates]!.values.single.map(
          (m) => m.id,
        ),
        unorderedEquals(['shot-0', 'shot-1']),
      );
      // Once to measure, then once for each of the two that match in size.
      expect(log.where((e) => e == 'hash').length, 3);
      await until(() => ready(s));
      s.discovery.dispose();
      await s.db.close();
    });

    test('an empty duplicates scan ends, also with unreadable files', () async {
      final s = await open([
        for (int i = 0; i < 6; i++) Shot(i, png, 100 + i, log, source: file),
        // Two of one size that the system will not hand over, and one unsized.
        for (int i = 6; i < 8; i++) Shot(i, png, 500, log),
        Shot(8, png, 0, log),
      ]);
      s.discovery.watch(s, SmartMode.duplicates);
      s.discovery.start();
      await until(() => !s.discovery.busy(SmartMode.duplicates));
      expect(s.discovery.groups[SmartMode.duplicates], isEmpty);
      expect(s.discovery.error, isNull);
      expect(s.discovery.failed(SmartMode.duplicates), 3);
      final checked = s.discovery.progress(SmartMode.duplicates)!;
      expect(checked, (done: 3, total: 3));
      s.discovery.dispose();
      await s.db.close();
    });

    test('long files are read whole only when their ends agree', () async {
      Future<File> long(String name, {int first = 0, int middle = 0}) {
        final data = Uint8List(wholeFile + 5000);
        data[0] = first;
        data[data.length ~/ 2] = middle;
        return File('${dir.path}/$name').writeAsBytes(data);
      }

      final a = await long('long-a');
      final clips = [
        Clip(1, a),
        Clip(2, a),
        Clip(3, await long('long-b', first: 1)),
        // The same ends as the first two, and other contents.
        Clip(4, await long('long-c', middle: 1)),
      ];
      final s = await open(clips);
      s.discovery.start();
      await until(() => ready(s));
      final found = s.discovery.groups[SmartMode.duplicates]!.values;
      expect(
        found.where((g) => g.length > 1).single.map((m) => m.id),
        unorderedEquals(['clip-1', 'clip-2']),
      );
      expect(clips.map((m) => m.reads), [2, 2, 1, 2]);
      s.discovery.dispose();
      await s.db.close();

      // Everything is known the next time.
      final again = await open(clips);
      again.discovery.start();
      await until(() => ready(again));
      expect(clips.map((m) => m.reads), [2, 2, 1, 2]);
      expect(
        again.discovery.groups[SmartMode.duplicates]!.values.where(
          (g) => g.length > 1,
        ),
        hasLength(1),
      );
      again.discovery.dispose();
      await again.db.close();
    });

    test('a full hash from an older version is still matched', () async {
      final data = Uint8List(wholeFile + 5000);
      final a = await File('${dir.path}/old').writeAsBytes(data);
      final clips = [Clip(1, a), Clip(2, a), Clip(3, a)];
      final s = await open(clips);
      await s.db.insert('scans', {
        'media': clips[1].scanKey,
        'hash': await fileDigest(a.path),
      });
      s.discovery.start();
      await until(() => ready(s));
      expect(s.discovery.groups[SmartMode.duplicates]!.values.single.length, 3);
      expect(clips[1].reads, 0);
      s.discovery.dispose();
      await s.db.close();
    });

    test('a changed gallery keeps what was already found', () async {
      final items = [
        for (int i = 0; i < 6; i++) Shot(i, png, 100 + i, log, source: file),
      ];
      final gallery = Clips(items);
      final s = await Sift.open(
        factory: databaseFactoryFfi,
        path: '${dir.path}/warm.db',
        gallery: gallery,
      );
      await s.refresh();
      s.discovery.start();
      await until(() => ready(s));
      log.clear();
      gallery.items = [Shot(9, png, 900, log), ...items];
      await s.refresh();
      await until(() => ready(s) && log.isNotEmpty);
      expect(log, ['visual']);
      expect(s.discovery.groups[SmartMode.blur]!.values.single.length, 7);
      s.discovery.dispose();
      await s.db.close();
    });
  });
}
