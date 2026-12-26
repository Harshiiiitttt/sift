import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_view/photo_view.dart';
import 'package:sift/browse.dart';
import 'package:sift/deck.dart';
import 'package:sift/design.dart';
import 'package:sift/discovery.dart';
import 'package:sift/gallery.dart';
import 'package:sift/icons.dart';
import 'package:sift/library.dart';
import 'package:sift/media.dart';
import 'package:sift/session.dart';
import 'package:sift/statistics.dart';
import 'package:sift/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final pictures = [
  for (final name in ['coast', 'bridge', 'city'])
    File('assets/$name.jpg').readAsBytesSync(),
];

class Item extends Media {
  Item(int i)
    : super(
        AssetEntity(
          id: '$i',
          typeInt: 1,
          width: 900,
          height: 1100,
          title: 'Item $i',
          createDateSecond:
              DateTime(
                2025,
                11,
                28,
              ).subtract(Duration(days: i)).millisecondsSinceEpoch ~/
              1000,
        ),
        3000000,
      );
  @override
  Future<Uint8List?> thumbnail(int side) async => pictures[int.parse(id) % 3];
  @override
  Future<File?> file({bool original = false}) async => File('assets/coast.jpg');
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
    int count,
    Widget Function(Sift) home, {
    InkSet ink = InkSet.dark,
    bool still = false,
    Future<void> Function(Sift)? before,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = (await tester.runAsync(() async {
      final s = await Sift.open(
        factory: databaseFactoryFfi,
        gallery: Items(count),
      );
      await s.refresh();
      await before?.call(s);
      return s;
    }))!;
    addTearDown(s.db.close);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: ProviderScope(
          overrides: [siftProvider.overrideWith((ref) => s)],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ink.theme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: still),
              child: child!,
            ),
            home: home(s),
          ),
        ),
      ),
    );
    return s;
  }

  // Lets database and image work finish without moving the animation clock.
  Future<void> real(WidgetTester tester) async {
    for (int i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
  }

  // Writes .tools/<name>.png when run with --dart-define=SIFT_PREVIEW=true.
  Future<void> capture(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('SIFT_PREVIEW')) return;
    await tester.runAsync(() async {
      final box =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await box.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '.tools/motion-$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  Rect tile(WidgetTester tester, int i) => tester.getRect(
    find.byWidgetPredicate((w) => w is MediaTile && w.item.id == '$i'),
  );

  for (final deep in [false, true]) {
    testWidgets('a pinch rearranges the library around the fingers '
        '(scrolled: $deep)', (tester) async {
      final s = await open(
        tester,
        900,
        (_) => const Scaffold(body: LibraryPage()),
        before: (s) => s.set('libraryLayout', 'square'),
      );
      await real(tester);
      await tester.pumpAndSettle();
      final grid = find.byType(GridView);
      final scroll = tester.widget<GridView>(grid).controller!;
      if (deep) {
        scroll.jumpTo(9000);
        await tester.pump();
        await real(tester);
      }
      final middle = tester.getCenter(grid);
      MediaTile under() => tester.widget<MediaTile>(
        find
            .byWidgetPredicate(
              (w) =>
                  w is MediaTile &&
                  tester.getRect(find.byWidget(w)).inflate(2).contains(middle),
            )
            .first,
      );
      final held = int.parse(under().item.id);
      final before = tile(tester, held);
      final a = await tester.startGesture(middle - const Offset(40, 0));
      final b = await tester.startGesture(
        middle + const Offset(40, 0),
        pointer: deep ? 901 : 900,
      );
      // Spreading to 1.2 times: three columns become two and a half.
      await a.moveBy(const Offset(-8, 0));
      await b.moveBy(const Offset(8, 0));
      await tester.pump();
      final part = tile(tester, held);
      expect(part.width, greaterThan(before.width + 10));
      expect(part.width, lessThan(190));
      expect(part.top - 4, lessThan(middle.dy));
      expect(part.bottom + 4, greaterThan(middle.dy));
      expect(s.prefs['grid'], isNull);
      await capture(tester, 'pinch-$deep');
      await a.moveBy(const Offset(-6, 0));
      await b.moveBy(const Offset(6, 0));
      await tester.pump();
      await a.up();
      await b.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await real(tester);
      await tester.pumpAndSettle();
      expect(s.prefs['grid'], 2);
      expect(tile(tester, held).width, 193);
      expect(tile(tester, held).inflate(4).top, lessThan(middle.dy));
      expect(tile(tester, held).inflate(4).bottom, greaterThan(middle.dy));
      expect(find.byType(Viewer), findsNothing);
      expect(find.text('1 selected'), findsNothing);

      // One finger scrolls again afterwards.
      final at = scroll.offset;
      await tester.drag(grid, const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(at + 100));

      // Tapping the chosen layout again reaches every size without a pinch.
      for (final columns in [3, 4, 5, 2]) {
        await tester.tap(
          find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == 'Square grid layout',
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(milliseconds: 500));
        await real(tester);
        await tester.pumpAndSettle();
        expect(s.prefs['grid'], columns);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final still in [false, true]) {
    testWidgets('double tap zooms to the spot and back (still: $still)', (
      tester,
    ) async {
      await open(
        tester,
        1,
        (s) => Builder(
          builder: (context) => TextButton(
            onPressed: () => preview(context, s.media.first),
            child: const Text('Open'),
          ),
        ),
        still: still,
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await real(tester);
      await tester.pump(const Duration(milliseconds: 100));
      await real(tester);
      final view = tester.widget<PhotoView>(find.byType(PhotoView));
      final photo = view.controller!;
      for (int i = 0; i < 20 && photo.scale == null; i++) {
        await real(tester);
      }
      final fit = photo.scale!;
      final center = tester.getCenter(find.byType(PhotoView));
      Future<void> twice(Offset at) async {
        await tester.tapAt(at);
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tapAt(at);
        await tester.pump();
        if (!still) {
          await tester.pump(const Duration(milliseconds: 60));
          expect(photo.scale, isNot(anyOf(fit, fit * 2.5)));
        }
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
      }

      const spot = Offset(60, -50);
      await twice(center + spot);
      expect(photo.scale, closeTo(fit * 2.5, .0001));
      // What was under the finger still is.
      expect(photo.position.dx, closeTo(spot.dx * -1.5, .5));
      expect(photo.position.dy, closeTo(spot.dy * -1.5, .5));
      await twice(center);
      expect(photo.scale, closeTo(fit, .0001));
      expect(photo.position, Offset.zero);
      // Dragging down still closes it.
      await tester.timedDragFrom(
        center,
        const Offset(0, 300),
        const Duration(milliseconds: 300),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(Viewer), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final (ink, name) in const [
    (InkSet.dark, 'dark'),
    (InkSet.light, 'light'),
  ]) {
    testWidgets('the last card uncovers a check, then the summary ($name)', (
      tester,
    ) async {
      late Round round;
      final s = await open(
        tester,
        2,
        (_) => SessionPage(round),
        ink: ink,
        before: (s) async => round = (await s.start('Recent', s.media, 0))!,
      );
      await real(tester);
      await tester.pumpAndSettle();
      expect(tester.widget<Deck>(find.byType(Deck)).last, false);
      await tester.tap(find.byTooltip('Keep'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await real(tester);
      await tester.pumpAndSettle();
      expect(tester.widget<Deck>(find.byType(Deck)).last, true);
      final g = await tester.startGesture(tester.getCenter(find.byType(Deck)));
      await g.moveBy(const Offset(-30, 0));
      await g.moveBy(const Offset(-200, 0));
      await tester.pump();
      await capture(tester, 'last-$name-1');
      await g.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await real(tester);
      await tester.pump(const Duration(milliseconds: 90));
      // Both are on screen, and the card that left does not come back.
      expect(find.byType(Completion), findsOneWidget);
      expect(find.byType(Deck), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Deck),
          matching: find.byType(MediaTile),
        ),
        findsNothing,
      );
      double shown(Type page) => tester
          .widget<FadeTransition>(
            find
                .ancestor(
                  of: find.byType(page),
                  matching: find.byType(FadeTransition),
                )
                .first,
          )
          .opacity
          .value;
      expect((shown(Deck), shown(Completion)), (1, 0));
      expect(find.textContaining('Nov 27, 2025'), findsNothing);
      // Tapping again where Keep was reaches nothing on the summary.
      await tester.tapAt(const Offset(232, 780));
      await tester.pump();
      await capture(tester, 'last-$name-2');
      await tester.pumpAndSettle();
      expect(find.byType(Deck), findsNothing);
      expect(s.reviewed, 2);
      expect(find.byType(Completion), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await tester.tap(find.text('Undo'));
      await real(tester);
      await tester.pumpAndSettle();
      expect(find.byType(Completion), findsNothing);
      expect(find.byType(MediaTile), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('the activity line answers a tap and a drag ($name)', (
      tester,
    ) async {
      final now = DateTime.now();
      final month = '${now.year}-${now.month.toString().padLeft(2, '0')}';
      await open(
        tester,
        12,
        (_) => const StatsPage(),
        ink: ink,
        before: (s) async {
          await s.decide({for (final m in s.media.take(9)) m: Decision.keep});
          s.activity[dayKey(DateTime(now.year, now.month - 1, 3))] = 5;
          await s.db.insert('removals', {
            'media': 'x',
            'bytes': 34000000,
            'day': '$month-01',
          });
        },
      );
      await tester.pump(const Duration(milliseconds: 420));
      await real(tester);
      await tester.pumpAndSettle();
      // Nine of twelve, and the latest month to begin with.
      expect(find.text('75%'), findsOneWidget);
      expect(find.text('9 of 12 items'), findsOneWidget);
      expect(find.text('9 reviewed'), findsOneWidget);
      await tester.tap(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.label == '${_month(now)}, 9 items reviewed',
        ),
        // The line around it takes the tap.
        warnIfMissed: false,
      );
      await real(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('Active on 1 day'), findsOneWidget);
      expect(find.textContaining('1 file deleted, 34.0 MB'), findsOneWidget);
      final chart = tester.getRect(find.byType(MonthChart));
      final hand = await tester.startGesture(
        Offset(chart.right - 30, chart.top + 80),
      );
      await hand.moveBy(const Offset(-25, 0));
      await hand.moveBy(Offset(-(chart.width - 66) / 5 + 10, 0));
      await tester.pump();
      await hand.up();
      await tester.pumpAndSettle();
      expect(find.textContaining('5 reviewed'), findsOneWidget);
      expect(find.textContaining('Nothing deleted.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('savings count up when a scan reports, and only then', (
    tester,
  ) async {
    final s = await open(
      tester,
      8,
      (_) => const Scaffold(body: CleanPage()),
      before: (s) async =>
          s.discovery.groups[SmartMode.blur]!['x'] = [s.media.first],
    );
    await tester.pump();
    // Already known when the page opened, so it is simply there.
    expect(find.text('3.0 MB'), findsOneWidget);
    s.discovery.groups[SmartMode.duplicates]!['x'] = s.media.sublist(2, 6);
    s.discovery.notifyListeners();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(find.text('9.0 MB'), findsNothing);
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.text('9.0 MB'), findsOneWidget);
    expect(find.text('12.0 MB  reclaimable'), findsOneWidget);
    // The size pill stretches across, then takes one place.
    await tester.runAsync(() => s.set('limit', 25));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All'));
    await real(tester);
    await tester.pump(const Duration(milliseconds: 170));
    await capture(tester, 'stretch');
    await tester.pumpAndSettle();
    expect(s.limit, 0);
    await capture(tester, 'stretched');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('every icon draws inside its box', (tester) async {
    for (final glyph in Glyph.values) {
      final bounds = glyph.path.getBounds().inflate((glyph.stroke ?? 0) / 2);
      expect(bounds.left, greaterThanOrEqualTo(0), reason: glyph.name);
      expect(bounds.top, greaterThanOrEqualTo(0), reason: glyph.name);
      expect(bounds.right, lessThanOrEqualTo(24), reason: glyph.name);
      expect(bounds.bottom, lessThanOrEqualTo(24), reason: glyph.name);
    }
  });
}

String _month(DateTime d) =>
    '${const ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'][d.month - 1]} ${d.year}';
