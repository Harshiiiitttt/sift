import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sift/browse.dart';
import 'package:sift/deck.dart';
import 'package:sift/design.dart';
import 'package:sift/gallery.dart';
import 'package:sift/library.dart';
import 'package:sift/main.dart';
import 'package:sift/navigation.dart';
import 'package:sift/settings.dart';
import 'package:sift/store.dart';
import 'package:sift/tutorial.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final photo = File('assets/coast.jpg').readAsBytesSync();
const tick = 'HapticFeedbackType.selectionClick';
int loads = 0;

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
              DateTime.now()
                  .subtract(Duration(days: 9 * i))
                  .millisecondsSinceEpoch ~/
              1000,
        ),
        7100000 + i,
      );
  @override
  Future<Uint8List?> thumbnail(int side) async {
    loads++;
    return photo;
  }

  @override
  Future<File?> file({bool original = false}) async => null;
}

class Shelf extends Gallery {
  Shelf(int count) : items = [for (int i = 0; i < count; i++) Item(i)];
  final List<Media> items;
  int reads = 0;
  @override
  Future<GalleryResult> load({
    bool ask = false,
    void Function(List<Media>)? firstPage,
  }) async {
    reads++;
    return (
      permission: PermissionState.authorized,
      media: items,
      albums: <AssetPathEntity>[],
    );
  }
}

