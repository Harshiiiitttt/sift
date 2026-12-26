import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sift/achievements.dart';
import 'package:sift/design.dart';
import 'package:sift/effects.dart';
import 'package:sift/gallery.dart';
import 'package:sift/icons.dart';
import 'package:sift/media.dart';
import 'package:sift/review.dart';
import 'package:sift/store.dart';
import 'package:sift/totals.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'support.dart' show slide;

final pictures = [
  for (final name in ['coast', 'bridge', 'city'])
    File('assets/$name.jpg').readAsBytesSync(),
];

class Item extends Media {
  Item(int i, {int size = 50000000, bool video = false})
    : super(
        AssetEntity(
          id: '$i',
          typeInt: video ? 2 : 1,
          width: 900,
          height: 1100,
          title: 'Item $i',
          createDateSecond: 1766350000 - i * 1000,
        ),
        size,
      );
  @override
  Future<Uint8List?> thumbnail(int side) async => pictures[int.parse(id) % 3];
}

// Holds each removal until the test answers with how many were deleted.
class Trash extends Gallery {
  Trash(this.items);
  List<Media> items;
  Completer<int> answer = Completer();
  int asked = 0, calls = 0;
  bool fails = false;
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
  Future<Set<String>> remove(List<Media> requested) async {
    calls++;
    asked = requested.length;
    final n = await answer.future;
    if (fails) throw PlatformException(code: 'gone');
    final keys = requested.take(n).map((m) => m.key).toSet();
    items = items.where((m) => !keys.contains(m.key)).toList();
    return keys;
  }
}

