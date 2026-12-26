import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_view/photo_view.dart';
import 'package:sift/browse.dart';
import 'package:sift/deck.dart';
import 'package:sift/design.dart';
import 'package:sift/filters.dart';
import 'package:sift/discovery.dart';
import 'package:sift/effects.dart';
import 'package:sift/gallery.dart';
import 'package:sift/library.dart';
import 'package:sift/main.dart';
import 'package:sift/media.dart';
import 'package:sift/review.dart';
import 'package:sift/smart.dart' show SmartPage;
import 'package:sift/store.dart';
import 'package:sift/totals.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const names = ['coast', 'bridge', 'city'];
final photos = [
  for (final name in names) File('assets/$name.jpg').readAsBytesSync(),
];

// Counts how often its kind is read, which every pass over the gallery does.
int reads = 0;

class Item extends Media {
  Item(int i, {DateTime? date, int size = 7100000, bool video = false})
    : super(
        AssetEntity(
          id: '$i',
          typeInt: video ? 2 : 1,
          width: 900,
          height: 1100,
          duration: video ? 14 : 0,
          title: 'Item $i',
          createDateSecond:
              (date ?? DateTime(2026, 12, 20).subtract(Duration(hours: i)))
                  .millisecondsSinceEpoch ~/
              1000,
        ),
        size,
      );
  @override
  bool get video {
    reads++;
    return super.video;
  }

  @override
  Future<Uint8List?> thumbnail(int side) async => photos[int.parse(id) % 3];
  @override
  Future<File?> file({bool original = false}) async => File('assets/coast.jpg');
}

