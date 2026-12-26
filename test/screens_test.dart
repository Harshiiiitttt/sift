import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sift/browse.dart';
import 'package:sift/design.dart';
import 'package:sift/discovery.dart';
import 'package:sift/gallery.dart';
import 'package:sift/icons.dart';
import 'package:sift/library.dart';
import 'package:sift/media.dart';
import 'package:sift/navigation.dart';
import 'package:sift/session.dart';
import 'package:sift/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const names = ['coast', 'bridge', 'city'];
final photos = [
  for (final name in names) File('assets/$name.jpg').readAsBytesSync(),
];

class Item extends Media {
  Item(int i, {DateTime? date, int size = 1000000, bool video = false})
    : super(
        AssetEntity(
          id: '$i',
          typeInt: video ? 2 : 1,
          width: 900,
          height: 1100,
          duration: video ? 70 + i : 0,
          title: i == 5 ? 'Screenshot_5' : 'Item $i',
          createDateSecond:
              (date ?? DateTime(2025, 11, 28).subtract(Duration(days: i * 9)))
                  .millisecondsSinceEpoch ~/
              1000,
        ),
        size,
      );
  @override
  Future<Uint8List?> thumbnail(int side) async =>
      photos[int.parse(id) % photos.length];
  @override
  Future<File?> file({bool original = false}) async => null;
}

class Shelf extends Gallery {
  Shelf(this.items);
  final List<Media> items;
  final paths = [
    for (final name in ['Camera', 'Screenshots', 'Trips', 'Empty'])
      AssetPathEntity(id: name, name: name),
  ];
  @override
  Future<GalleryResult> load({
    bool ask = false,
    void Function(List<Media>)? firstPage,
  }) async => (
    permission: PermissionState.authorized,
    media: items,
    albums: <AssetPathEntity>[],
  );
  @override
  Future<List<AssetPathEntity>> folders() async => paths;
  @override
  Future<({AssetEntity? cover, int count})> face(AssetPathEntity path) async {
    final i = paths.indexOf(path);
    return i == 3
        ? (cover: null, count: 0)
        : (cover: items[i].asset, count: 4120 + i);
  }

  @override
  Future<Set<String>> album(AssetPathEntity path) async =>
      path.name == 'Trips' ? {items[2].key} : {items.first.key, items[1].key};
}

