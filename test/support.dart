import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sift/gallery.dart';
import 'package:sift/main.dart';
import 'package:sift/review.dart';
import 'package:sift/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final coast = File('assets/coast.jpg').readAsBytesSync();

// One item a day, newest first, unless told otherwise.
class Pic extends Media {
  Pic(
    int i, {
    Duration? age,
    bool video = false,
    bool screen = false,
    int? size,
  }) : super(
         AssetEntity(
           id: '$i',
           typeInt: video ? 2 : 1,
           width: 900,
           height: 1100,
           duration: video ? 42 : 0,
           title: screen ? 'Screenshot_$i' : 'Item $i',
           relativePath: 'DCIM/Camera/',
           createDateSecond:
               DateTime.now()
                   .subtract(age ?? Duration(days: i))
                   .millisecondsSinceEpoch ~/
               1000,
         ),
         size ?? 5000000 + i,
       );
  @override
  Future<Uint8List?> thumbnail(int side) async => coast;
  @override
  Future<File?> file({bool original = false}) async =>
      video ? null : File('assets/coast.jpg');
}

class Pics extends Gallery {
  Pics(this.items);
  List<Media> items;
  int loads = 0;
  @override
  Future<GalleryResult> load({
    bool ask = false,
    void Function(List<Media>)? firstPage,
  }) async {
    loads++;
    return (
      permission: PermissionState.authorized,
      media: items,
      albums: <AssetPathEntity>[],
    );
  }
}

Future<void> loadFonts() async {
  sqfliteFfiInit();
  for (final (name, file) in const [
    ('Inter', 'assets/Inter.ttf'),
    (
      'packages/lucide_icons_flutter/Lucide',
      'packages/lucide_icons_flutter/assets/lucide.ttf',
    ),
  ]) {
    await (FontLoader(name)..addFont(rootBundle.load(file))).load();
  }
}

Future<void> work(WidgetTester tester, [int rounds = 4]) async {
  for (int i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

// The whole app over [items], past the tutorial, with scans held back.
Future<Sift> launchApp(
  WidgetTester tester,
  List<Media> items, {
  bool still = false,
  String theme = 'dark',
  Size size = const Size(390, 844),
  double text = 1,
  Gallery? gallery,
  Future<void> Function(Sift s)? prepare,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final s = (await tester.runAsync(() async {
    final s = await Sift.open(
      factory: databaseFactoryFfi,
      gallery: gallery ?? Pics(items),
    );
    await s.set('onboarded', true);
    await s.set('theme', theme);
    if (still) await s.set('motion', true);
    await s.refresh();
    await prepare?.call(s);
    return s;
  }))!;
  s.discovery.suspendWarmup = true;
  addTearDown(s.db.close);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [siftProvider.overrideWith((ref) => s)],
      child: const App(),
    ),
  );
  await work(tester);
  return s;
}

Future<void> closeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 5));
}

// Draws the thumb along its bar by [share] of the way, and lets go.
Future<void> slide(WidgetTester tester, [double share = 1]) async {
  final bar = tester.getRect(find.byType(DeleteSlider));
  final hand = await tester.startGesture(bar.centerLeft + const Offset(32, 0));
  final travel = (bar.width - DeleteSlider.height) * share;
  for (int i = 0; i < 10; i++) {
    await hand.moveBy(Offset(travel / 10, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pump(const Duration(milliseconds: 180));
  await hand.up();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
}
