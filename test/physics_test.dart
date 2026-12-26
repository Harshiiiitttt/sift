import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sift/browse.dart';
import 'package:sift/deck.dart';
import 'package:sift/design.dart';
import 'package:sift/icons.dart';
import 'package:sift/library.dart';
import 'package:sift/media.dart';
import 'package:sift/navigation.dart';
import 'package:sift/review.dart';
import 'package:sift/session.dart';
import 'package:sift/settings.dart';
import 'package:sift/store.dart';
import 'support.dart';

const tick = 'HapticFeedbackType.selectionClick';
const light = 'HapticFeedbackType.lightImpact';
const frame = Duration(milliseconds: 16);

void main() {
  final haptics = <String>[];
  setUpAll(loadFonts);
  setUp(() {
    haptics.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add('${call.arguments}');
          }
          return null;
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );

  group('slide to delete', () {
    int commits = 0;
    late StateSetter update;
    bool enabled = true;
    String? running;
    // Whether the page takes up the deletion, as it does unless it is busy.
    bool accepts = true;

    Future<void> show(
      WidgetTester tester, {
      bool still = false,
      bool buzz = true,
    }) async {
      commits = 0;
      enabled = accepts = true;
      running = null;
      await tester.pumpWidget(
        MaterialApp(
          theme: InkSet.dark.theme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!,
          ),
          home: Center(
            child: SizedBox(
              width: 346,
              child: StatefulBuilder(
                builder: (context, set) {
                  update = set;
                  return DeleteSlider(
                    'Slide to delete 6 photos',
                    action: 'Delete 6 photos',
                    enabled: enabled,
                    haptics: buzz,
                    running: running,
                    onAsk: () {},
                    onCommit: () {
                      commits++;
                      if (accepts) set(() => running = 'Waiting');
                    },
                  );
                },
              ),
            ),
          ),
        ),
      );
    }

    const travel = 346 - DeleteSlider.height;
    Rect bar(WidgetTester tester) => tester.getRect(find.byType(DeleteSlider));
    Rect pill(WidgetTester tester) => tester.getRect(
      find.descendant(
        of: find.byType(DeleteSlider),
        matching: find.byType(AnimatedContainer),
      ),
    );
    double lead(WidgetTester tester) =>
        tester.widget<SiftIcon>(find.byType(SiftIcon)).lead;
    double words(WidgetTester tester) => tester
        .widget<Opacity>(
          find
              .ancestor(
                of: find.text('Slide to delete 6 photos'),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;
    Future<TestGesture> grab(WidgetTester tester) =>
        tester.startGesture(bar(tester).centerLeft + const Offset(32, 0));

    testWidgets('the thumb follows in the same frame, and stretches a little', (
      tester,
    ) async {
      await show(tester);
      expect(pill(tester).size, const Size(64, 64));
      expect(lead(tester), 0);
      expect(words(tester), 1);
      final hand = await grab(tester);
      double most = 0, fade = 1, right = pill(tester).right;
      for (int i = 1; i <= 20; i++) {
        await hand.moveBy(const Offset(travel / 20, 0));
        await tester.pump();
        final p = i / 20, at = DeleteSlider.resist(p);
        final now = pill(tester);
        final stretch = (now.width - travel * at) / 64 - 1;
        expect(stretch, inInclusiveRange(-.0001, .0401), reason: '$p');
        most = stretch > most ? stretch : most;
        expect(now.right, greaterThan(right));
        right = now.right;
        expect(right, lessThanOrEqualTo(bar(tester).right + .001));
        expect(words(tester), lessThanOrEqualTo(fade));
        fade = words(tester);
        if (i == 3) expect(fade, inExclusiveRange(.5, 1));
        if (i == 8) expect(lead(tester), greaterThan(.5));
      }
      expect(most, greaterThan(.03));
      expect(fade, 0);
      // Neither passing the point of a yes nor reaching the end says anything.
      expect(haptics, isEmpty);
      expect(commits, 0);
      await hand.moveBy(const Offset(-travel, 0));
      await hand.up();
      await tester.pumpAndSettle();
      expect(commits, 0);
      expect(pill(tester).size, const Size(64, 64));
    });

    testWidgets('let go early it springs back a touch too far, then rests', (
      tester,
    ) async {
      await show(tester);
      final hand = await grab(tester);
      await hand.moveBy(const Offset(travel * .55, 0));
      await tester.pump(const Duration(milliseconds: 100));
      await hand.up();
      double least = 64;
      int frames = 0;
      while (tester.hasRunningAnimations && frames++ < 90) {
        await tester.pump(frame);
        final width = pill(tester).width;
        if (width < least) least = width;
      }
      expect(least, inInclusiveRange(64 * .95, 63.8));
      expect(frames, lessThan(50));
      expect(pill(tester).size, const Size(64, 64));
      expect(commits, 0);
      expect(haptics, isEmpty);
    });

    testWidgets('a flick is not enough, however fast', (tester) async {
      await show(tester);
      await tester.flingFrom(
        bar(tester).centerLeft + const Offset(32, 0),
        const Offset(travel * .5, 0),
        6000,
      );
      await tester.pumpAndSettle();
      expect(commits, 0);
      expect(pill(tester).width, 64);
    });

    testWidgets('completed, it gives at the end and commits exactly once', (
      tester,
    ) async {
      await show(tester);
      final hand = await grab(tester);
      await hand.moveBy(const Offset(travel * .8, 0));
      await tester.pump();
      expect(commits, 0);
      await hand.up();
      // Asked for at once, with one light tick.
      expect(commits, 1);
      expect(haptics, [light]);
      double least = 346;
      bool arrived = false;
      for (int i = 0; i < 60; i++) {
        await tester.pump(frame);
        final width = pill(tester).width;
        if (width > 345) arrived = true;
        if (arrived && width < least) least = width;
        // More sliding while it is on its way changes nothing.
        if (i == 3 || i == 30) {
          final again = await tester.startGesture(
            pill(tester).centerRight - const Offset(32, 0),
          );
          await again.moveBy(const Offset(-120, 0));
          await again.moveBy(const Offset(200, 0));
          await again.up();
        }
      }
      expect(arrived, true);
      expect(least, inInclusiveRange(346 - 64 * .05 - .01, 345.9));
      expect(pill(tester).width, closeTo(346, .01));
      expect(commits, 1);
      expect(haptics, [light]);
    });

    testWidgets('a finger taken away by the system never deletes', (
      tester,
    ) async {
      await show(tester);
      final hand = await grab(tester);
      await hand.moveBy(const Offset(travel, 0));
      await tester.pump();
      await hand.cancel();
      await tester.pumpAndSettle();
      expect(commits, 0);
      expect(haptics, isEmpty);
      expect(pill(tester).width, 64);
    });

    testWidgets('nor does one still down when the choice goes away', (
      tester,
    ) async {
      await show(tester);
      final hand = await grab(tester);
      await hand.moveBy(const Offset(travel, 0));
      await tester.pump();
      update(() => enabled = false);
      await tester.pump();
      await hand.moveBy(const Offset(5, 0));
      await hand.up();
      await tester.pumpAndSettle();
      expect(commits, 0);
      expect(pill(tester).width, 64);
    });

    testWidgets('it can be caught on its way back without a jump', (
      tester,
    ) async {
      await show(tester);
      var hand = await grab(tester);
      await hand.moveBy(const Offset(travel * .6, 0));
      await tester.pump(const Duration(milliseconds: 100));
      await hand.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      final width = pill(tester).width;
      expect(width, greaterThan(100));
      hand = await tester.startGesture(
        pill(tester).centerRight - const Offset(32, 0),
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(pill(tester).width, closeTo(width, 1));
      await hand.moveBy(const Offset(travel, 0));
      await tester.pump();
      await hand.up();
      expect(commits, 1);
      await tester.pumpAndSettle();
    });

    testWidgets('turned down, it goes back and can be tried again', (
      tester,
    ) async {
      await show(tester);
      accepts = false;
      for (int i = 1; i <= 2; i++) {
        final hand = await grab(tester);
        await hand.moveBy(const Offset(travel, 0));
        await hand.up();
        await tester.pumpAndSettle();
        expect(commits, i);
        expect(pill(tester).width, 64);
      }
    });

    testWidgets('still and silent, it only follows the finger', (tester) async {
      await show(tester, still: true, buzz: false);
      var hand = await grab(tester);
      await hand.moveBy(const Offset(travel * .4, 0));
      await tester.pump();
      expect(
        pill(tester).width,
        closeTo(64 + travel * DeleteSlider.resist(.4), .01),
      );
      expect(pill(tester).height, 64);
      expect(lead(tester), 0);
      await hand.up();
      await tester.pump();
      expect(pill(tester).width, 64);
      hand = await grab(tester);
      await hand.moveBy(const Offset(travel, 0));
      await hand.up();
      await tester.pump();
      expect(commits, 1);
      expect(pill(tester).width, 346);
      expect(haptics, isEmpty);
    });
  });

  Finder navTab(int i) => find.byKey(ValueKey('tab-$i'));
  ScrollPosition listOf(WidgetTester tester, Type page) => tester
      .stateList<ScrollableState>(
        find.descendant(
          of: find.byType(page, skipOffstage: false),
          matching: find.byType(Scrollable, skipOffstage: false),
          skipOffstage: false,
        ),
      )
      .map((s) => s.position)
      .firstWhere((p) => p.axis == Axis.vertical);
  List<Pic> many([int n = 200]) => [for (int i = 0; i < n; i++) Pic(i)];

  group('every page opens at its top', () {
    testWidgets('tabs do so before they come into view', (tester) async {
      final gallery = Pics(many());
      await launchApp(tester, gallery.items, gallery: gallery);
      final loads = gallery.loads;
      final state = <Type, Element>{};
      for (final (tab, page) in const [(0, HomePage), (1, CleanPage)]) {
        await tester.tap(navTab(tab));
        await work(tester);
        state[page] = tester.element(find.byType(page));
        final list = listOf(tester, page);
        expect(list.maxScrollExtent, greaterThan(20), reason: '$page');
        list.jumpTo(list.maxScrollExtent.clamp(0, 900));
        await tester.pump();
        await tester.tap(navTab((tab + 1) % 3));
        await work(tester);
        await tester.tap(navTab(tab));
        for (int i = 0; i < 30; i++) {
          await tester.pump(frame);
          if (find.byType(page).evaluate().isNotEmpty) {
            expect(listOf(tester, page).pixels, 0, reason: '$page, frame $i');
          }
        }
        await work(tester);
      }
      // Nothing was made again or read again for it.
      expect(gallery.loads, loads);
      for (final MapEntry(key: page, value: was) in state.entries) {
        expect(tester.element(find.byType(page, skipOffstage: false)), was);
      }
      await closeApp(tester);
    });

    for (final still in [false, true]) {
      testWidgets(
        'tapping the open tab goes up ${still ? "at once" : "smoothly"}',
        (tester) async {
          await launchApp(tester, many(), still: still);
          await tester.tap(navTab(2));
          await work(tester);
          final list = listOf(tester, LibraryPage);
          for (final from in [500.0, list.maxScrollExtent]) {
            list.jumpTo(from);
            await tester.pump();
            haptics.clear();
            await tester.tap(navTab(2));
            await tester.pump();
            if (still) {
              expect(list.pixels, 0);
              continue;
            }
            int frames = 0;
            double last = list.pixels;
            while (list.pixels > 0 && frames < 60) {
              await tester.pump(frame);
              frames++;
              expect(list.pixels, lessThanOrEqualTo(last));
              last = list.pixels;
            }
            expect(frames * 16, inInclusiveRange(250, 350));
            expect(haptics, isEmpty);
          }
          await tester.pumpAndSettle();
          await closeApp(tester);
        },
      );
    }

    testWidgets('a tab caught as it leaves glides up instead of jumping', (
      tester,
    ) async {
      await launchApp(tester, many(), size: const Size(390, 640));
      final list = listOf(tester, HomePage);
      final low = list.maxScrollExtent;
      expect(low, greaterThan(100));
      list.jumpTo(low);
      await tester.pump();
      await tester.tap(navTab(1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(navTab(0));
      await tester.pump();
      expect(list.pixels, greaterThan(low / 2));
      await work(tester);
      expect(listOf(tester, HomePage).pixels, 0);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });

    testWidgets('so do pages under one that closes, with their choices', (
      tester,
    ) async {
      await launchApp(tester, many(400), size: const Size(390, 640));
      final home = listOf(tester, HomePage);
      home.jumpTo(home.maxScrollExtent);
      await tester.pump();
      await tester.tap(find.text('All months'));
      await work(tester);
      await tester.tap(find.byTooltip('Oldest first'));
      await work(tester);
      listOf(tester, MonthsPage).jumpTo(400);
      await tester.pump();
      await tester.tap(find.byType(GroupTile).hitTestable().first);
      await work(tester);
      expect(find.byType(SessionPage), findsOneWidget);
      await tester.tap(find.byTooltip('Save and exit'));
      await tester.pump();
      expect(listOf(tester, MonthsPage).pixels, 0);
      await work(tester);
      expect(find.byTooltip('Newest first'), findsOneWidget);
      await tester.pageBack();
      await tester.pump();
      expect(listOf(tester, HomePage).pixels, 0);
      await work(tester);

      await tester.tap(find.byTooltip('Settings'));
      await work(tester);
      listOf(tester, SettingsPage).jumpTo(200);
      await tester.pump();
      // A sheet lies over the page without leaving it.
      showModalBottomSheet<void>(
        context: tester.element(find.byType(SettingsPage)),
        useRootNavigator: true,
        builder: (_) => const SizedBox(height: 100),
      ).ignore();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(listOf(tester, SettingsPage).pixels, 200);
      await closeApp(tester);
    });

    testWidgets('the photo viewer returns to the photo, not to the top', (
      tester,
    ) async {
      await launchApp(tester, many());
      await tester.tap(navTab(2));
      await work(tester);
      final list = listOf(tester, LibraryPage)..jumpTo(700);
      await tester.pump();
      await tester.tapAt(const Offset(100, 420));
      await work(tester);
      expect(find.byType(Viewer), findsOneWidget);
      await tester.binding.handlePopRoute();
      await work(tester);
      expect(find.byType(Viewer), findsNothing);
      expect(list.pixels, 700);
      await closeApp(tester);
    });

    testWidgets('but the library stays exactly where it was', (tester) async {
      final gallery = Pics(many(400));
      final s = await launchApp(
        tester,
        gallery.items,
        gallery: gallery,
        prepare: (s) async {
          await s.set('libraryLayout', 'square');
          await s.set('grid', 4);
        },
      );
      await tester.tap(navTab(2));
      await work(tester);
      final page = tester.element(find.byType(LibraryPage));
      final loads = gallery.loads;
      for (final at in [733.5, 2100.25]) {
        listOf(tester, LibraryPage).jumpTo(at);
        await tester.pump();
        final width = tester.getSize(find.byType(MediaTile).first).width;
        Future<void> back() async {
          await tester.tap(navTab(2));
          for (int i = 0; i < 30; i++) {
            await tester.pump(frame);
            expect(listOf(tester, LibraryPage).pixels, at, reason: '$i');
          }
          await work(tester);
        }

        // By the bar, past Clean, and caught before it was out of sight.
        for (final (tab, wait) in [(1, 0), (0, 0), (1, 60), (0, 60)]) {
          await tester.tap(navTab(tab));
          await tester.pump();
          wait == 0
              ? await work(tester)
              : await tester.pump(Duration(milliseconds: wait));
          await back();
        }
        // By a finger.
        await tester.fling(find.byType(TabPages), const Offset(200, 0), 1200);
        await work(tester);
        expect(find.byType(CleanPage), findsOneWidget);
        await tester.fling(find.byType(CleanPage), const Offset(-200, 0), 1200);
        await work(tester);
        expect(listOf(tester, LibraryPage).pixels, at);
        // While other pages open and close over the tabs.
        await tester.tap(navTab(0));
        await work(tester);
        await tester.tap(find.byTooltip('Settings'));
        await work(tester);
        await tester.pageBack();
        await work(tester);
        await back();
        // A photo, opened and closed.
        await tester.tapAt(const Offset(60, 420));
        await work(tester);
        expect(find.byType(Viewer), findsOneWidget);
        await tester.binding.handlePopRoute();
        await work(tester);
        expect(listOf(tester, LibraryPage).pixels, at);
        expect(tester.getSize(find.byType(MediaTile).first).width, width);
      }
      expect(tester.element(find.byType(LibraryPage)), page);
      expect(gallery.loads, loads);
      expect(s.prefs['grid'], 4);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });

    testWidgets('filters and search outlive leaving the tab', (tester) async {
      await launchApp(tester, many());
      await tester.tap(navTab(2));
      await work(tester);
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'item 1');
      await work(tester);
      final shown = find.text('111');
      expect(shown, findsOneWidget);
      listOf(tester, LibraryPage).jumpTo(300);
      await tester.pump();
      await tester.tap(navTab(0));
      await work(tester);
      await tester.tap(navTab(2));
      await work(tester);
      expect(shown, findsOneWidget);
      expect(listOf(tester, LibraryPage).pixels, 300);
      await closeApp(tester);
    });
  });

  group('a photo and the deck', () {
    final flight = find.byKey(const ValueKey('session-photo-flight'));
    // The front card of the deck.
    Rect front(WidgetTester tester, String key) => tester.getRect(
      find
          .descendant(
            of: find.byType(Deck),
            matching: find.byKey(ValueKey(key)),
          )
          .first,
    );
    Rect onHome(WidgetTester tester, String key) => tester.getRect(
      find
          .descendant(
            of: find.byWidgetPredicate(
              (w) =>
                  w is MediaHero &&
                  w.item.key == key &&
                  w.origin == Origin.home &&
                  w.dealt,
            ),
            matching: find.byType(MediaTile),
          )
          .first,
    );
    Future<void> decode(WidgetTester tester) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
    }

    testWidgets('it flies there and back again in one piece', (tester) async {
      final s = await launchApp(tester, many(30));
      final m = s.media.first;
      final home = onHome(tester, m.key);
      await tester.tap(find.text('Start sifting'));
      await decode(tester);
      await tester.pump(const Duration(milliseconds: 1));
      expect(flight, findsOneWidget);
      expect(tester.getRect(flight).center.dy, closeTo(home.center.dy, 3));
      expect(tester.getRect(flight).height, closeTo(home.height, 4));
      double grown = 0;
      int ms = 0;
      while (flight.evaluate().isNotEmpty && ms < 900) {
        // Never two of it: the places it left and is going to are empty.
        expect(flight, findsOneWidget, reason: '$ms');
        final h = tester.getRect(flight).height;
        if (h > grown) grown = h;
        await tester.pump(frame);
        ms += 16;
      }
      expect(ms, inInclusiveRange(350, 470));
      final there = front(tester, m.key);
      // Arrives a touch too large, then settles.
      expect(grown, inExclusiveRange(there.height, there.height * 1.03));
      await work(tester);
      expect(dealing, isNull);
      expect(dealMotion.value, 0);

      await tester.tap(find.byTooltip('Save and exit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(flight, findsOneWidget);
      expect(tester.getRect(flight).height, closeTo(there.height, 4));
      ms = 0;
      while (flight.evaluate().isNotEmpty && ms < 900) {
        await tester.pump(frame);
        ms += 16;
      }
      expect(ms, inInclusiveRange(280, 350));
      await work(tester);
      expect(find.byType(SessionPage), findsNothing);
      expect(onHome(tester, m.key), rectMoreOrLessEquals(home, epsilon: .5));
      expect(dealing, isNull);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });

    testWidgets('the photo reached is the one that returns', (tester) async {
      final s = await launchApp(tester, many(30));
      // Out of sight when it left, and back in view for the landing.
      await tester.tap(find.text('Start sifting'));
      await work(tester);
      for (final way in const [Offset(-240, 0), Offset(240, 0)]) {
        await tester.drag(find.byType(Deck), way);
        await work(tester);
        await work(tester);
      }
      final next = s.upcoming(s.rounds.first).first;
      expect(next.key, s.media[2].key);
      await tester.tap(find.byTooltip('Save and exit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(flight, findsOneWidget);
      expect(
        find.descendant(of: flight, matching: find.byKey(ValueKey(next.key))),
        findsOneWidget,
      );
      await work(tester);
      expect(onHome(tester, next.key).height, greaterThan(100));
      expect(s.rounds.first.count, 2);
      await closeApp(tester);
    });

    testWidgets('with nowhere to return to, the page simply leaves', (
      tester,
    ) async {
      final s = await launchApp(tester, many(40));
      // From another tab, where no photo stands for it.
      await tester.tap(navTab(1));
      await work(tester);
      await tester.runAsync(() async {
        s.opened((await s.start('Loose', s.media.skip(5), 5))!);
      });
      await work(tester);
      openSession(tester.element(find.byType(CleanPage)), s, s.current!);
      await work(tester);
      expect(find.byType(SessionPage), findsOneWidget);
      await tester.tap(find.byTooltip('Save and exit'));
      for (int i = 0; i < 25; i++) {
        await tester.pump(frame);
        expect(flight, findsNothing);
      }
      await work(tester);
      expect(find.byType(SessionPage), findsNothing);
      expect(dealing, isNull);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });

    testWidgets('a photo gone from the gallery meanwhile is not sent back', (
      tester,
    ) async {
      final gallery = Pics(many(30));
      final s = await launchApp(tester, gallery.items, gallery: gallery);
      final m = s.media.first;
      await tester.tap(find.text('Start sifting'));
      await work(tester);
      gallery.items = gallery.items.skip(1).toList();
      await tester.runAsync(s.refresh);
      await work(tester);
      final next = s.upcoming(s.rounds.first).first;
      expect(next.key, isNot(m.key));
      await tester.tap(find.byTooltip('Save and exit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(ValueKey(m.key)), findsNothing);
      await work(tester);
      expect(onHome(tester, next.key).height, greaterThan(100));
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });

    testWidgets('turning back part way takes the photo back from there', (
      tester,
    ) async {
      final s = await launchApp(tester, many(30));
      final m = s.media.first;
      final home = onHome(tester, m.key);
      for (final wait in [40, 150, 300]) {
        await tester.tap(find.byType(FilledButton).first);
        await decode(tester);
        await tester.pump(Duration(milliseconds: wait));
        expect(flight, findsOneWidget);
        final before = tester.getRect(flight);
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(flight, findsOneWidget);
        expect(
          (tester.getRect(flight).height - before.height).abs(),
          lessThan(12),
        );
        await work(tester);
        expect(flight, findsNothing);
        expect(find.byType(SessionPage), findsNothing);
        expect(onHome(tester, m.key), rectMoreOrLessEquals(home, epsilon: .5));
        expect((dealing, dealMotion.value), (null, 0));
      }
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });

    testWidgets('quick taps open one session, also while the last one leaves', (
      tester,
    ) async {
      final s = await launchApp(tester, many(30));
      final button = tester.getCenter(find.text('Start sifting'));
      await tester.tapAt(button);
      await tester.tapAt(button);
      await work(tester);
      expect(s.rounds, hasLength(1));
      expect(find.byType(SessionPage, skipOffstage: false), findsOneWidget);
      await tester.tap(find.byTooltip('Save and exit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      openSession(
        tester.element(find.byType(HomePage)),
        s,
        s.current!,
        from: s.upcoming(s.current!).first,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(flight, findsOneWidget);
      await work(tester);
      expect(find.byType(SessionPage, skipOffstage: false), findsOneWidget);
      expect((dealing, dealMotion.value), (null, 0));
      // The deck works as ever.
      await tester.drag(find.byType(Deck), const Offset(240, 0));
      await work(tester);
      await work(tester);
      expect(s.rounds.first.count, 1);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });

    testWidgets('without motion there is no flight either way', (tester) async {
      await launchApp(tester, many(30), still: true);
      await tester.tap(find.text('Start sifting'));
      await decode(tester);
      await tester.pump();
      expect(flight, findsNothing);
      expect(find.byType(HomePage), findsNothing);
      await work(tester);
      await tester.tap(find.byTooltip('Save and exit'));
      await tester.pump();
      await tester.pump();
      expect(flight, findsNothing);
      expect(find.byType(SessionPage), findsNothing);
      expect(dealing, isNull);
      await closeApp(tester);
    });
  });

  group('picking photos', () {
    Rect tile(WidgetTester tester, int i) =>
        tester.getRect(find.byType(MediaTile).at(i));
    Future<Sift> library(
      WidgetTester tester, {
      bool still = false,
      bool haptic = true,
    }) async {
      final s = await launchApp(
        tester,
        many(120),
        still: still,
        prepare: (s) async {
          await s.set('libraryLayout', 'square');
          await s.set('haptic', haptic);
        },
      );
      await tester.tap(navTab(2));
      await work(tester);
      haptics.clear();
      return s;
    }

    testWidgets('ticks once for each photo tapped, before the next frame', (
      tester,
    ) async {
      await library(tester);
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();
      expect(haptics, isEmpty);
      await tester.tap(find.byType(MediaTile).at(4));
      expect(haptics, [tick]);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(MediaTile).at(4));
      expect(haptics, [tick, tick]);
      await tester.pumpAndSettle();
      expect(find.text('0 selected'), findsOneWidget);
      // Everything at once, and nothing at all, are silent.
      await tester.tap(find.text('Select all'));
      await tester.pumpAndSettle();
      expect(find.text('120 selected'), findsOneWidget);
      await tester.tap(find.byTooltip('Cancel'));
      await tester.pumpAndSettle();
      expect(haptics, [tick, tick]);
      await closeApp(tester);
    });

    testWidgets('a drag ticks for its first photo only', (tester) async {
      await library(tester);
      for (int round = 1; round <= 2; round++) {
        final hand = await tester.startGesture(tile(tester, 0).center);
        await tester.pump(const Duration(milliseconds: 600));
        expect(haptics, List.filled(round, tick));
        // On, back over the same ones, and down into the edge that scrolls.
        for (final i in [1, 2, 5, 4, 1, 0, 3, 7]) {
          await hand.moveTo(tile(tester, i).center);
          await tester.pump(frame);
        }
        await hand.moveTo(const Offset(200, 815));
        for (int i = 0; i < 30; i++) {
          await tester.pump(frame);
        }
        expect(listOf(tester, LibraryPage).pixels, greaterThan(20));
        await hand.moveTo(const Offset(200, 400));
        await tester.pump(frame);
        expect(haptics, List.filled(round, tick));
        round == 1 ? await hand.up() : await hand.cancel();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Cancel'));
        listOf(tester, LibraryPage).jumpTo(0);
        await tester.pumpAndSettle();
        expect(haptics, List.filled(round, tick));
      }
      await closeApp(tester);
    });

    testWidgets('the preference silences all of it', (tester) async {
      await library(tester, haptic: false);
      final hand = await tester.startGesture(tile(tester, 0).center);
      await tester.pump(const Duration(milliseconds: 600));
      await hand.moveTo(tile(tester, 4).center);
      await tester.pump();
      await hand.up();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(MediaTile).at(8));
      await tester.pumpAndSettle();
      expect(find.text('6 selected'), findsOneWidget);
      expect(haptics, isEmpty);
      await closeApp(tester);
    });

    testWidgets('each photo answers alone, and settles quickly', (
      tester,
    ) async {
      await library(tester);
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();
      final full = tile(tester, 0).width;
      final others = tester.widget(find.byType(MediaTile).at(1));
      final grid = tester.widget(find.byType(GridView));
      final before = [
        for (int i = 0; i < 6; i++)
          tester.widget(find.byType(AnimatedScale).at(i)),
      ];
      await tester.tap(find.byType(MediaTile).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(tile(tester, 0).width, inExclusiveRange(full * .965, full));
      await tester.pump(const Duration(milliseconds: 120));
      expect(tile(tester, 0).width, closeTo(full * .965, .01));
      expect(tester.widget<PickEdge>(find.byType(PickEdge).first).active, true);
      // Nothing around it was built again.
      expect(tester.widget(find.byType(GridView)), same(grid));
      expect(tester.widget(find.byType(MediaTile).at(1)), same(others));
      int kept = 0;
      for (final e in find.byType(AnimatedScale).evaluate()) {
        if (before.any((w) => identical(w, e.widget))) kept++;
      }
      expect(kept, before.length - 1);
      // Changing its mind part way.
      await tester.tap(find.byType(MediaTile).first);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byType(MediaTile).first);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byType(MediaTile).first);
      await tester.pumpAndSettle();
      expect(tile(tester, 0).width, closeTo(full, .01));
      expect(find.text('0 selected'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });

    testWidgets('without motion it changes in one frame', (tester) async {
      await library(tester, still: true);
      await tester.tap(find.text('Select'));
      await tester.pump();
      await tester.pump();
      final full = tile(tester, 0).width;
      await tester.tap(find.byType(MediaTile).first);
      await tester.pump();
      await tester.pump();
      expect(tile(tester, 0).width, closeTo(full * .965, .01));
      expect(haptics, [tick]);
      await closeApp(tester);
    });

    for (final haptic in [true, false]) {
      testWidgets('review ticks for photos, not for all (haptic: $haptic)', (
        tester,
      ) async {
        final s = await launchApp(
          tester,
          many(12),
          prepare: (s) async {
            await s.set('haptic', haptic);
            await s.decide({for (final m in s.media) m: Decision.trash});
          },
        );
        await tester.tap(find.byTooltip('Review marked items').first);
        await work(tester);
        haptics.clear();
        final ticks = haptic ? [tick] : const <String>[];
        await tester.tap(find.byTooltip('Deselect').first);
        expect(haptics, ticks);
        await tester.pumpAndSettle();
        expect(find.text('Slide to delete 11 photos'), findsOneWidget);
        await tester.tap(find.byTooltip('Select').first);
        expect(haptics, [...ticks, ...ticks]);
        await tester.pumpAndSettle();
        expect(find.text('12 selected'), findsOneWidget);
        await tester.tap(find.byTooltip('Deselect all'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Select all'));
        await tester.pumpAndSettle();
        expect(find.text('12 selected'), findsOneWidget);
        expect(haptics, [...ticks, ...ticks]);
        expect(s.pending, hasLength(12));
        await closeApp(tester);
      });
    }
  });
}