void main() {
  setUpAll(() async {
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
  });

  final boundary = GlobalKey();
  Widget app(Widget home, InkSet ink, {bool still = false, double text = 1}) =>
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ink.theme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: still,
              textScaler: TextScaler.linear(text),
            ),
            child: child!,
          ),
          home: home,
        ),
      );

  void phone(WidgetTester tester, [Size size = const Size(390, 844)]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  // Lets database work finish without moving the animation clock.
  Future<void> real(WidgetTester tester) async {
    for (int i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
  }

  Future<(Sift, Trash)> queue(
    WidgetTester tester, {
    int count = 6,
    int marked = 6,
    InkSet ink = InkSet.dark,
    bool still = false,
    Size size = const Size(390, 844),
    double text = 1,
    int bytes = 50000000,
  }) async {
    phone(tester, size);
    final gallery = Trash([
      for (int i = 0; i < count; i++) Item(i, size: bytes),
    ]);
    final s = (await tester.runAsync(() async {
      final s = await Sift.open(factory: databaseFactoryFfi, gallery: gallery);
      await s.refresh();
      await s.decide({for (final m in s.media.take(marked)) m: Decision.trash});
      return s;
    }))!;
    addTearDown(s.db.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [siftProvider.overrideWith((ref) => s)],
        child: app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const PendingPage()),
              ),
              child: const Text('Open'),
            ),
          ),
          ink,
          still: still,
          text: text,
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await real(tester);
    await tester.pumpAndSettle();
    return (s, gallery);
  }

  // What the slider is showing, from 0 at rest to 1 at its end.
  double thumb(WidgetTester tester) {
    final bar = tester.getRect(find.byType(DeleteSlider));
    final icon = tester.getCenter(
      find.descendant(
        of: find.byType(DeleteSlider),
        matching: find.byType(SiftIcon),
      ),
    );
    return (icon.dx - bar.left - 32) / (bar.width - DeleteSlider.height);
  }

  test('the slider holds back, then gives way without a jump', () {
    expect(DeleteSlider.resist(0), 0);
    double last = 0;
    for (double p = .02; p < DeleteSlider.commit; p += .02) {
      final at = DeleteSlider.resist(p);
      expect(at, greaterThan(last));
      expect(at, lessThan(p));
      last = at;
    }
    // Nothing about the thumb shows where a yes begins.
    for (double p = .01; p <= 1; p += .01) {
      final step = DeleteSlider.resist(p) - DeleteSlider.resist(p - .01);
      expect(step, inInclusiveRange(.004, .018), reason: '$p');
    }
    expect(DeleteSlider.resist(1), 1);
    for (final p in [.1, .3, .5, .8]) {
      expect(DeleteSlider.fingerAt(DeleteSlider.resist(p)), closeTo(p, .0001));
    }
  });

  for (final (ink, name) in const [
    (InkSet.dark, 'dark'),
    (InkSet.light, 'light'),
  ]) {
    testWidgets('a completed slide waits for the gallery, then shows the check '
        '($name)', (tester) async {
      final (s, gallery) = await queue(tester, ink: ink);
      expect(find.text('6 selected'), findsOneWidget);
      expect(find.text('300 MB estimated'), findsOneWidget);
      expect(find.text('Slide to delete 6 photos'), findsOneWidget);
      expect(find.byTooltip('Deselect'), findsNWidgets(6));
      await slide(tester);
      await real(tester);
      expect(gallery.calls, 1);
      expect(gallery.asked, 6);
      // Nothing claims success while the system is still asking.
      await tester.pump(const Duration(seconds: 3));
      expect(find.byType(DeletionStatus), findsNothing);
      expect(find.text('Waiting for your gallery'), findsOneWidget);
      expect(s.deleted, 0);
      expect(thumb(tester), closeTo(1, .01));
      // Nothing can be changed or left behind part way.
      await tester.tap(find.byTooltip('Deselect').first, warnIfMissed: false);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(PendingPage), findsOneWidget);
      expect(find.text('6 selected'), findsOneWidget);
      expect(s.pending.length, 6);

      gallery.answer.complete(6);
      await real(tester);
      expect(find.byType(DeletionStatus), findsOneWidget);
      final flights = tester
          .widget<DeletionStatus>(find.byType(DeletionStatus))
          .flights;
      expect(flights.length, 6);
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.text('Done').hitTestable(), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('6 photos deleted'), findsOneWidget);
      expect(find.text('Size of deleted files'), findsOneWidget);
      expect(find.text('300 MB'), findsNWidgets(2));
      expect(find.text('300 MB → 0 B'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // The achievement follows the check, and is shown only once.
      expect(find.byType(UnlockPage), findsOneWidget);
      expect(find.text('First Sweep'), findsWidgets);
      await real(tester);
      expect(s.newBadges, isEmpty);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.byType(PendingPage), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('a slide let go early springs back and asks for nothing', (
    tester,
  ) async {
    final (s, gallery) = await queue(tester);
    for (final share in [.2, .5, .62]) {
      await slide(tester, share);
      expect(thumb(tester), greaterThan(.05), reason: '$share');
      await tester.pumpAndSettle();
      expect(thumb(tester), closeTo(0, .001), reason: '$share');
    }
    // Past the point of giving way, and then back again.
    final bar = tester.getRect(find.byType(DeleteSlider));
    final hand = await tester.startGesture(
      bar.centerLeft + const Offset(32, 0),
    );
    for (final dx in [20.0, 200.0, 30.0, -190.0]) {
      await hand.moveBy(Offset(dx, 0));
      await tester.pump(const Duration(milliseconds: 200));
    }
    await hand.up();
    await tester.pumpAndSettle();
    // A swipe that starts beyond the thumb is not a slide, and nor is a tap.
    await tester.dragFrom(bar.center, const Offset(200, 0));
    await tester.pumpAndSettle();
    await tester.tapAt(bar.center);
    await tester.pumpAndSettle();
    expect(thumb(tester), closeTo(0, .001));
    expect(gallery.calls, 0);
    expect(s.pending.length, 6);
    expect(find.byType(BottomSheet), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('sliding again while waiting does not ask twice', (tester) async {
    final (s, gallery) = await queue(tester);
    await slide(tester);
    await slide(tester);
    await real(tester);
    await slide(tester);
    await real(tester);
    expect(gallery.calls, 1);
    // Nor can the store be asked from elsewhere.
    expect(
      await tester.runAsync(
        () => s.deleteSelected(s.pending.map((m) => m.key).toSet()),
      ),
      0,
    );
    expect(gallery.calls, 1);
    gallery.answer.complete(6);
    await real(tester);
    await tester.pumpAndSettle();
    expect(s.deleted, 6);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final fails in [false, true]) {
    testWidgets('a deletion that is ${fails ? "failed" : "cancelled"} restores '
        'the queue', (tester) async {
      final (s, gallery) = await queue(tester);
      gallery.fails = fails;
      await slide(tester);
      await real(tester);
      await tester.pump(const Duration(milliseconds: 300));
      gallery.answer.complete(0);
      await real(tester);
      expect(find.byType(DeletionStatus), findsNothing);
      await tester.pump(const Duration(milliseconds: 60));
      expect(thumb(tester), inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pump();
      expect(thumb(tester), closeTo(0, .001));
      expect(
        find.text(
          fails
              ? 'Could not delete. Everything is still in your queue.'
              : 'Nothing was deleted.',
        ),
        findsOneWidget,
      );
      expect(find.text('6 selected'), findsOneWidget);
      expect((s.pending.length, s.deleted, s.recovered), (6, 0, 0));
      expect(s.newBadges, isEmpty);
      // It can be tried again straight away.
      gallery
        ..fails = false
        ..answer = (Completer()..complete(6));
      await real(tester);
      await tester.pumpAndSettle();
      await slide(tester);
      await real(tester);
      await tester.pumpAndSettle();
      expect(gallery.calls, 2);
      expect(s.deleted, 6);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('hundreds of photos build only what is on screen', (
    tester,
  ) async {
    final (s, gallery) = await queue(tester, count: 450, marked: 450);
    expect(find.byType(MediaTile).evaluate().length, lessThan(40));
    await tester.fling(find.byType(GridView), const Offset(0, -900), 4000);
    await tester.pumpAndSettle();
    await slide(tester);
    gallery.answer.complete(450);
    await real(tester);
    await real(tester);
    // In groups of two hundred, and never more photos in flight than fit.
    expect(gallery.calls, 3);
    final status = tester.widget<DeletionStatus>(find.byType(DeletionStatus));
    expect(status.flights.length, inInclusiveRange(6, 12));
    await tester.pumpAndSettle();
    expect(find.text('450 photos deleted'), findsOneWidget);
    // Everything it earned at once, in one sequence.
    expect(find.byType(UnlockPage), findsOneWidget);
    expect(s.unlocked, milestones);
    expect(find.text('Sift Legend'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a partial deletion keeps the rest and returns to the queue', (
    tester,
  ) async {
    final (s, gallery) = await queue(tester, count: 8, bytes: 5000000);
    await slide(tester);
    gallery.answer.complete(2);
    await real(tester);
    expect(
      tester.widget<DeletionStatus>(find.byType(DeletionStatus)).flights.length,
      2,
    );
    await tester.pumpAndSettle();
    expect(find.text('2 photos deleted'), findsOneWidget);
    expect(find.text('2 / 6'), findsOneWidget);
    expect(
      find.text('4 items were not deleted and stay in your queue.'),
      findsOneWidget,
    );
    expect((s.deleted, s.recovered), (2, 10000000));
    await tester.tap(find.text('Back to queue'));
    await tester.pumpAndSettle();
    expect(find.byType(MediaTile), findsNWidgets(4));
    expect(find.text('4 selected'), findsOneWidget);
    expect(find.text('Slide to delete 4 photos'), findsOneWidget);
    expect(thumb(tester), closeTo(0, .001));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('reduce motion goes straight to the final figures', (
    tester,
  ) async {
    final (_, gallery) = await queue(tester, still: true, bytes: 5000000);
    gallery.answer.complete(6);
    await slide(tester);
    await real(tester);
    expect(find.text('6 photos deleted'), findsOneWidget);
    expect(find.text('30.0 MB'), findsNWidgets(2));
    expect(find.text('Done').hitTestable(), findsOneWidget);
    expect(tester.hasRunningAnimations, false);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'a photo opens large, moves on, and is what turns into the check',
    (tester) async {
      final (s, gallery) = await queue(tester, bytes: 5000000);
      final small = tester.getRect(find.byType(MediaTile).at(1));
      await tester.tapAt(small.center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Show grid'), findsOneWidget);
      final pages = find.byType(PageView);
      expect(tester.getRect(pages).height, greaterThan(400));
      await tester.drag(pages, const Offset(-300, 0));
      await tester.pumpAndSettle();
      // Back leaves the photo before it leaves the page.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PendingPage), findsOneWidget);
      expect(find.byTooltip('Expand photo'), findsOneWidget);
      await tester.tap(find.byTooltip('Expand photo'));
      await tester.pumpAndSettle();
      await slide(tester);
      gallery.answer.complete(6);
      await real(tester);
      final flights = tester
          .widget<DeletionStatus>(find.byType(DeletionStatus))
          .flights;
      expect(flights.single.from.height, greaterThan(400));
      await tester.pumpAndSettle();
      expect(s.deleted, 6);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('selection can be changed one by one or all at once', (
    tester,
  ) async {
    await queue(tester);
    await tester.tap(find.byTooltip('Deselect').first);
    await tester.pumpAndSettle();
    expect(find.text('5 selected'), findsOneWidget);
    expect(find.text('250 MB estimated'), findsOneWidget);
    await tester.tap(find.byTooltip('Select all'));
    await tester.pumpAndSettle();
    expect(find.text('6 selected'), findsOneWidget);
    await tester.tap(find.byTooltip('Deselect all'));
    await tester.pumpAndSettle();
    expect(find.text('0 selected'), findsOneWidget);
    expect(find.text('Select photos to delete'), findsOneWidget);
    // With nothing chosen the slider does not move.
    await slide(tester);
    expect(thumb(tester), 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('restoring a photo moves the others into its place', (
    tester,
  ) async {
    await queue(tester);
    final places = [
      for (int i = 0; i < 2; i++)
        tester.getTopLeft(find.byType(MediaTile).at(i)),
    ];
    await tester.tap(find.byTooltip('Deselect').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Restore to kept'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 190));
    await real(tester);
    await tester.pump(const Duration(milliseconds: 40));
    // On its way: neither where it was nor where it is going.
    expect(
      tester.getTopLeft(find.byType(MediaTile).first).dx,
      inExclusiveRange(places[0].dx, places[1].dx),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getTopLeft(find.byType(MediaTile).first), places[0]);
    expect(find.byType(MediaTile), findsNWidgets(5));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('without sliding, the same deletion asks first', (tester) async {
    final (s, gallery) = await queue(tester, bytes: 5000000);
    final handle = tester.ensureSemantics();
    final node = tester.getSemantics(find.bySemanticsLabel('Delete 6 photos'));
    expect(
      node,
      containsSemantics(isButton: true, isEnabled: true, hasTapAction: true),
    );
    for (final yes in [false, true]) {
      tester.semantics.tap(find.semantics.byLabel('Delete 6 photos'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(gallery.calls, 0);
      if (yes) gallery.answer.complete(6);
      await tester.tap(find.text(yes ? 'Delete' : 'Cancel'));
      await tester.pumpAndSettle();
    }
    await real(tester);
    await tester.pumpAndSettle();
    expect(s.deleted, 6);
    handle.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the result taps once, then offers a way on', (tester) async {
    phone(tester);
    final taps = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') taps.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final list = [Item(0), Item(1, video: true)];
    int celebrations = 0;
    await tester.pumpWidget(
      app(
        DeletionStatus(
          list,
          MediaTotals(list),
          120000000,
          () {},
          before: 400000000,
          total: 140000000,
          unlocked: const [100000000],
          haptics: true,
          celebrate: () => celebrations++,
        ),
        InkSet.light,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('100 MB'), findsNothing);
    expect(find.text('Done').hitTestable(), findsNothing);
    expect(taps, isEmpty);
    expect(celebrations, 0);
    await tester.pumpAndSettle();
    expect(taps, ['HapticFeedbackType.lightImpact']);
    expect(celebrations, 1);
    for (final text in [
      '100 MB',
      '400 MB → 300 MB',
      '1 photo and 1 video deleted',
      '+120 MB',
      'First Sweep',
      'Total deleted',
      'Next: Space Maker at 500 MB',
      'Done',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  for (final ink in [InkSet.dark, InkSet.light]) {
    for (final text in [1.0, 2.0]) {
      testWidgets(
        'queue and results fit a small ${ink == InkSet.dark ? "dark" : "light"} '
        'screen, text x$text',
        (tester) async {
          await queue(tester, ink: ink, size: const Size(320, 568), text: text);
          expect(tester.takeException(), isNull);
          await tester.tap(find.byTooltip('Expand photo'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          final list = [Item(0), Item(1, size: 0), Item(2, video: true)];
          for (final n in [1, 2, 3]) {
            await tester.pumpWidget(
              app(
                DeletionStatus(
                  key: ValueKey(n),
                  list,
                  MediaTotals(list.take(n)),
                  -5,
                  () {},
                  before: 34370000000,
                  total: 1200000000,
                  unlocked: const [100000000, 500000000, 1000000000],
                  remaining: n < 3,
                ),
                ink,
                text: text,
                still: true,
              ),
            );
            await tester.pump();
            expect(tester.takeException(), isNull);
            expect(find.text(n < 3 ? 'Back to queue' : 'Done'), findsOneWidget);
          }
          // Freed space is never reported as negative.
          expect(find.text('Free space change'), findsNothing);
        },
      );
    }
  }
}
