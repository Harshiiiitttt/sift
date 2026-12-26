import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart';
import 'package:sift/deck.dart';
import 'package:sift/filters.dart';
import 'package:sift/gallery.dart';
import 'package:sift/library.dart';
import 'package:sift/media.dart';
import 'package:sift/session.dart';
import 'package:sift/store.dart';
import 'support.dart';

void main() {
  setUpAll(loadFonts);

  // Four from today, then one a day, with a video now and then.
  List<Media> gallery() => [
    for (int i = 0; i < 4; i++) Pic(i, age: Duration(minutes: i)),
    for (int i = 4; i < 60; i++)
      Pic(
        i,
        age: Duration(days: i - 3, hours: 1),
        video: i % 9 == 0,
        screen: i % 5 == 1,
      ),
  ];

  Future<void> toClean(WidgetTester tester) async {
    await tester.tap(find.text('Clean'));
    await work(tester);
  }

  testWidgets('recent photos count, start, resume and change range', (
    tester,
  ) async {
    final s = await launchApp(
      tester,
      gallery(),
      prepare: (s) async {
        await s.decide({s.media[1]: Decision.keep, s.media[2]: Decision.trash});
      },
    );
    final loads = (s.gallery as Pics).loads;
    await toClean(tester);
    // Two of today's and six days before are left. The ninth is a video.
    final week = s.recent(7);
    expect(week.first.id, '0');
    expect(week.map((m) => m.id), isNot(contains('1')));
    expect(week.map((m) => m.id), isNot(contains('2')));
    expect(find.text('Sift recent photos'), findsOneWidget);
    expect(find.text('Last 7 days'), findsOneWidget);
    expect(find.text('${week.length} items to sift'), findsOneWidget);

    await tester.tap(find.text('Sift recent photos'));
    await work(tester);
    expect(find.byType(SessionPage), findsOneWidget);
    final r = s.rounds.first;
    expect(r.label, 'Recent · Last 7 days');
    expect(r.keys, [for (final m in week) m.key]);
    await tester.drag(find.byType(Deck), const Offset(230, 0));
    await work(tester, 8);
    expect(r.count, 1);
    await tester.binding.handlePopRoute();
    await work(tester);
    expect(find.text('Resume · ${week.length - 1} left'), findsOneWidget);
    // Not listed a second time further down.
    expect(find.text('In progress'), findsNothing);
    await tester.tap(find.text('Sift recent photos'));
    await work(tester);
    expect(s.rounds.length, 1);
    expect(find.textContaining('2 / ${week.length}'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await work(tester);

    await tester.tap(find.text('Last 7 days'));
    await work(tester);
    expect(find.text('Today · 1'), findsOneWidget);
    await tester.tap(find.textContaining('Last 30 days'));
    await work(tester);
    expect(s.prefs['recentDays'], 30);
    expect(find.text('${s.recent(30).length} items to sift'), findsOneWidget);
    // Videos follow their own setting, and the gallery was never read again.
    expect(s.recent(30).any((m) => m.video), true);
    await tester.runAsync(() => s.set('videos', false));
    expect(s.recent(30).any((m) => m.video), false);
    expect((s.gallery as Pics).loads, loads);
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  testWidgets('with nothing recent it says so and offers another range', (
    tester,
  ) async {
    await launchApp(tester, [
      for (int i = 0; i < 8; i++) Pic(i, age: Duration(days: 12 + i)),
    ]);
    await toClean(tester);
    expect(find.text('Nothing new in the last 7 days'), findsOneWidget);
    await tester.tap(find.text('Sift recent photos'));
    await work(tester);
    expect(find.byType(SessionPage), findsNothing);
    expect(find.text('Last 30 days · 8'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('sessions start at 25, and one of 20 keeps its place', (
    tester,
  ) async {
    late Round old;
    final s = await launchApp(
      tester,
      gallery(),
      prepare: (s) async {
        await s.set('limit', 20);
        old = (await s.start('Recent', s.media, 20))!;
        await s.decide({s.media.first: Decision.keep}, round: old);
      },
    );
    expect(s.limit, 25);
    expect((old.keys.length, old.count, old.done), (20, 1, false));
    expect(s.current, old);
    expect(find.text('1 of 20 reviewed · 19 left'), findsOneWidget);
    await toClean(tester);
    expect(find.text('20'), findsNothing);
    for (final size in ['25', '50', '100', 'All']) {
      expect(find.text(size), findsOneWidget);
    }
    expect(sizes.keys, [25, 50, 100, 0]);
    await tester.tap(find.text('50'));
    await work(tester);
    expect(s.limit, 50);
    expect(old.keys.length, 20);
    await closeApp(tester);
  });

  for (final (size, text, theme) in const [
    (Size(390, 844), 1.0, 'dark'),
    (Size(390, 844), 1.0, 'light'),
    (Size(320, 568), 1.0, 'dark'),
    (Size(320, 568), 2.0, 'light'),
  ]) {
    testWidgets('clean shows its words in full at ${size.width}, x$text '
        '($theme)', (tester) async {
      await launchApp(
        tester,
        [
          for (int i = 0; i < 40; i++)
            Pic(
              i,
              age: Duration(days: 40 * i),
              video: i.isOdd,
              size: i.isOdd ? 1640000000 : 4000000,
            ),
        ],
        size: size,
        text: text,
        theme: theme,
        still: true,
      );
      await toClean(tester);
      for (final words in ['Session size', '32.8 GB · 20 videos']) {
        await tester.ensureVisible(find.text(words));
        await tester.pump();
        final box = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text(words),
            matching: find.byType(RichText),
          ),
        );
        expect(box.didExceedMaxLines, isFalse, reason: words);
        // Not squeezed below what it needs either.
        expect(
          box.size.width,
          greaterThanOrEqualTo(box.getMinIntrinsicWidth(double.infinity) - .5),
        );
      }
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Library'));
      await work(tester);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });
  }

  group('library filters', () {
    Finder chip(String label) => find.widgetWithText(LibraryChip, label);
    Set<String> shown(WidgetTester tester) => {
      for (final t in tester.widgetList<MediaTile>(
        find.descendant(
          of: find.byType(LibraryPage),
          matching: find.byType(MediaTile),
        ),
      ))
        t.item.id,
    };
    Future<void> choose(WidgetTester tester, String label) async {
      await tester.ensureVisible(chip(label));
      await tester.pumpAndSettle();
      await tester.tap(chip(label));
      await work(tester);
    }

    test('kinds add up, and subjects narrow each other', () {
      final f = LibraryFilters()
        ..toggle(LibraryFilter.videos)
        ..toggle(LibraryFilter.screenshots)
        ..toggle(LibraryFilter.reviewed)
        ..toggle(LibraryFilter.unreviewed);
      expect(f.on, [
        LibraryFilter.videos,
        LibraryFilter.screenshots,
        LibraryFilter.unreviewed,
      ]);
      f.toggle(LibraryFilter.videos);
      expect(f.has(LibraryFilter.videos), false);
      f.clear();
      expect(f.isEmpty, true);
    });

    for (final still in [false, true]) {
      testWidgets('combine, come off one by one, and clear (still: $still)', (
        tester,
      ) async {
        final s = await launchApp(
          tester,
          gallery(),
          still: still,
          prepare: (s) async {
            await s.favourite([s.media[0], s.media[9], s.media[11]], true);
            await s.decide({
              s.media[0]: Decision.keep,
              s.media[3]: Decision.trash,
            });
          },
        );
        await tester.tap(find.text('Library'));
        await work(tester);
        await choose(tester, 'Favourites');
        expect(shown(tester), {'0', '9', '11'});
        expect(find.text('Clear all').hitTestable(), findsNothing);
        await choose(tester, 'Videos');
        expect(shown(tester), {'9'});
        await choose(tester, 'Screenshots');
        expect(shown(tester), {'9', '11'});
        expect(find.text('Clear all'), findsOneWidget);
        await choose(tester, 'Photos');
        await choose(tester, 'Reviewed');
        expect(shown(tester), {'0'});
        // The other review state takes its place.
        await choose(tester, 'Unreviewed');
        expect(tester.widget<LibraryChip>(chip('Reviewed')).selected, false);
        expect(shown(tester), {'9', '11'});
        // Chosen ones stand together after All, in the order chosen.
        expect(
          [
            for (final e in tester.widgetList<LibraryChip>(
              find.byType(LibraryChip),
            ))
              if (e.selected) e.label,
          ],
          ['Favourites', 'Videos', 'Screenshots', 'Photos', 'Unreviewed'],
        );
        await choose(tester, 'Favourites');
        expect(tester.widget<LibraryChip>(chip('Favourites')).selected, false);
        await tester.ensureVisible(find.text('Clear all'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Clear all'));
        await work(tester);
        expect(tester.widget<LibraryChip>(chip('All')).selected, true);
        expect(shown(tester), containsAll(['0', '1', '2', '3']));

        await choose(tester, 'Pending');
        expect(shown(tester), {'3'});
        expect(s.pending.length, 1);
        expect(s.deleted, 0);
        // Back lets go of the last one, and stays on the page.
        await tester.binding.handlePopRoute();
        await work(tester);
        expect(tester.widget<LibraryChip>(chip('All')).selected, true);
        expect(find.byType(LibraryPage), findsOneWidget);
        expect(tester.takeException(), isNull);
        await closeApp(tester);
      });
    }

    testWidgets('chips glide without a jump, and photos keep their place', (
      tester,
    ) async {
      await launchApp(tester, [
        for (int i = 0; i < 300; i++) Pic(i, video: i % 3 == 0),
      ]);
      await tester.tap(find.text('Library'));
      await work(tester);
      final grid = find.descendant(
        of: find.byType(LibraryPage),
        matching: find.byType(GridView),
      );
      final scroll = tester.widget<GridView>(grid).controller!;
      scroll.jumpTo(4000);
      await tester.pump();
      final top = tester.getRect(grid).top;
      // The photos at the top edge, before and after.
      Set<int> edge() => {
        for (final e
            in find
                .descendant(of: grid, matching: find.byType(MediaTile))
                .evaluate())
          if ((e.renderObject! as RenderBox) case final box
              when box.localToGlobal(Offset.zero).dy <= top + 1 &&
                  box.localToGlobal(Offset(0, box.size.height)).dy > top + 1)
            int.parse((e.widget as MediaTile).item.id),
      };
      final before = edge().first;
      final x = tester.getTopLeft(chip('Videos')).dx;
      await tester.tap(chip('Videos'));
      await tester.pump();
      // Its first frame is drawn where it was.
      expect(tester.getTopLeft(chip('Videos')).dx, closeTo(x, 1));
      double last = x;
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final now = tester.getTopLeft(chip('Videos')).dx;
        expect(now, lessThanOrEqualTo(last + .5));
        last = now;
      }
      await work(tester);
      expect(tester.getTopLeft(chip('Videos')).dx, lessThan(x - 40));
      expect(scroll.offset, greaterThan(0));
      expect(edge().any((i) => (i - before).abs() <= 4), true);
      await tester.tap(chip('Videos'));
      await work(tester);
      expect(edge().any((i) => (i - before).abs() <= 6), true);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });
  });

  testWidgets('the four categories say how far they are', (tester) async {
    final s = await launchApp(tester, gallery().take(20).toList());
    await toClean(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('None found'), findsNothing);
    expect(find.textContaining('Scanning…'), findsNWidgets(4));
    await tester.runAsync(() async {
      s.discovery.suspendWarmup = false;
      s.discovery.wake();
      for (int i = 0; i < 1500 && s.discovery.running; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await work(tester);
    expect(find.textContaining('Scanning…'), findsNothing);
    // Every photo here is the same picture, and the videos cannot be read.
    expect(find.textContaining('1 lookalike set'), findsOneWidget);
    expect(find.text('3 items'), findsOneWidget);
    expect(s.pending, isEmpty);
    expect(s.deleted, 0);
    await closeApp(tester);
  });
}