void main() {
  final haptics = <String>[];
  setUpAll(() async {
    sqfliteFfiInit();
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/Inter.ttf'))).load();
  });

  Future<void> work(WidgetTester tester) async {
    for (int i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  Future<Sift> launch(
    WidgetTester tester, {
    int count = 90,
    bool still = false,
    bool haptic = true,
    bool onboarded = true,
    Size size = const Size(390, 844),
    Future<void> Function(Sift s)? prepare,
  }) async {
    haptics.clear();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        haptics.add('${call.arguments}');
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = (await tester.runAsync(() async {
      final s = await Sift.open(
        factory: databaseFactoryFfi,
        gallery: Shelf(count),
      );
      if (onboarded) await s.set('onboarded', true);
      if (still) await s.set('motion', true);
      if (!haptic) await s.set('haptic', false);
      if (onboarded) await s.refresh();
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

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  }

  int tab(WidgetTester tester) =>
      tester.widget<SiftNav>(find.byType(SiftNav)).index;
  Finder navTab(int i) => find.byKey(ValueKey('tab-$i'));
  double pill(WidgetTester tester) =>
      tester.getCenter(find.byKey(const ValueKey('pill'))).dx;
  // How far a page is from the middle, or null while it cannot be seen.
  double? left(WidgetTester tester, Type page) {
    final shown = find.byType(page);
    if (shown.evaluate().isEmpty) return null;
    final x = tester.getTopLeft(shown).dx;
    return x.abs() < 389.9 ? x : null;
  }

  testWidgets('three tabs stand evenly around the middle of the screen', (
    tester,
  ) async {
    for (final width in [320.0, 390.0, 600.0, 1000.0]) {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          theme: InkSet.dark.theme(),
          home: Scaffold(
            bottomNavigationBar: SiftNav(index: 1, select: (_) {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final at = [for (int i = 0; i < 3; i++) tester.getRect(navTab(i))];
      expect(at[1].center.dx, closeTo(width / 2, .01));
      expect(pill(tester), closeTo(width / 2, .01));
      expect(
        at[1].center.dx - at[0].center.dx,
        closeTo(at[2].center.dx - at[1].center.dx, .01),
      );
      for (final rect in at) {
        expect(rect.width, inInclusiveRange(80, 100));
        expect(rect.height, greaterThanOrEqualTo(48));
      }
      expect(navTab(3), findsNothing);
    }
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Home and Library slide past each other without Clean', (
    tester,
  ) async {
    await launch(tester);
    for (final target in [2, 0]) {
      final (from, to) = target == 2
          ? (HomePage, LibraryPage)
          : (LibraryPage, HomePage);
      await tester.tap(navTab(target));
      // The tick does not wait for a frame.
      expect(haptics, [tick]);
      double? last;
      int together = 0;
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(left(tester, CleanPage), isNull, reason: 'frame $i');
        final a = left(tester, from), b = left(tester, to);
        if (a != null && b != null) {
          together++;
          // Edge to edge, with nothing showing between them.
          expect((a - b).abs(), closeTo(390, .5));
        }
        if (b != null) {
          if (last != null) expect(b.abs(), lessThanOrEqualTo(last + .01));
          last = b.abs();
        }
      }
      expect(together, greaterThan(5));
      await work(tester);
      expect(tab(tester), target);
      expect(left(tester, to), 0);
      expect(haptics, [tick]);
      haptics.clear();
    }
    await close(tester);
  });

  testWidgets('a tap for Clean on the way past it moves without a jump', (
    tester,
  ) async {
    await launch(tester);
    for (final wait in [48, 160]) {
      await tester.tap(navTab(2));
      await tester.pump();
      await tester.pump(Duration(milliseconds: wait));
      final before = (left(tester, HomePage), left(tester, LibraryPage));
      final start = pill(tester);
      await tester.tap(navTab(1));
      await tester.pump();
      expect(
        (left(tester, HomePage), left(tester, LibraryPage)),
        before,
        reason: 'the pages stay where they are',
      );
      expect(pill(tester), closeTo(start, .01));
      double x = pill(tester);
      final goal = tester.getCenter(navTab(1)).dx, way = (goal - x).sign;
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect((pill(tester) - x) * way, greaterThanOrEqualTo(-.01));
        x = pill(tester);
      }
      await work(tester);
      expect(tab(tester), 1);
      expect(left(tester, CleanPage), 0);
      expect(left(tester, HomePage), isNull);
      expect(left(tester, LibraryPage), isNull);
      await tester.tap(navTab(0));
      await work(tester);
    }
    expect(haptics.length, 6);
    await close(tester);
  });

  testWidgets('Library follows a finger, and its own gestures come first', (
    tester,
  ) async {
    await launch(tester);
    await tester.tap(navTab(2));
    await work(tester);
    haptics.clear();
    final stride =
        tester.getCenter(navTab(2)).dx - tester.getCenter(navTab(1)).dx;
    // One finger sideways brings Clean along with the pill.
    var hand = await tester.startGesture(const Offset(60, 500));
    await hand.moveBy(const Offset(30, 0));
    await hand.moveBy(const Offset(120, 0));
    await tester.pump();
    final x = left(tester, LibraryPage)!;
    expect(x, greaterThan(100));
    expect(left(tester, CleanPage), closeTo(x - 390, .5));
    expect(
      tester.getCenter(navTab(2)).dx - pill(tester),
      closeTo(stride * x / 390, .5),
    );
    // A second finger is a pinch, so the pages go back.
    final other = await tester.startGesture(const Offset(300, 500));
    await other.moveBy(const Offset(60, 0));
    await hand.moveBy(const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(left(tester, LibraryPage), 0);
    await other.up();
    await hand.up();
    await work(tester);
    expect(tab(tester), 2);
    expect(find.byType(LibraryPage), findsOneWidget);
    haptics.clear();

    // The row of collections scrolls by itself.
    await tester.fling(find.text('Videos'), const Offset(-150, 0), 900);
    await tester.pumpAndSettle();
    expect(tab(tester), 2);
    expect(haptics, isEmpty);

    // Scrolling down is not a swipe across.
    await tester.dragFrom(const Offset(200, 600), const Offset(30, -250));
    await tester.pumpAndSettle();
    expect(tab(tester), 2);

    // Neither is holding a photo and dragging over others.
    hand = await tester.startGesture(const Offset(60, 400));
    await tester.pump(const Duration(milliseconds: 700));
    await hand.moveBy(const Offset(240, 0));
    await tester.pump();
    expect(find.textContaining('selected'), findsOneWidget);
    expect(left(tester, LibraryPage), 0);
    await hand.up();
    await tester.pumpAndSettle();
    // While picking, the page stays even for a plain swipe.
    await tester.flingFrom(const Offset(80, 500), const Offset(220, 0), 1200);
    await tester.pumpAndSettle();
    expect(tab(tester), 2);
    expect(find.textContaining('selected'), findsOneWidget);
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    haptics.clear();
    await tester.flingFrom(const Offset(80, 500), const Offset(220, 0), 1200);
    await tester.pumpAndSettle();
    expect(tab(tester), 1);
    expect(haptics, [tick]);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  for (final (index, page) in const [(0, HomePage), (1, CleanPage)]) {
    testWidgets('Settings slides over $page and hands it back at its top', (
      tester,
    ) async {
      await launch(tester);
      if (index > 0) {
        await tester.tap(navTab(index));
        await work(tester);
      }
      final gear = find.byTooltip('Settings');
      expect(gear, findsOneWidget);
      // To the right of the button beside it, at the same height.
      final beside = tester.getCenter(
        find.byTooltip(index == 0 ? 'Statistics' : 'Review marked items'),
      );
      expect(tester.getCenter(gear).dx, greaterThan(beside.dx + 30));
      expect(tester.getCenter(gear).dy, closeTo(beside.dy, .5));
      final list = find.descendant(
        of: find.byType(page),
        matching: find.byType(ListView),
      );
      final y = tester.getTopLeft(gear).dy;
      // Wherever it was left, it is back at its top.
      await tester.drag(list, const Offset(0, -24));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(gear).dy, lessThan(y));
      haptics.clear();
      await tester.tap(gear);
      await tester.tap(gear, warnIfMissed: false);
      expect(haptics, [tick]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      final entering = tester.getTopLeft(find.byType(SettingsPage));
      expect(entering.dx, inExclusiveRange(0, 390));
      expect(entering.dy, 0);
      await tester.pumpAndSettle();
      expect(find.byType(SiftNav), findsNothing);
      expect(tester.getTopLeft(find.byType(SettingsPage)).dx, 0);

      // Pulled back a little from the edge it stays, and further it goes.
      await tester.timedDragFrom(
        const Offset(4, 400),
        const Offset(90, 0),
        const Duration(milliseconds: 900),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);
      await tester.timedDragFrom(
        const Offset(4, 400),
        const Offset(300, 0),
        const Duration(milliseconds: 400),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsNothing);
      expect(tab(tester), index);
      expect(tester.getTopLeft(gear).dy, closeTo(y, .01));

      for (final leave in [
        () => tester.tap(find.byTooltip('Back')),
        () async => tester.binding.handlePopRoute(),
      ]) {
        await tester.tap(gear);
        await tester.pumpAndSettle();
        expect(find.byType(SettingsPage), findsOneWidget);
        await leave();
        await tester.pumpAndSettle();
        expect(find.byType(SettingsPage), findsNothing);
        expect(tab(tester), index);
        expect(tester.getTopLeft(gear).dy, closeTo(y, .01));
      }
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  }

  testWidgets('reduced motion and muted haptics reach Settings too', (
    tester,
  ) async {
    await launch(tester, still: true, haptic: false);
    await tester.tap(navTab(2));
    await tester.pump();
    await tester.pump();
    expect(left(tester, LibraryPage), 0);
    await tester.tap(navTab(0));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(tester.getTopLeft(find.byType(SettingsPage)).dx, 0);
    expect(haptics, isEmpty);
    await close(tester);
  });

  testWidgets('Home changes hands from pictures it already has', (
    tester,
  ) async {
    final s = await launch(tester, count: 6000);
    final labels = tester
        .widget<SlideSwitch>(find.byType(SlideSwitch).first)
        .labels;
    // The middle one depends on today's date.
    expect(labels.length, 3);
    final [now, past, month] = labels;
    haptics.clear();
    loads = 0;
    final reads = (s.gallery as Shelf).reads;
    int updates = 0;
    s.addListener(() => updates++);
    final built = <Type, int>{};
    debugOnRebuildDirtyWidget = (e, _) =>
        built.update(e.widget.runtimeType, (n) => n + 1, ifAbsent: () => 1);
    for (final label in [past, month, now]) {
      await tester.tap(find.text(label).first);
      expect(haptics.length, 1);
      await tester.pump();
      // Chosen at once, whatever the photos are doing.
      expect(
        labels[tester
            .widget<SlideSwitch>(find.byType(SlideSwitch).first)
            .index],
        label,
      );
      await tester.pump(const Duration(milliseconds: 380));
      haptics.clear();
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.hasRunningAnimations, isFalse);
    }
    // Quicker than it can settle, each choice carries on from the last.
    for (final label in [past, now, month, past]) {
      await tester.tap(find.text(label).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pumpAndSettle();
    debugOnRebuildDirtyWidget = null;
    expect(tester.widget<SlideSwitch>(find.byType(SlideSwitch).first).index, 1);
    expect(haptics.length, 4);
    expect((loads, updates), (0, 0));
    expect((s.gallery as Shelf).reads, reads);
    // Neither the page, its months nor any card is built again.
    expect(built[HomePage], isNull);
    expect(built[HomeMonths], isNull);
    expect(built[MonthThumb], isNull);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  for (final reverse in [false, true]) {
    testWidgets('the tutorial teaches and keeps to its photos '
        '(reverse: $reverse)', (tester) async {
      final s = await launch(
        tester,
        onboarded: false,
        prepare: (s) => s.set('reverse', reverse),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final side = reverse ? 'left' : 'right',
          other = reverse ? 'right' : 'left';
      final way = reverse ? -1.0 : 1.0;
      double guide() => tester
          .widget<FadeTransition>(
            find
                .descendant(
                  of: find.byType(GestureGuide),
                  matching: find.byType(FadeTransition),
                )
                .first,
          )
          .opacity
          .value;
      expect(find.text('Swipe $side'), findsOneWidget);
      expect(guide(), 1);
      final ring = tester.getCenter(find.byKey(const ValueKey('step')));
      final deck = tester.getCenter(find.byType(Deck)) - const Offset(0, 60);
      // A try that stops short puts the guide back.
      final hand = await tester.startGesture(deck);
      await hand.moveBy(Offset(20 * way, 0));
      await hand.moveBy(Offset(30 * way, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(guide(), 0);
      await hand.moveBy(Offset(-30 * way, 0));
      await hand.up();
      await tester.pumpAndSettle();
      expect(guide(), 1);
      expect(find.text('Swipe $side'), findsOneWidget);

      await tester.dragFrom(deck, Offset(200 * way, 0));
      await tester.pumpAndSettle();
      expect(find.text('Swipe $other'), findsOneWidget);
      expect(
        tester.getCenter(find.byKey(const ValueKey('step'))).dx,
        greaterThan(ring.dx + 30),
      );
      // The buttons do the same, and Undo goes back a step.
      await tester.tap(find.byTooltip('Mark for deletion'));
      await tester.pumpAndSettle();
      expect(find.text('Swipe up'), findsOneWidget);
      await tester.tap(find.byTooltip('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('to mark for deletion'), findsOneWidget);
      await tester.dragFrom(deck, Offset(-200 * way, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Favourite'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Your gallery stays\non your phone.'), findsOneWidget);
      // Nothing about the real gallery was read, decided or saved.
      expect((s.gallery as Shelf).reads, 0);
      expect(
        (s.states.length, s.favourites.length, s.rounds.length, s.reviewed),
        (0, 0, 0, 0),
      );
      expect(await tester.runAsync(() => s.db.query('events')), isEmpty);
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  }

  testWidgets('leaving the tutorial mid-swipe calls nothing back', (
    tester,
  ) async {
    await launch(tester, onboarded: false);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Keep'));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('Your gallery stays\non your phone.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });
}