Finder labelled(String label) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.label == label,
);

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
  late GoRouter router;
  Future<Sift> open(
    WidgetTester tester,
    List<Media> items, [
    Size size = const Size(390, 844),
  ]) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = (await tester.runAsync(() async {
      final s = await Sift.open(
        factory: databaseFactoryFfi,
        gallery: Shelf(items),
      );
      await s.refresh();
      return s;
    }))!;
    // In-memory databases are shared, so a failed test must not leave one.
    addTearDown(s.db.close);
    return s;
  }

  // The tab shell as the app builds it, with stand-ins for pushed pages.
  Future<void> show(
    WidgetTester tester,
    Sift s,
    Widget home, {
    InkSet ink = InkSet.light,
    double text = 1,
    bool still = false,
    int tab = 0,
  }) async {
    GoRoute stub(String path) => GoRoute(
      path: path,
      builder: (_, state) => Scaffold(
        body: Text(
          '$path ${switch (state.extra) {
            final Round r => r.label,
            final Object e => e,
            null => '',
          }}',
        ),
      ),
    );
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            extendBody: true,
            body: home,
            bottomNavigationBar: home is Completion
                ? null
                : ValueListenableBuilder(
                    valueListenable: selecting,
                    builder: (_, hidden, child) => IgnorePointer(
                      ignoring: hidden,
                      child: Opacity(opacity: hidden ? 0 : 1, child: child),
                    ),
                    child: SiftNav(index: tab, select: (_) {}),
                  ),
          ),
        ),
        for (final path in [
          '/pending',
          '/session',
          '/smart',
          '/months',
          '/stats',
          '/clean',
          '/home',
        ])
          stub(path),
      ],
    );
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
  }

  Future<void> work(WidgetTester tester) async {
    for (int i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  // Goes to a pushed page's stand-in, checks it, and comes back.
  Future<void> leads(WidgetTester tester, Finder from, String to) async {
    // The top of a page is let go once it has scrolled well past.
    if (from.evaluate().isEmpty) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(from);
    await tester.pumpAndSettle();
    await tester.tap(from);
    await work(tester);
    expect(find.textContaining(to), findsOneWidget, reason: to);
    router.canPop() ? router.pop() : router.go('/');
    await tester.pumpAndSettle();
  }

  // Writes .tools/<name>.png when run with --dart-define=SIFT_PREVIEW=true.
  Future<void> capture(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('SIFT_PREVIEW')) return;
    // Pictures decode outside the test's clock.
    for (final e in find.byType(Image).evaluate()) {
      await tester.runAsync(
        () => precacheImage(
          (e.widget as Image).image,
          e,
        ).timeout(const Duration(seconds: 2), onTimeout: () {}),
      );
    }
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final box =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 1.5);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '.tools/screen-$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> close(WidgetTester tester, Sift s) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.runAsync(s.db.close);
  }

  // Photos and videos over several months, with some on today's date.
  List<Media> library({bool today = true}) {
    final now = DateTime.now();
    return [
      for (int i = 0; i < 90; i++)
        Item(
          i,
          size: i % 7 == 3 ? 80000000 + i * 1000000 : 3000000,
          video: i % 7 == 3,
        ),
      if (today)
        for (final y in [2, 4])
          Item(100 + y, date: DateTime(now.year - y, now.month, now.day, 12)),
    ];
  }

  test('storage shares follow real bytes', () async {
    final items = [
      Item(0, size: 600),
      Item(1, size: 300, video: true),
      Item(2, size: 100),
    ];
    final s = await Sift.open(
      factory: databaseFactoryFfi,
      gallery: Shelf(items),
    );
    expect(s.storage, (photos: 0.0, videos: 0.0, marked: 0.0));
    await s.refresh();
    expect(s.videoBytes, 300);
    expect(s.storage, (photos: .7, videos: .3, marked: 0.0));
    await s.decide({items[1]: Decision.trash, items[2]: Decision.trash});
    expect(s.storage, (photos: .6, videos: 0.0, marked: .4));
    await s.refresh();
    expect(s.videoBytes, 300);
    await s.db.close();
  });

  for (final (ink, name) in const [
    (InkSet.light, 'light'),
    (InkSet.dark, 'dark'),
  ]) {
    testWidgets('home shows storage, the next photos and months ($name)', (
      tester,
    ) async {
      final s = await open(tester, library());
      final r = (await tester.runAsync(() async {
        await s.decide({
          for (final m in s.media.skip(20).take(3)) m: Decision.trash,
        });
        s.discovery.groups[SmartMode.duplicates]!['x'] = s.media.sublist(
          40,
          42,
        );
        return s.start('Recent', s.media, 50);
      }))!;
      await tester.runAsync(
        () => s.decide({s.media.first: Decision.keep}, round: r),
      );
      await show(tester, s, const HomePage(), ink: ink);
      await work(tester);
      final bar = tester.widget<SplitBar>(find.byType(SplitBar));
      expect(bar.shares.$1, greaterThan(0));
      expect(bar.shares.$2, greaterThan(bar.shares.$1));
      // Lifted to stay visible, while the whole still adds up.
      expect(bar.shares.$3, closeTo(.06, .001));
      expect(bar.shares.$1 + bar.shares.$2 + bar.shares.$3, closeTo(1, .001));
      for (final gone in ['Quick clean', 'Screenshots', 'By month']) {
        expect(find.text(gone), findsNothing);
      }
      expect(find.text('1 of 50 reviewed · 49 left'), findsOneWidget);
      final hero = labelled('Resume session, Recent');
      // The other tabs' hands are kept ready, out of sight.
      final cards = find.descendant(
        of: find.descendant(
          of: hero,
          matching: find.byWidgetPredicate(
            (w) => '${w.key}'.startsWith("[<'now-"),
          ),
        ),
        matching: find.byType(MediaTile),
      );
      expect(cards, findsNWidgets(3));
      // The outer two show equally on both sides of the front one.
      Rect extent(int i) {
        final box = tester.renderObject<RenderBox>(cards.at(i));
        return MatrixUtils.transformRect(
          box.getTransformTo(null),
          Offset.zero & box.size,
        );
      }

      final front = extent(0);
      expect(front.center.dx, closeTo(195, .1));
      final (left, right) = (extent(1), extent(2));
      expect(left.left, lessThan(front.left - 25));
      expect(right.right, greaterThan(front.right + 25));
      expect(tester.takeException(), isNull);
      await capture(tester, 'home-$name');

      await leads(tester, find.byTooltip('Review marked items'), '/pending');
      await leads(tester, find.byTooltip('Statistics'), '/stats');
      await leads(tester, find.text('Resume session'), '/session Recent');
      await leads(tester, hero, '/session Recent');
      await leads(tester, find.byTooltip('Random shuffle'), '/session Random');
      await leads(tester, find.text('All months'), '/months');

      // Shuffle left the newest unfinished session. The other tabs are unmoved.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
      await tester.pumpAndSettle();
      await tester.tap(labelled('On this day'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await capture(tester, 'home-deal-$name');
      await tester.pumpAndSettle();
      final now = DateTime.now();
      String two(int n) => '${n % 100}'.padLeft(2, '0');
      expect(
        find.text('0 of 2 reviewed · ${now.year - 4}–${two(now.year - 2)}'),
        findsOneWidget,
      );
      await capture(tester, 'home-past-$name');
      await leads(
        tester,
        find.text('Sift 2 memories'),
        '/session On this day · ',
      );
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
      await tester.pumpAndSettle();
      await tester.tap(labelled('Latest'));
      await tester.pumpAndSettle();
      expect(find.text('November 2025'), findsOneWidget);
      expect(find.text('1 of 4 reviewed · 3 left'), findsOneWidget);
      expect(find.text('25'), findsOneWidget);
      await leads(tester, find.text('Sift November'), '/session November 2025');
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('clean shows flat tiles and hairline rows ($name)', (
      tester,
    ) async {
      final s = await open(tester, library());
      await tester.runAsync(() async {
        await s.set('limit', 50);
        await s.decide({s.media[20]: Decision.trash});
        // The same photo in two modes counts once in the total.
        s.discovery.groups[SmartMode.duplicates]!['x'] = [
          s.media[40],
          s.media[41],
        ];
        s.discovery.groups[SmartMode.blur]!['x'] = [s.media[41]];
      });
      await show(tester, s, const CleanPage(), ink: ink, tab: 1);
      await work(tester);
      expect(find.byType(Pill), findsNothing);
      expect(find.byType(GroupCard), findsNothing);
      expect(find.byType(Panel), findsNothing);
      expect(find.text('3.0 MB  reclaimable'), findsOneWidget);
      expect(
        tester
            .widget<SiftIcon>(
              find.descendant(
                of: find.byType(QueueButton),
                matching: find.byType(SiftIcon),
              ),
            )
            .size,
        22,
      );
      // One row holds the label and the control.
      expect(
        tester.getCenter(find.text('Session size')).dy,
        closeTo(tester.getCenter(find.text('100')).dy, 1),
      );
      InkWell well(String label) => tester.widget<InkWell>(
        find.ancestor(of: find.text(label), matching: find.byType(InkWell)),
      );
      expect(well('100').splashFactory, NoSplash.splashFactory);
      expect(well('100').highlightColor, Colors.transparent);
      // The photo pair shares a row and a size.
      final (videos, memories) = (
        find
            .ancestor(
              of: find.text('Large videos'),
              matching: find.byType(ClipRRect),
            )
            .first,
        find
            .ancestor(
              of: find.text('Forgotten\nmemories'),
              matching: find.byType(ClipRRect),
            )
            .first,
      );
      expect(tester.getSize(videos), tester.getSize(memories));
      expect(tester.getSize(videos).height, 158);
      expect(tester.getTopLeft(videos).dy, tester.getTopLeft(memories).dy);
      expect(find.textContaining('13 videos'), findsOneWidget);
      // The ledger: four rows, one under the other, sizes on one edge.
      final rows = [
        for (final mode in ['Duplicates', 'Similar', 'Screenshots', 'Blurry'])
          tester.getRect(
            find.ancestor(of: find.text(mode), matching: find.byType(InkWell)),
          ),
      ];
      for (int i = 1; i < 4; i++) {
        expect(rows[i].top, greaterThanOrEqualTo(rows[i - 1].bottom));
        expect(rows[i].size, rows[0].size);
      }
      final sizes = find.text('3.0 MB');
      expect(sizes, findsNWidgets(2));
      expect(
        tester.getTopRight(sizes.at(0)).dx,
        tester.getTopRight(sizes.at(1)).dx,
      );
      await capture(tester, 'clean-$name');
      await tester.tap(find.text('100'));
      await work(tester);
      expect(s.limit, 100);
      await leads(tester, videos, '/session Large videos');
      await leads(tester, memories, '/session Forgotten memories');
      await leads(tester, find.text('Similar'), 'SmartMode.similar');
      expect(find.text('In progress'), findsOneWidget);
      for (final (tile, to) in const [
        ('Monthly', '/months false'),
        ('Yearly', '/months true'),
      ]) {
        final target = find.text(tile);
        await tester.scrollUntilVisible(target, 120);
        await leads(tester, target, to);
        expect(
          tester
              .getSize(find.ancestor(of: target, matching: find.byType(Well)))
              .height,
          greaterThanOrEqualTo(44),
        );
      }
      expect(tester.takeException(), isNull);
      await capture(tester, 'clean-end-$name');
      await close(tester, s);
    });

    testWidgets('completion shows the real split on one screen ($name)', (
      tester,
    ) async {
      final s = await open(tester, library());
      final r = (await tester.runAsync(() async {
        final r = (await s.start('Recent', s.media, 0))!;
        for (int i = 0; i < 9; i++) {
          await s.decide({
            s.media[i]: i < 2 ? Decision.keep : Decision.trash,
          }, round: r);
        }
        return r;
      }))!;
      await show(tester, s, Completion(r, 166), ink: ink);
      await work(tester);
      for (final text in [
        'Recent · 2:46',
        'All sifted',
        'Estimated savings · 6 photos and 1 video pending',
        '2 kept (22%)',
        '7 marked (78%)',
        'Review 7 deletions',
        'New session',
      ]) {
        expect(find.text(text).hitTestable(), findsOneWidget, reason: text);
      }
      expect(tester.widget<SplitBar>(find.byType(SplitBar)).shares, (2, 7, 0));
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .maxScrollExtent,
        0,
      );
      await capture(tester, 'completion-$name');
      await leads(tester, find.text('Review 7 deletions'), '/pending');
      await tester.runAsync(() async {
        await tester.tap(find.text('Undo'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      expect(r.count, 8);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('library picks, filters and shows albums ($name)', (
      tester,
    ) async {
      final s = await open(tester, library());
      await tester.runAsync(() async {
        await s.favourite([s.media[1]], true);
        await s.set('libraryLayout', 'square');
      });
      await show(tester, s, const LibraryPage(), ink: ink, tab: 2);
      await work(tester);
      expect(find.text('92'), findsOneWidget);
      await capture(tester, 'library-$name');
      final grid = find.byType(GridView);
      final before = tester.getTopLeft(grid).dy;

      // Photos stay put under the finger until it lifts.
      final g = await tester.startGesture(
        tester.getCenter(find.byType(MediaTile).first),
      );
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      expect(tester.getTopLeft(grid).dy, before);
      await g.moveBy(const Offset(130, 0));
      await tester.pump();
      expect(find.text('2 selected'), findsOneWidget);
      await g.up();
      await work(tester);
      expect(tester.getTopLeft(grid).dy, lessThan(before - 30));
      expect(selecting.value, true);
      expect(find.text('Clean').hitTestable(), findsNothing);
      for (final action in ['Keep', 'Favourite', 'Mark for deletion']) {
        final size = tester.getSize(
          find.descendant(
            of: find.byTooltip(action),
            matching: find.byType(InkWell),
          ),
        );
        expect(size.shortestSide, greaterThanOrEqualTo(44));
      }
      final marks = tester.widgetList<PickMark>(find.byType(PickMark));
      expect(marks.where((m) => m.active).length, 2);
      await capture(tester, 'library-picking-$name');

      await tester.tap(find.byTooltip('Cancel'));
      await tester.pumpAndSettle();
      expect(selecting.value, false);
      expect(find.byTooltip('Search'), findsOneWidget);
      await tester.longPress(find.byType(MediaTile).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark'));
      await work(tester);
      expect(s.pending.single, s.media.first);
      expect(selecting.value, false);

      await tester.tap(find.text('Photos'));
      await tester.pumpAndSettle();
      expect(find.text('79'), findsOneWidget);
      // Kinds add up, so the first is let go to see the next alone.
      await tester.tap(find.text('Photos'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Screenshots'));
      await tester.pumpAndSettle();
      expect(find.text('1'), findsOneWidget);
      expect(find.byType(MediaTile), findsOneWidget);
      await tester.tap(find.text('Screenshots'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Videos'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<MediaTile>(find.byType(MediaTile))
            .every((t) => t.item.video),
        true,
      );
      expect(find.text('13'), findsOneWidget);
      await tester.runAsync(() => s.set('grid', 2));
      await work(tester);
      final tile = tester.getSize(find.byType(MediaTile).first);
      expect(tile.width / tile.height, closeTo(.8, .01));
      // Picking still lands on the photo under the finger in taller cells.
      await tester.longPressAt(tester.getCenter(find.byType(MediaTile).at(2)));
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<PickMark>(find.byType(PickMark))
            .map((m) => m.active)
            .toList()
            .indexOf(true),
        2,
      );
      await tester.tap(find.byTooltip('Cancel'));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await capture(tester, 'library-videos-$name');
      await tester.ensureVisible(find.text('All'));
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(find.text('92'), findsOneWidget);

      await tester.ensureVisible(find.text('Albums'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(find.text('Albums')));
      await work(tester);
      expect(find.text('4 albums'), findsOneWidget);
      expect(find.text('4,120 items'), findsOneWidget);
      expect(find.text('0 items'), findsOneWidget);
      await tester.longPress(find.text('Trips'));
      await work(tester);
      expect(find.text('Locked'), findsOneWidget);
      expect(find.text('4 albums · 1 protected'), findsOneWidget);
      expect(s.isProtected(s.media[2]), true);
      await tester.pumpAndSettle(const Duration(seconds: 5));
      await capture(tester, 'library-albums-$name');
      await tester.tap(find.byTooltip('Protected albums'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Stop protecting album'));
      await work(tester);
      expect(s.protectedAlbums, isEmpty);
      await tester.tapAt(const Offset(20, 40));
      await tester.pumpAndSettle();
      expect(find.text('Locked'), findsNothing);
      await tester.tap(find.text('Camera'));
      await work(tester);
      expect(find.text('2'), findsOneWidget);
      // Filters look through the open album alone.
      await tester.tap(find.text('Videos'));
      await tester.pumpAndSettle();
      expect(find.byType(MediaTile).evaluate().length, lessThan(3));
      expect(find.byTooltip('Albums'), findsOneWidget);
      await tester.tap(find.text('Videos'));
      await tester.pumpAndSettle();
      expect(find.text('2'), findsOneWidget);
      expect(find.byTooltip('Albums'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });
  }

  testWidgets('home always has somewhere to go', (tester) async {
    DateTime ago(int days) => DateTime.now().subtract(Duration(days: days));
    // Nothing from this day, so older photos take its place.
    var s = await open(tester, [
      Item(0, date: ago(40)),
      Item(1, date: ago(900)),
    ]);
    await show(tester, s, const HomePage());
    await work(tester);
    expect(find.text('On this day'), findsNothing);
    expect(find.text('Start sifting'), findsOneWidget);
    expect(find.text('0 of 2 reviewed'), findsOneWidget);
    expect(find.byType(QueueButton), findsNothing);
    await tester.tap(labelled('Memories'));
    await tester.pumpAndSettle();
    await leads(tester, find.text('Sift memories'), 'Forgotten memories');

    // Once those are done, the tab says so and leads to what is marked.
    await tester.runAsync(() => s.decide({s.media[1]: Decision.trash}));
    await work(tester);
    expect(find.text('Done · 1 reviewed'), findsOneWidget);
    expect(find.text('100'), findsOneWidget);
    await leads(tester, find.text('Review 1 marked'), '/pending');

    // With everything done there is one stage and no tabs.
    await tester.runAsync(() => s.decide({s.media[0]: Decision.keep}));
    await work(tester);
    expect(find.text('All caught up'), findsOneWidget);
    expect(find.text('2 items sorted'), findsOneWidget);
    expect(labelled('Memories'), findsNothing);
    expect(find.text('Review 1 marked'), findsOneWidget);
    await tester.runAsync(() => s.decide({s.media[1]: Decision.keep}));
    await work(tester);
    await capture(tester, 'home-done');
    await leads(tester, find.text('Open Clean'), '/clean');
    await close(tester, s);

    // Large files stand in when nothing is old.
    s = await open(tester, [
      Item(0, date: ago(3), size: 90000000, video: true),
      Item(1, date: ago(4)),
    ]);
    await show(tester, s, const HomePage());
    await work(tester);
    await tester.tap(labelled('Large files'));
    await tester.pumpAndSettle();
    await leads(tester, find.text('Sift large files'), largeFeed);
    await close(tester, s);
  });

  testWidgets('completion without marks offers a new session once', (
    tester,
  ) async {
    final s = await open(tester, [Item(0), Item(1)]);
    final r = (await tester.runAsync(() async {
      final r = (await s.start('Recent', s.media, 0))!;
      await s.decide({s.media[0]: Decision.keep}, round: r);
      return r;
    }))!;
    await show(tester, s, Completion(r, 5));
    await work(tester);
    expect(find.text('Nothing marked in this session'), findsOneWidget);
    expect(find.text('New session'), findsOneWidget);
    expect(find.textContaining('Review '), findsNothing);
    await tester.tap(find.text('New session'));
    await tester.pumpAndSettle();
    expect(find.textContaining('/clean'), findsOneWidget);
    await close(tester, s);
  });

  for (final (width, text) in const [
    (320.0, 1.0),
    (320.0, 1.15),
    (390.0, 1.15),
    (320.0, 2.0),
  ]) {
    testWidgets('nothing overflows at $width wide, text x$text', (
      tester,
    ) async {
      final s = await open(tester, library(), Size(width, 640));
      final r = (await tester.runAsync(() async {
        await s.set('limit', 10);
        await s.decide({
          for (final m in s.media.skip(20).take(30)) m: Decision.trash,
        });
        final r = (await s.start('Forgotten memories', s.media, 0))!;
        await s.decide({s.media[0]: Decision.trash}, round: r);
        await s.loadAlbums();
        return r;
      }))!;
      for (final (page, name) in [
        (const HomePage(), 'home'),
        (const CleanPage(), 'clean'),
        (const LibraryPage(), 'library'),
        (Completion(r, 75), 'completion'),
      ]) {
        await show(tester, s, page, text: text, still: true);
        await work(tester);
        expect(tester.takeException(), isNull, reason: name);
        if (name == 'home' && text < 2) {
          expect(
            tester.getBottomLeft(find.byType(FilledButton)).dy,
            lessThanOrEqualTo(tester.getTopLeft(find.byType(NavCapsule)).dy),
          );
        }
        if (width == 320 && text != 1.15) {
          await capture(tester, 'narrow-$name-$text');
        }
        if (name == 'library') {
          await tester.longPress(find.byType(MediaTile).first);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'picking');
          await tester.tap(find.byTooltip('Cancel'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Albums'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Albums'));
          await work(tester);
        } else {
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -900),
          );
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull, reason: '$name, scrolled');
      }
      await close(tester, s);
    });
  }
}
