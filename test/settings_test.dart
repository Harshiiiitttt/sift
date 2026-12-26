import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sift/design.dart';
import 'package:sift/gallery.dart';
import 'package:sift/library.dart';
import 'package:sift/media.dart';
import 'package:sift/navigation.dart';
import 'package:sift/settings.dart';
import 'package:sift/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final pictures = [
  for (final name in ['coast', 'bridge', 'city'])
    File('assets/$name.jpg').readAsBytesSync(),
];
// Portrait, landscape, square, an extreme panorama, a tall screenshot, unknown.
const shapes = [
  (900, 1200),
  (1600, 1200),
  (1000, 1000),
  (6000, 900),
  (900, 3000),
  (0, 0),
];

class Item extends Media {
  Item(int i)
    : super(
        AssetEntity(
          id: '$i',
          typeInt: i % 5 == 1 ? 2 : 1,
          width: shapes[i % shapes.length].$1,
          height: shapes[i % shapes.length].$2,
          duration: i % 5 == 1 ? 73 : 0,
          title: 'Item $i',
          createDateSecond:
              DateTime(
                2026,
                12,
                20,
              ).subtract(Duration(days: i)).millisecondsSinceEpoch ~/
              1000,
        ),
        2000000,
      );
  @override
  Future<Uint8List?> thumbnail(int side) async => pictures[int.parse(id) % 3];
}