class Shelf extends Gallery {
  Shelf(this.items);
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
  Future<Sift> open(
    WidgetTester tester,
    List<Media> items, [
    Size size = const Size(390, 844),
  ]) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // A picture still loading when a test ends would never finish in the next.
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    final s = (await tester.runAsync(() async {
      final s = await Sift.open(
        factory: databaseFactoryFfi,
        gallery: Shelf(items),
      );
      await s.refresh();
      return s;
    }))!;
    addTearDown(s.db.close);
    return s;
  }

  Future<void> show(
    WidgetTester tester,
    Sift s,
    Widget home, {
    InkSet ink = InkSet.dark,
    double text = 1,
    bool still = false,
  }) => tester.pumpWidget(
    RepaintBoundary(
      key: boundary,
      child: ProviderScope(
        overrides: [siftProvider.overrideWith((ref) => s)],
        child: MaterialApp(
          key: UniqueKey(),
          debugShowCheckedModeBanner: false,
          theme: ink.theme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(text),
              disableAnimations: still,
            ),
            child: child!,
          ),
          home: home,
        ),
      ),
    ),
  );
  // Never settles, because a running scan keeps its progress bar moving.
  Future<void> work(WidgetTester tester) async {
    for (int i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  }

  // Writes .tools/<name>.png when run with --dart-define=SIFT_PREVIEW=true.
  Future<void> capture(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('SIFT_PREVIEW')) return;
    for (final e in find.byType(Image).evaluate().toList()) {
      await tester.runAsync(
        () => precacheImage(
          (e.widget as Image).image,
          e,
        ).timeout(const Duration(seconds: 2), onTimeout: () {}),
      );
    }
    await tester.pump();
    await tester.runAsync(() async {
      final box =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 1.5);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '.tools/suite-$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  bool marked(WidgetTester tester, Media m) => tester
      .widget<PickMark>(
        find.descendant(
          of: find.byKey(ValueKey('shot-${m.key}')),
          matching: find.byType(PickMark),
        ),
      )
      .active;
  Finder shot(Media m) => find.byKey(ValueKey('shot-${m.key}'));
  Finder all(String id) => find.byKey(ValueKey('all-$id'));

  // One line under the figure, and sizes beside their set rather than below.
  void uncluttered(WidgetTester tester) {
    expect(find.textContaining('Tap to mark'), findsNothing);
    expect(find.textContaining('unavailable'), findsNothing);
    expect(find.textContaining('Scanning'), findsNothing);
    for (final e in find.textContaining(RegExp(r'^Set \d')).evaluate()) {
      final title = tester.getRect(find.byWidget(e.widget));
      final row = find
          .ancestor(of: find.byWidget(e.widget), matching: find.byType(Row))
          .first;
      final size = tester.getRect(
        find.descendant(of: row, matching: find.textContaining('B')).first,
      );
      expect(size.left, greaterThanOrEqualTo(title.right));
      expect(size.height, lessThan(30));
      expect((size.center.dy - title.center.dy).abs(), lessThan(4));
    }
  }

  List<Media> gallery() => [
    for (int i = 0; i < 12; i++) Item(i, video: i >= 2 && i < 5),
    for (int i = 12; i < 40; i++)
      Item(i, date: DateTime(2026, 11, 26).subtract(Duration(hours: i))),
  ];
  void fill(Sift s) {
    final m = s.media;
    s.discovery.groups[SmartMode.duplicates]!.addAll({
      'a': [m[0], m[1]],
      'b': m.sublist(2, 5),
      'c': [m[5], m[6]],
    });
    s.discovery.groups[SmartMode.similar]!.addAll({
      'a': [m[0], m[1]],
      'b': m.sublist(5, 10),
    });
    s.discovery.groups[SmartMode.blur]![blurFeed] = m.sublist(5, 24);
    s.discovery.groups[SmartMode.screenshots]!.addAll({
      'Receipts': m.sublist(0, 2),
      'Conversations': m.sublist(5, 12),
      'Memes': m.sublist(12, 14),
      'Notes': m.sublist(14, 20),
    });
    s.discovery.screens = [
      for (final group in s.discovery.groups[SmartMode.screenshots]!.values)
        ...group,
    ];
  }

  for (final (ink, theme) in const [
    (InkSet.light, 'light'),
    (InkSet.dark, 'dark'),
  ]) {
    testWidgets('duplicates can lose their extras or every copy ($theme)', (
      tester,
    ) async {
      final s = await open(tester, gallery());
      fill(s);
      await show(tester, s, const SmartPage(SmartMode.duplicates), ink: ink);
      await work(tester);
      final m = s.media;
      expect(find.byType(Panel), findsNothing);
      expect(find.text('Set 1 · 2'), findsOneWidget);
      expect(find.text('3 sets · 4 extras'), findsOneWidget);
      uncluttered(tester);
      // The oldest copy leads as the original.
      expect(
        find.descendant(of: shot(m[1]), matching: find.text('Original')),
        findsOneWidget,
      );
      // Tapping any photo marks it, and draws it in by five percent.
      final full = tester.getRect(
        find.descendant(of: shot(m[1]), matching: find.byType(MediaTile)),
      );
      await tester.tap(shot(m[1]));
      await work(tester);
      expect(marked(tester, m[1]), true);
      expect(
        tester
            .getRect(
              find.descendant(of: shot(m[1]), matching: find.byType(MediaTile)),
            )
            .width,
        closeTo(full.width * .95, .1),
      );
      expect(find.byType(Viewer), findsNothing);
      // Keep 1 puts the original back and marks the rest.
      await tester.tap(find.text('Keep 1').first);
      await work(tester);
      expect((marked(tester, m[1]), marked(tester, m[0])), (false, true));
      expect(find.text('Delete 1 · 7.1 MB'), findsOneWidget);
      // All takes the original as well, and gives it back.
      await tester.tap(all('b'));
      await work(tester);
      expect(m.sublist(2, 5).every((e) => marked(tester, e)), true);
      expect(find.text('Delete 4 · 28.4 MB'), findsOneWidget);
      await capture(tester, 'duplicates-$theme');
      await tester.tap(all('b'));
      await work(tester);
      expect(m.sublist(2, 5).any((e) => marked(tester, e)), false);
      await tester.tap(find.text('Keep 1 each'));
      await work(tester);
      expect(find.text('Delete 4 · 28.4 MB'), findsOneWidget);
      await tester.tap(all('a'));
      await work(tester);
      expect(find.text('Delete 5 · 35.5 MB'), findsOneWidget);
      expect(s.pending, isEmpty);

      // Delete only queues them. The gallery is untouched until confirmed.
      await tester.tap(find.text('Delete 5 · 35.5 MB'));
      await work(tester);
      await work(tester);
      expect(find.byType(PendingPage), findsOneWidget);
      expect(find.textContaining('Slide to delete 5'), findsOneWidget);
      expect(s.pending.length, 5);
      expect(s.deleted, 0);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('similar sets open out, compare and clear ($theme)', (
      tester,
    ) async {
      final s = await open(tester, gallery());
      fill(s);
      await show(tester, s, const SmartPage(SmartMode.similar), ink: ink);
      await work(tester);
      final m = s.media;
      expect(find.text('Best'), findsNWidgets(2));
      expect(find.text('2 sets'), findsOneWidget);
      uncluttered(tester);
      // Each tag stands on a dark pill of its own.
      final pill =
          tester
                  .widget<DecoratedBox>(
                    find
                        .ancestor(
                          of: find.text('Best').first,
                          matching: find.byType(DecoratedBox),
                        )
                        .first,
                  )
                  .decoration
              as ShapeDecoration;
      expect(pill.color, Colors.black.withValues(alpha: .72));
      expect(pill.shape, isA<StadiumBorder>());
      await tester.tap(all('a'));
      await work(tester);
      expect((marked(tester, m[0]), marked(tester, m[1])), (true, true));
      expect(find.text('Delete 2 · 14.2 MB'), findsOneWidget);
      await capture(tester, 'similar-$theme');
      // The hidden two are marked with the rest, then shown.
      expect(find.text('+2'), findsOneWidget);
      await tester.tap(all('b'));
      await work(tester);
      expect(find.text('Delete 7 · 49.7 MB'), findsOneWidget);
      await tester.tap(find.text('+2'), warnIfMissed: false);
      await work(tester);
      expect(m.sublist(5, 10).every((e) => marked(tester, e)), true);
      await tester.tap(find.text('Clear'));
      await work(tester);
      expect(find.textContaining('Delete'), findsNothing);

      await tester.tap(find.text('Pairs  1'));
      await work(tester);
      expect(all('b'), findsNothing);
      await tester.tap(
        find.descendant(
          of: find.byType(DockPill),
          matching: find.text('Compare'),
        ),
      );
      await work(tester);
      expect(find.text('Which one stays?'), findsOneWidget);
      await tester.ensureVisible(find.text('Keep this').first);
      await tester.pump();
      await tester.tap(find.text('Keep this').first);
      await work(tester);
      expect(find.text('Delete 1 · 7.1 MB'), findsOneWidget);
      expect(s.pending, isEmpty);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('blurry marks by tap and by month ($theme)', (tester) async {
      final s = await open(tester, gallery());
      fill(s);
      await show(tester, s, const SmartPage(SmartMode.blur), ink: ink);
      await work(tester);
      final m = s.media;
      expect(find.textContaining('December 2026'), findsOneWidget);
      expect(find.text('Sift 19 photos'), findsOneWidget);
      expect(find.text('19 blurry shots'), findsOneWidget);
      uncluttered(tester);
      await tester.tap(shot(m[5]));
      await work(tester);
      expect(marked(tester, m[5]), true);
      expect(find.text('Sift'), findsOneWidget);
      await capture(tester, 'blurry-$theme');
      await tester.tap(find.text('Select month').first);
      await work(tester);
      expect(find.text('Delete 7 · 49.7 MB'), findsOneWidget);
      await tester.tap(find.text('Select all'));
      await work(tester);
      expect(find.text('Delete 19 · 135 MB'), findsOneWidget);
      await tester.tap(find.text('Clear'));
      await work(tester);
      // The corner opens the photo and leaves its mark alone.
      await tester.tap(find.byKey(ValueKey('zoom-${m[5].key}')));
      await work(tester);
      expect(find.byType(Viewer), findsOneWidget);
      await tester.pageBack();
      await work(tester);
      expect(marked(tester, m[5]), false);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('screenshots sort into a monthly contact sheet ($theme)', (
      tester,
    ) async {
      final s = await open(tester, gallery());
      fill(s);
      await tester.runAsync(() => s.decide({s.media[6]: Decision.keep}));
      await show(tester, s, const SmartPage(SmartMode.screenshots), ink: ink);
      await work(tester);
      expect(find.text('17 items · 1 reviewed'), findsOneWidget);
      expect(find.text('Sift 16 screenshots'), findsOneWidget);
      for (final pill in [
        'All  16',
        'Conversations  6',
        'Notes  6',
        'Receipts  2',
        'Documents  0',
        // Categories without a pill of their own.
        'Other  2',
      ]) {
        expect(find.text(pill), findsOneWidget, reason: pill);
      }
      expect(find.byType(PickMark), findsNothing);
      final size = tester.getSize(shot(s.media[0]));
      expect(size.width / size.height, closeTo(.62, .01));
      expect(tester.getTopLeft(find.text('Screenshots')).dx, lessThan(60));
      await capture(tester, 'screenshots-$theme');
      await tester.tap(labelled('All').first);
      await work(tester);
      expect(find.text('All  17'), findsOneWidget);
      await tester.tap(find.text('Receipts  2'));
      await work(tester);
      expect(find.byType(MediaTile), findsNWidgets(2));
      expect(find.text('Sift 2 screenshots'), findsOneWidget);
      await tester.tap(find.text('Select month'));
      await work(tester);
      expect(find.text('Delete 2 · 14.2 MB'), findsOneWidget);
      await capture(tester, 'screenshots-marked-$theme');
      await tester.tap(find.text('Cancel'));
      await work(tester);
      expect(find.byType(PickMark), findsNothing);
      await tester.tap(find.text('Select'));
      await work(tester);
      await tester.tap(shot(s.media[0]));
      await work(tester);
      expect(find.text('Delete 1 · 7.1 MB'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('months are square photos with a reviewed ring ($theme)', (
      tester,
    ) async {
      final s = await open(tester, [
        for (int i = 0; i < 60; i++)
          Item(i, date: DateTime(2026, 12 - i % 10, 12)),
      ]);
      await tester.runAsync(
        () => s.decide({
          for (final m in s.media)
            if (m.date.month == 12) m: Decision.keep,
          s.media[1]: Decision.keep,
        }),
      );
      await show(tester, s, const MonthsPage(yearly: false), ink: ink);
      await work(tester);
      final tiles = find.byType(GroupTile);
      // Six whole months without scrolling.
      expect(
        tiles
            .evaluate()
            .where(
              (e) =>
                  tester.getRect(find.byWidget(e.widget)).bottom <= 844 + .01,
            )
            .length,
        greaterThanOrEqualTo(6),
      );
      for (int i = 0; i < 6; i++) {
        final photo = tester.getSize(
          find.descendant(of: tiles.at(i), matching: find.byType(MediaTile)),
        );
        expect(photo.width, photo.height);
        final ring = find.descendant(
          of: tiles.at(i),
          matching: find.byType(ReviewedRing),
        );
        expect(ring, findsOneWidget);
      }
      expect(
        tester.widget<ReviewedRing>(find.byType(ReviewedRing).first),
        (isA<ReviewedRing>()
            .having((r) => r.reviewed, 'reviewed', 6)
            .having((r) => r.total, 'total', 6)),
      );
      expect(find.text('December'), findsOneWidget);
      expect(find.text('1 of 6'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await capture(tester, 'months-$theme');
      await close(tester);
    });

    testWidgets('review, confirm and freed renders ($theme)', (tester) async {
      final s = await open(tester, gallery());
      await tester.runAsync(
        () => s.decide({for (final m in s.media.take(6)) m: Decision.trash}),
      );
      await show(tester, s, const PendingPage(), ink: ink);
      await work(tester);
      await capture(tester, 'review-$theme');
      // The accessible way in asks before it deletes.
      tester.widget<DeleteSlider>(find.byType(DeleteSlider)).onAsk();
      await work(tester);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(MediaTile),
        ),
        findsNWidgets(3),
      );
      await capture(tester, 'confirm-$theme');
      await tester.tap(find.text('Cancel'));
      await work(tester);
      expect(s.pending.length, 6);
      expect(s.deleted, 0);
      final gone = s.pending;
      await show(
        tester,
        s,
        DeletionStatus(
          gone,
          MediaTotals(gone),
          null,
          () {},
          before: s.totalBytes,
          total: 142600000,
        ),
        ink: ink,
      );
      await tester.pump(const Duration(milliseconds: 1));
      for (final ms in [340, 280, 260, 220]) {
        await tester.pump(Duration(milliseconds: ms));
        await capture(tester, 'freed-$theme-$ms');
        expect(find.text('42.6 MB'), findsNothing);
      }
      await tester.pumpAndSettle();
      expect(find.text('42.6 MB'), findsOneWidget);
      expect(find.text('Next: Space Maker at 500 MB'), findsOneWidget);
      await capture(tester, 'freed-$theme-done');
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('the tutorial shows what each swipe does ($theme)', (
      tester,
    ) async {
      for (final (size, text) in const [
        (Size(390, 844), 1.0),
        (Size(320, 568), 1.0),
        (Size(320, 568), 2.0),
      ]) {
        final s = await open(tester, [], size);
        await show(tester, s, const Welcome(), ink: ink, text: text);
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Swipe right'), findsNothing);
        await tester.pump(const Duration(milliseconds: 1300));
        await tester.pumpAndSettle();
        final screen = Offset.zero & size;
        for (final (i, (swipe, result, tip, drag)) in const [
          ('Swipe right', 'to keep', 'Keep', Offset(1, 0)),
          (
            'Swipe left',
            'to mark for deletion',
            'Mark for deletion',
            Offset(-1, 0),
          ),
          ('Swipe up', 'to favourite', 'Favourite', Offset(0, -1)),
        ].indexed) {
          for (final cue in [swipe, result, 'Skip', 'Continue']) {
            expect(find.text(cue), findsOneWidget, reason: cue);
            final box = tester.getRect(find.text(cue));
            expect(screen.contains(box.topLeft), isTrue, reason: cue);
            expect(screen.contains(box.bottomRight), isTrue, reason: cue);
          }
          expect(
            find.bySemanticsLabel('Tutorial step ${i + 1} of 3'),
            findsOneWidget,
          );
          // The buttons are the session's own, all within reach.
          for (final name in const [
            'Undo',
            'Mark for deletion',
            'Keep',
            'Favourite',
          ]) {
            expect(find.byTooltip(name).hitTestable(), findsOneWidget);
          }
          expect(
            tester.widget<Deck>(find.byType(Deck)).suggested,
            switch (tip) {
              'Keep' => Decision.keep,
              'Favourite' => Decision.star,
              _ => Decision.trash,
            },
          );
          expect(tester.takeException(), isNull);
          await capture(
            tester,
            'tutorial-$theme-${size.width.round()}-$text-${i + 1}',
          );
          if (i == 2) break;
          await tester.drag(
            find.byType(Deck),
            drag * (size.width * .5),
            warnIfMissed: false,
          );
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Skip'));
        await tester.pumpAndSettle();
        expect(find.byType(Deck), findsNothing);
        await close(tester);
      }
    });
  }

  for (final (ink, theme) in const [
    (InkSet.light, 'light'),
    (InkSet.dark, 'dark'),
  ]) {
    testWidgets('a finished category cheers and leads on ($theme)', (
      tester,
    ) async {
      for (final (size, text) in const [
        (Size(390, 844), 1.0),
        (Size(320, 568), 2.0),
      ]) {
        // Few, and of different sizes, so the scan is short and finds no copies.
        final s = await open(tester, [
          for (int i = 0; i < 6; i++) Item(i, size: 1000000 + i),
        ], size);
        for (final (mode, title) in const [
          (SmartMode.blur, 'Blurry shots cleared'),
          (SmartMode.similar, 'All lookalikes sorted'),
          (SmartMode.duplicates, 'Zero duplicates left'),
        ]) {
          if (mode == SmartMode.blur) {
            // Until the scan is over, nothing claims to be finished.
            await show(tester, s, SmartPage(mode), ink: ink, text: text);
            await work(tester);
            expect(find.text(title), findsNothing);
          }
          final app = GoRouter(
            initialLocation: '/clean',
            routes: [
              GoRoute(
                path: '/clean',
                builder: (context, _) => TextButton(
                  onPressed: () => context.push('/smart'),
                  child: const Text('Open'),
                ),
                routes: const [],
              ),
              GoRoute(path: '/smart', builder: (_, _) => SmartPage(mode)),
              GoRoute(
                path: '/session',
                builder: (_, state) =>
                    Text('Session ${(state.extra! as Round).label}'),
              ),
            ],
          );
          await tester.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: ProviderScope(
                overrides: [siftProvider.overrideWith((ref) => s)],
                child: MaterialApp.router(
                  key: UniqueKey(),
                  debugShowCheckedModeBanner: false,
                  theme: ink.theme(),
                  routerConfig: app,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: TextScaler.linear(text)),
                    child: child!,
                  ),
                ),
              ),
            ),
          );
          await tester.runAsync(() async {
            s.discovery
              ..start()
              ..watch(boundary, mode);
            for (int i = 0; i < 200 && s.discovery.busy(mode); i++) {
              await Future<void>.delayed(const Duration(milliseconds: 20));
            }
            s.discovery.leave(boundary);
          });
          for (final found in s.discovery.groups.values) {
            found.clear();
          }
          s.discovery.notifyListeners();
          expect(s.discovery.busy(mode), false, reason: mode.name);
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          expect(find.text(title), findsOneWidget);
          expect(find.text('No matches'), findsNothing);
          expect(tester.takeException(), isNull, reason: '$title x$text');
          await capture(tester, 'done-${mode.name}-$theme-$text');
          await tester.ensureVisible(find.text('Back to Clean'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Back to Clean'));
          await tester.pumpAndSettle();
          expect(find.text('Open'), findsOneWidget);
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Sift recent photos'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Sift recent photos'));
          await work(tester);
          expect(find.text('Session Recent'), findsOneWidget);
        }
        await close(tester);
      }
    });

    testWidgets('home ends with six square months ($theme)', (tester) async {
      final s = await open(tester, [
        for (int i = 0; i < 60; i++)
          Item(i, date: DateTime(2026, 12 - i % 10, 12)),
      ], const Size(390, 1100));
      await tester.runAsync(
        () => s.decide({
          for (final m in s.media)
            if (m.date.month == 12) m: Decision.keep,
          s.media[1]: Decision.keep,
        }),
      );
      await show(tester, s, const Scaffold(body: HomePage()), ink: ink);
      await work(tester);
      await tester.pumpAndSettle();
      final tiles = find.byType(MonthThumb);
      expect(tiles, findsNWidgets(6));
      final row = tester.getRect(find.text('All months'));
      for (int i = 0; i < 6; i++) {
        final box = tester.getRect(tiles.at(i));
        expect(box.width, closeTo(box.height, .01));
        expect(box.top, greaterThan(row.bottom));
      }
      expect(find.text('Dec 2026'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('1 / 6'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await capture(tester, 'home-months-$theme');
      await close(tester);
    });
  }

  testWidgets('a deal moves finished layers and keeps every card', (
    tester,
  ) async {
    final now = DateTime.now();
    final s = await open(tester, [
      for (int i = 0; i < 9; i++)
        Item(i, date: now.subtract(Duration(days: 40 + i))),
      for (int i = 0; i < 6; i++)
        Item(20 + i, date: DateTime(now.year - 3, now.month, now.day, i + 1)),
    ]);
    await show(tester, s, const Scaffold(body: HomePage()));
    await work(tester);
    await tester.pumpAndSettle();
    final hand = find.byWidgetPredicate(
      (w) =>
          w is Semantics &&
          (w.properties.label ?? '').startsWith(RegExp('Start sifting,|Sift ')),
    );
    final cards = find.descendant(
      of: hand.first,
      matching: find.byType(MediaTile),
    );
    // Every tab's hand is ready from the start, front card first.
    expect(cards, findsNWidgets(9));
    expect(
      [for (final e in cards.evaluate()) (e.widget as MediaTile).size],
      [512, 320, 320, 512, 320, 320, 512, 320, 320],
    );
    final all = cards.evaluate().toList();
    final key = ValueKey('now-${s.media.first.scanKey}');
    expect(find.byKey(key), findsOneWidget);
    await tester.tap(labelled('On this day'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    // Every card is the very widget that was there.
    expect(cards.evaluate().toList(), all);
    for (final e in cards.evaluate()) {
      final card = find.byElementPredicate((x) => x == e);
      expect(
        find.descendant(
          of: hand.first,
          matching: find.ancestor(
            of: card,
            matching: find.byType(RepaintBoundary),
          ),
        ),
        findsWidgets,
      );
      for (final type in [Opacity, FadeTransition]) {
        expect(
          find.descendant(
            of: hand.first,
            matching: find.ancestor(of: card, matching: find.byType(type)),
          ),
          findsNothing,
        );
      }
    }
    // Changing back part way keeps them too.
    await tester.tap(labelled('Recent'));
    await tester.pump(const Duration(milliseconds: 60));
    expect(cards.evaluate().toList(), all);
    // A scan reporting results reaches nothing on this page.
    await tester.pumpAndSettle();
    expect(cards.evaluate().toList(), all);
    s.discovery.notifyListeners();
    expect(tester.binding.hasScheduledFrame, false);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('a chosen library pill follows All, and lets go when tapped', (
    tester,
  ) async {
    final s = await open(tester, gallery());
    await show(tester, s, const Scaffold(body: LibraryPage()));
    await work(tester);
    List<String> chips() => [
      for (final e in find.byType(LibraryChip).evaluate())
        (e.widget as LibraryChip).label,
    ];
    List<String> chosen() => [
      for (final p in tester.widgetList<LibraryChip>(find.byType(LibraryChip)))
        if (p.selected) p.label,
    ];
    final order = [
      'All',
      for (final f in LibraryFilter.values) f.label,
      'Albums',
    ];
    expect(chips(), order);
    for (final label in ['Videos', 'Reviewed']) {
      final chip = find.widgetWithText(LibraryChip, label);
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await work(tester);
      expect(chips(), [
        'All',
        label,
        ...order.where((e) => e != 'All' && e != label),
      ]);
      expect(chosen(), [label]);
      // Back at the left edge, with both in sight.
      expect(tester.getTopLeft(find.widgetWithText(LibraryChip, 'All')).dx, 20);
      await tester.tap(chip);
      await work(tester);
      expect(chips(), order);
      expect(chosen(), ['All']);
    }
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('smart pages and months fit narrow screens and large text', (
    tester,
  ) async {
    final s = await open(tester, gallery(), const Size(320, 568));
    fill(s);
    for (final text in [1.0, 2.0]) {
      for (final page in [
        for (final mode in SmartMode.values) SmartPage(mode),
        const MonthsPage(yearly: false),
        const MonthsPage(yearly: true),
      ]) {
        final name = page is SmartPage ? page.mode.name : 'months';
        await show(tester, s, page, text: text, still: true);
        await work(tester);
        expect(tester.takeException(), isNull, reason: '$name x$text');
        if (page is SmartPage) {
          final select = find.text(
            page.mode == SmartMode.screenshots ? 'Select month' : 'Select all',
          );
          await tester.ensureVisible(select.first);
          await tester.pump();
          await tester.tap(select.first);
          await work(tester);
          expect(find.byType(DockPill), findsWidgets);
          expect(tester.takeException(), isNull, reason: '$name marked x$text');
          if (text == 2) await capture(tester, 'narrow-$name');
        }
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull, reason: '$name end x$text');
      }
    }
    await close(tester);
  });

  testWidgets('home works its tabs out once and has their photos ready', (
    tester,
  ) async {
    final now = DateTime.now();
    final s = await open(tester, [
      for (int i = 0; i < 300; i++)
        Item(i, date: now.subtract(Duration(days: 30 + i))),
      for (int i = 0; i < 6; i++)
        Item(400 + i, date: DateTime(now.year - 3, now.month, now.day, i + 1)),
    ]);
    await show(tester, s, const Scaffold(body: HomePage()));
    await work(tester);
    await tester.pumpAndSettle();
    // Every tab's photos are decoded before any other tab is chosen.
    for (final m in [s.media.first, s.anniversaries.first]) {
      expect(
        PaintingBinding.instance.imageCache.containsKey(Thumbnail(m, 512)),
        true,
      );
    }
    for (final tab in ['On this day', 'Latest', 'Recent']) {
      reads = 0;
      await tester.tap(labelled(tab));
      await tester.pumpAndSettle();
      // Only the cards on screen, never a pass over three hundred items.
      expect(reads, lessThan(60), reason: tab);
    }
    // A decision changes the gallery, so the tabs follow.
    await tester.runAsync(() => s.decide({s.media.first: Decision.keep}));
    await work(tester);
    expect(find.textContaining('1 of 306 reviewed'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('clean lists neither recent photos nor large videos twice', (
    tester,
  ) async {
    final s = await open(tester, gallery());
    await tester.runAsync(() async {
      for (final label in ['Recent photos', 'Large videos', 'December 2026']) {
        await s.start(label, s.media, 5);
      }
    });
    await show(tester, s, const Scaffold(body: CleanPage()));
    await work(tester);
    await tester.scrollUntilVisible(find.text('Yearly'), 200);
    expect(find.text('In progress'), findsOneWidget);
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('Recent photos'), findsNothing);
    expect(find.text('Recent'), findsNothing);
    expect(find.text('Large videos'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Monthly')).dy,
      tester.getTopLeft(find.text('Yearly')).dy,
    );
    await close(tester);
  });

  testWidgets('library photos swipe into one another, unless zoomed', (
    tester,
  ) async {
    final s = await open(tester, gallery().where((m) => !m.video).toList());
    await show(tester, s, const Scaffold(body: LibraryPage()));
    await work(tester);
    // The layout switch has icons only, still named for screen readers.
    expect(find.text('Dynamic'), findsNothing);
    expect(find.text('Square'), findsNothing);
    for (final label in ['Dynamic masonry layout', 'Square grid layout']) {
      final size = tester.getSize(labelled(label));
      expect(size.height, greaterThanOrEqualTo(44));
      expect(size.width, greaterThanOrEqualTo(44));
    }
    await tester.tap(find.byType(MediaTile).at(1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final view = find.byType(PhotoView);
    for (int i = 0; i < 20 && view.evaluate().isEmpty; i++) {
      await work(tester);
    }
    PageController pages() =>
        tester.widget<PageView>(find.byType(PageView)).controller!;
    expect(pages().page, 1);
    Future<void> swipe(double dx) async {
      await tester.timedDrag(
        find.byType(PageView),
        Offset(dx, 0),
        const Duration(milliseconds: 200),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await work(tester);
    }

    await swipe(-250);
    expect(pages().page, 2);
    await tester.tap(find.byTooltip('File information'));
    await work(tester);
    expect(find.text(s.media[2].title), findsOneWidget);
    await tester.binding.handlePopRoute();
    await work(tester);
    // The heart belongs to the photo on screen.
    await tester.tap(find.byTooltip('Add to favourites'));
    await work(tester);
    expect(s.favourites, {s.media[2].key});
    await swipe(250);
    expect(pages().page, 1);
    expect(find.byTooltip('Add to favourites'), findsOneWidget);

    // Zoomed in, the same drag moves the photo and not the page.
    final photo = tester.widget<PhotoView>(view).controller!;
    for (int i = 0; i < 20 && photo.scale == null; i++) {
      await work(tester);
    }
    final center = tester.getCenter(find.byType(PageView));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    final before = photo.position.dx;
    await swipe(-60);
    expect(pages().page, 1);
    expect(photo.position.dx, lessThan(before));
    await swipe(-900);
    expect(pages().page, 1);
    expect(tester.takeException(), isNull);
    await close(tester);
  });
}