class Items extends Gallery {
  Items(this.count);
  final int count;
  @override
  Future<GalleryResult> load({
    bool ask = false,
    void Function(List<Media>)? firstPage,
  }) async => (
    permission: PermissionState.authorized,
    media: List<Media>.generate(count, Item.new),
    albums: <AssetPathEntity>[],
  );
  @override
  Future<List<AssetPathEntity>> folders() async => [
    AssetPathEntity(id: 'family', name: 'Family'),
  ];
  @override
  Future<Set<String>> album(AssetPathEntity path) async => {};
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    for (final (name, file) in const [
      ('Inter', 'assets/Inter.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      (
        'packages/lucide_icons_flutter/Lucide',
        'packages/lucide_icons_flutter/assets/lucide.ttf',
      ),
    ]) {
      await (FontLoader(name)..addFont(rootBundle.load(file))).load();
    }
  });

  final boundary = GlobalKey();
  Future<Sift> open(
    WidgetTester tester,
    Widget home, {
    int count = 40,
    // The tab whose bar is shown, or none for a page above them.
    int? tab = 2,
    InkSet ink = InkSet.light,
    Size size = const Size(390, 844),
    double text = 1,
    bool still = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = (await tester.runAsync(() async {
      final s = await Sift.open(
        factory: databaseFactoryFfi,
        gallery: Items(count),
      );
      await s.refresh();
      return s;
    }))!;
    addTearDown(s.db.close);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            extendBody: true,
            body: home,
            bottomNavigationBar: tab == null
                ? null
                : SiftNav(index: tab, select: (_) {}),
          ),
        ),
        GoRoute(
          path: '/stats',
          builder: (_, _) => const Scaffold(body: Text('stats page')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: ProviderScope(
          overrides: [siftProvider.overrideWith((ref) => s)],
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: ink.theme(),
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(text),
                disableAnimations: still,
              ),
              child: child!,
            ),
          ),
        ),
      ),
    );
    return s;
  }

  Future<void> work(WidgetTester tester) async {
    for (int i = 0; i < 7; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  // Writes .tools/<name>.png when run with --dart-define=SIFT_PREVIEW=true.
  Future<void> capture(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('SIFT_PREVIEW')) return;
    await tester.runAsync(() async {
      final box =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 1.5);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '.tools/v3-$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  Rect tile(WidgetTester tester, int i) => tester.getRect(
    find.byWidgetPredicate((w) => w is MediaTile && w.item.id == '$i'),
  );

  for (final (ink, name) in const [
    (InkSet.light, 'light'),
    (InkSet.dark, 'dark'),
  ]) {
    testWidgets('dynamic keeps proportions and flips to square ($name)', (
      tester,
    ) async {
      final s = await open(tester, const LibraryPage(), ink: ink);
      await work(tester);
      await capture(tester, 'library-$name');
      // Two columns, 14 in from the edges and 6 apart.
      const cell = (390 - 28 - 6) / 2;
      final (first, second, third) = (
        tile(tester, 0),
        tile(tester, 1),
        tile(tester, 2),
      );
      expect((first.left, first.width), (14, cell));
      expect((second.left, second.width), (14 + cell + 6, cell));
      expect(first.height, closeTo(cell / .75, .01));
      expect(second.height, closeTo(cell / (4 / 3), .01));
      // The landscape ended sooner, so the next photo goes under it.
      expect(third.left, second.left);
      expect(third.top, closeTo(second.bottom + 6, .01));
      expect(third.height, closeTo(cell, .01));
      expect(tile(tester, 3).height, closeTo(cell / 1.68, .01));

      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'Square grid layout',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final part = tile(tester, 0);
      expect(part.width, inExclusiveRange(128, cell));
      await capture(tester, 'library-flip-$name');
      await work(tester);
      expect(s.prefs['libraryLayout'], 'square');
      expect(tile(tester, 0).size, const Size(128, 128));
      expect(tile(tester, 3).left, 0);
      await tester.tap(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics && w.properties.label == 'Dynamic masonry layout',
        ),
      );
      await work(tester);
      expect(s.prefs['libraryLayout'], 'dynamic');
      expect(tile(tester, 0), first);
      // Again for more columns, and round to two.
      await tester.tap(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics && w.properties.label == 'Dynamic masonry layout',
        ),
      );
      await work(tester);
      expect(tile(tester, 0).width, closeTo((390 - 28 - 12) / 3, .01));
      await tester.tap(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics && w.properties.label == 'Dynamic masonry layout',
        ),
      );
      await work(tester);
      expect(tile(tester, 0), first);

      // Select waits for the first photo, and dragging covers a run of them.
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();
      expect(find.text('0 selected'), findsOneWidget);
      await tester.tap(find.byType(MediaTile).first);
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      expect(tile(tester, 0).width, closeTo(cell * .965, .01));
      await tester.tap(find.byType(MediaTile).first);
      await tester.pumpAndSettle();
      expect(find.text('0 selected'), findsOneWidget);
      final g = await tester.startGesture(tile(tester, 0).center);
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pump();
      await g.moveTo(tile(tester, 2).center);
      await tester.pump();
      expect(find.text('3 selected'), findsOneWidget);
      await g.up();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Select'), findsOneWidget);

      // Search opens in place and closes again.
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'item 12');
      await tester.pumpAndSettle();
      expect(find.byType(MediaTile), findsOneWidget);
      await tester.tap(find.byTooltip('Close search'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('40'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('settings change what they name ($name)', (tester) async {
      final s = await open(tester, const SettingsPage(), tab: null, ink: ink);
      s.recovered = 1420000000;
      await tester.runAsync(() => s.set('theme', name));
      await work(tester);
      await capture(tester, 'settings-$name');
      expect(find.text('1.42 GB  freed'), findsOneWidget);
      expect(find.text('Next: 2 GB'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        closeTo(.71, .001),
      );
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        // Clear of the floating tab bar.
        if (find.byType(BottomSheet).evaluate().isEmpty &&
            find.byType(Dialog).evaluate().isEmpty &&
            tester.getCenter(target).dy > 730) {
          await tester.drag(find.byType(ListView).first, const Offset(0, -200));
          await tester.pumpAndSettle();
        }
        await tester.tap(target);
        await work(tester);
      }

      Future<void> shut() async {
        await tester.tapAt(const Offset(195, 30));
        await work(tester);
      }

      await tap(find.text('Auto'));
      expect(s.prefs['theme'], 'system');
      await tap(find.text('Haptic feedback'));
      expect(s.prefs['haptic'], false);

      await tap(find.text('Swipe gestures'));
      await tap(find.text('Reverse swipe directions'));
      await tap(find.text('Relaxed'));
      await tap(find.text('Reduce motion'));
      expect(
        (s.prefs['reverse'], s.prefs['sensitivity'], s.prefs['motion']),
        (true, 'relaxed', true),
      );
      await capture(tester, 'settings-gestures-$name');
      await shut();
      expect(find.text('Right deletes · Relaxed'), findsOneWidget);

      await tap(find.text('Default session'));
      expect(find.text('20 items'), findsNothing);
      await tap(find.text('50 items'));
      expect(s.limit, 50);
      await tap(find.text('Include videos'));
      expect(s.prefs['videos'], false);
      expect(find.text('Off · 20 items goal'), findsOneWidget);
      await tap(find.text('Daily reminder'));
      expect(find.text('Reminder time'), findsOneWidget);
      await tap(find.text('Daily goal'));
      await tap(find.text('30 items').last);
      await shut();
      expect(find.text('Off · 30 items goal'), findsOneWidget);

      await tap(find.text('Protected albums'));
      await tap(find.text('Family'));
      await shut();
      expect(find.text('1 locked'), findsOneWidget);
      expect(find.text('Full access'), findsOneWidget);
      expect(find.text('Clear cache'), findsOneWidget);
      await tap(find.text('Reset cleaning history'));
      expect(find.text('Reset cleaning history?'), findsOneWidget);
      await tap(find.text('Reset'));
      expect(s.recovered, 0);
      await tester.pumpAndSettle(const Duration(seconds: 5));
      await tap(find.text('Privacy policy'));
      expect(find.text('Privacy at Sift'), findsOneWidget);
      await tap(find.text('Done'));
      expect(find.text('Sift 1.1.0 (3)'), findsOneWidget);
      await capture(tester, 'settings-end-$name');

      await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
      await tester.pumpAndSettle();
      await tap(find.text('On-device'));
      expect(find.text('Privacy at Sift'), findsOneWidget);
      await tap(find.text('Done'));
      await tap(find.text('Statistics'));
      expect(find.text('stats page'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('ten thousand shapes scroll, scrub and stay in order', (
    tester,
  ) async {
    await open(tester, const LibraryPage(), count: 10000);
    await work(tester);
    final scroll = tester.widget<GridView>(find.byType(GridView)).controller!;
    final watch = Stopwatch()..start();
    for (final share in [.5, .9, 1.0, .25, 0.0]) {
      scroll.jumpTo(scroll.position.maxScrollExtent * share);
      await tester.pump();
      final shown = tester
          .widgetList<MediaTile>(find.byType(MediaTile))
          .map((t) => int.parse(t.item.id))
          .toList();
      expect(shown.length, inInclusiveRange(3, 40));
      expect(shown.reduce((a, b) => a > b ? a : b), lessThan(10000));
      if (share == 1) expect(shown, contains(9999));
      if (share == 0) expect(shown, contains(0));
    }
    // Far below what placing everything again for each frame would take.
    expect(watch.elapsedMilliseconds, lessThan(5000));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (width, text) in const [
    (320.0, 1.0),
    (320.0, 1.15),
    (320.0, 2.0),
  ]) {
    testWidgets('library and settings fit at $width, text x$text', (
      tester,
    ) async {
      for (final (page, name, tab) in const [
        (LibraryPage(), 'library', 2),
        (SettingsPage(), 'settings', null),
      ]) {
        final s = await open(
          tester,
          page,
          tab: tab,
          size: Size(width, 640),
          text: text,
          still: true,
        );
        await work(tester);
        expect(tester.takeException(), isNull, reason: name);
        await capture(tester, 'narrow-$name-$text');
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -900));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$name, scrolled');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(s.db.close);
      }
    });
  }
}
