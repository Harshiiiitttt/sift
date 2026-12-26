import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sift/achievements.dart';
import 'package:sift/badges.dart';
import 'package:sift/design.dart';
import 'package:sift/gallery.dart';
import 'package:sift/review.dart';
import 'package:sift/statistics.dart';
import 'package:sift/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'support.dart';

// Removes what it is told to, up to [allow] items.
class Bin extends Pics {
  Bin(super.items);
  int allow = 1 << 30;
  bool fails = false;
  @override
  Future<Set<String>> remove(List<Media> requested) async {
    if (fails) throw const FileSystemException('refused');
    final keys = {for (final m in requested.take(allow)) m.key};
    items = [
      for (final m in items)
        if (!keys.contains(m.key)) m,
    ];
    return keys;
  }
}

void main() {
  setUpAll(loadFonts);

  Future<(Sift, Bin)> open(List<int> sizes, {String? path}) async {
    final bin = Bin([
      for (final (i, size) in sizes.indexed) Pic(i, size: size),
    ]);
    final s = await Sift.open(
      factory: databaseFactoryFfi,
      gallery: bin,
      path: path,
    );
    await s.refresh();
    await s.decide({for (final m in s.media) m: Decision.trash});
    return (s, bin);
  }

  Future<void> delete(Sift s, int id) =>
      s.deleteSelected({s.pending.firstWhere((m) => m.id == '$id').key});

  test('six achievements, one for each milestone', () {
    expect(achievements.map((a) => a.size), milestones);
    expect(achievements.map((a) => a.name).toSet().length, 6);
    for (final a in achievements) {
      expect(a.play, inInclusiveRange(800, 1500));
      expect(achievement(a.size), a);
    }
  });

  test('each is earned at its exact size and not a byte before', () async {
    int total = 0;
    final sizes = <int>[];
    for (final m in milestones) {
      sizes.addAll([m - 1 - total, 1]);
      total = m;
    }
    final (s, _) = await open(sizes);
    for (final (i, m) in milestones.indexed) {
      await delete(s, i * 2);
      expect(s.recovered, m - 1);
      expect(s.unlocked, isEmpty);
      expect(s.earned(m), false);
      expect(s.nextMilestone, m);
      await delete(s, i * 2 + 1);
      expect(s.unlocked, [m]);
      expect(s.reached, m);
      expect(s.earnedCount, i + 1);
    }
    expect(s.nextMilestone, isNull);
    await s.db.close();
  });

  test('one deletion can earn several, and shows each only once', () async {
    final (s, _) = await open([1200000000, 5000000]);
    await delete(s, 0);
    expect(s.unlocked, [100000000, 500000000, 1000000000]);
    expect(s.newBadges, s.unlocked);
    await s.celebrated(s.unlocked);
    expect(s.newBadges, isEmpty);
    await delete(s, 1);
    expect(s.unlocked, isEmpty);
    expect(s.newBadges, isEmpty);
    await s.db.close();
  });

  test('pending, cancelled and failed deletions earn nothing', () async {
    final (s, bin) = await open([900000000, 900000000]);
    expect(s.earnedCount, 0);
    bin.allow = 0;
    int answers = 0;
    await s.deleteSelected({
      for (final m in s.pending) m.key,
    }, onSettled: () => answers++);
    expect((s.recovered, s.earnedCount, s.unlocked.length), (0, 0, 0));
    bin.fails = true;
    await s.deleteSelected({
      for (final m in s.pending) m.key,
    }, onSettled: () => answers++);
    expect((s.recovered, s.earnedCount, s.unlocked.length), (0, 0, 0));
    expect(answers, 2);
    // Only the part that was removed counts.
    bin
      ..fails = false
      ..allow = 1;
    await s.deleteSelected({for (final m in s.pending) m.key});
    expect(s.unlocked, [100000000, 500000000]);
    expect(s.pending.length, 1);
    await s.db.close();
  });

  test('earned dates and celebrations survive a restart', () async {
    final dir = await Directory.systemTemp.createTemp('sift-awards');
    final path = '${dir.path}/sift.db';
    final started = DateTime.now();
    var (s, _) = await open([150000000], path: path);
    await delete(s, 0);
    await s.celebrated(s.newBadges);
    final when = s.earnedOn(100000000)!;
    expect(when.isBefore(started), false);
    await s.db.close();
    s = await Sift.open(factory: databaseFactoryFfi, path: path);
    expect(s.earned(100000000), true);
    expect(s.earnedOn(100000000), when);
    expect(s.newBadges, isEmpty);
    await s.reset();
    expect((s.earnedCount, s.earnedOn(100000000)), (0, null));
    await s.db.close();
    await dir.delete(recursive: true);
  });

  test(
    'an earlier version keeps what it earned, with no invented date',
    () async {
      final dir = await Directory.systemTemp.createTemp('sift-awards');
      final path = '${dir.path}/sift.db';
      var s = await Sift.open(factory: databaseFactoryFfi, path: path);
      for (final (i, (size, day)) in const [
        (60000000, '2026-03-02'),
        (70000000, '2026-04-09'),
        (2400000000, null),
      ].indexed) {
        await s.db.insert('removals', {
          'media': 'old-$i',
          'bytes': size,
          'day': day,
        });
      }
      await s.set('milestone', 1000000000);
      await s.set('badges', [100000000, 500000000, 1000000000]);
      await s.db.close();

      s = await Sift.open(factory: databaseFactoryFfi, path: path);
      expect(s.earnedCount, 4);
      // Rows without a day come first, so everything passed on that one.
      expect(s.earnedOn(1000000000), isNull);
      // Never offered before, so it is still to be shown.
      expect(s.newBadges, [2000000000]);
      await s.db.delete('removals', where: "media='old-2'");
      await s.db.delete('prefs', where: "name='achievements'");
      await s.db.close();

      s = await Sift.open(factory: databaseFactoryFfi, path: path);
      // The day the recorded total passed it.
      expect(s.earnedOn(100000000), DateTime(2026, 4, 9));
      await s.db.close();
      await dir.delete(recursive: true);
    },
  );

  for (final still in [false, true]) {
    testWidgets('a medal opens, tilts and plays again (still: $still)', (
      tester,
    ) async {
      await launchApp(
        tester,
        [for (int i = 0; i < 12; i++) Pic(i)],
        still: still,
        prepare: (s) async {
          s.recovered = 240000000;
          await s.celebrated([100000000]);
        },
      );
      await tester.tap(find.byTooltip('Statistics'));
      await work(tester);
      await tester.tap(find.byTooltip('Achievements'));
      await work(tester);
      expect(find.text('1 / 6'), findsOneWidget);
      expect(find.text('Next: Space Maker'), findsOneWidget);
      expect(find.text('260 MB to go'), findsWidgets);
      await tester.tap(find.text('First Sweep'));
      await work(tester);
      expect(find.byType(AwardPage), findsOneWidget);
      expect(find.text('Earned before dates were kept'), findsOneWidget);
      Offset lean() => tester.widget<Tilted>(find.byType(Tilted)).tilt.value;
      final hand = await tester.startGesture(
        tester.getCenter(find.byType(Tilted)),
      );
      await hand.moveBy(const Offset(40, 0));
      await hand.moveBy(const Offset(60, -30));
      await tester.pump();
      expect(lean().dx, greaterThan(.3));
      await hand.up();
      await tester.pumpAndSettle();
      expect(lean().distance, closeTo(0, .001));
      final again = find.text('Replay animation');
      expect(again, still ? findsNothing : findsOneWidget);
      if (!still) {
        await tester.tap(again);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.hasRunningAnimations, true);
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });
  }

  testWidgets('several unlocks run in turn and a tap skips to the end', (
    tester,
  ) async {
    Widget page(List<Achievement> awards, {bool still = false}) => MaterialApp(
      theme: InkSet.dark.theme(),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: UnlockPage(awards, key: UniqueKey()),
      ),
    );
    await tester.pumpWidget(page(achievements.take(3).toList()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('First Sweep'), findsOneWidget);
    expect(find.text('Continue').hitTestable(), findsNothing);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Space Maker'), findsOneWidget);
    await tester.tapAt(const Offset(200, 100));
    await tester.pumpAndSettle();
    expect(find.text('Gallery Guardian'), findsOneWidget);
    expect(find.text('Continue').hitTestable(), findsOneWidget);
    await tester.pumpWidget(page([achievements.last], still: true));
    await tester.pump();
    await tester.pump();
    expect(find.text('Sift Legend'), findsOneWidget);
    expect(find.text('Continue').hitTestable(), findsOneWidget);
    // Nothing of its own is left to play. Only the button's ink may settle.
    expect(tester.widget<Medal>(find.byType(Medal)).play!.value, 1);
    final frames = await tester.pumpAndSettle();
    expect(frames, lessThan(10));
  });

  for (final (theme, size, text) in const [
    ('dark', Size(320, 568), 2.0),
    ('light', Size(320, 568), 1.0),
    ('light', Size(480, 1040), 1.3),
  ]) {
    testWidgets('empty screens hold together ($theme, $size, x$text)', (
      tester,
    ) async {
      await launchApp(tester, [], theme: theme, size: size, text: text);
      await tester.tap(find.byTooltip('Statistics'));
      await work(tester);
      expect(find.byType(StatsPage), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
      expect(find.text('Your gallery is empty'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Your first session will appear here.'),
        120,
        scrollable: find
            .descendant(
              of: find.byType(StatsPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('View all'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Achievements'));
      await work(tester);
      expect(find.text('0 / 6'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Next: First Sweep'));
      await work(tester);
      expect(find.text('100 MB to go'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pageBack();
      await work(tester);
      await tester.pageBack();
      await work(tester);
      await tester.pageBack();
      await work(tester);
      GoRouter.of(
        tester.element(find.byTooltip('Statistics')),
      ).push('/pending');
      await work(tester);
      expect(find.byType(PendingPage), findsOneWidget);
      expect(find.text('Nothing marked'), findsOneWidget);
      expect(find.byType(DeleteSlider), findsNothing);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });
  }

  testWidgets('every session is listed, and each one opens', (tester) async {
    await launchApp(
      tester,
      [for (int i = 0; i < 30; i++) Pic(i)],
      prepare: (s) async {
        for (final name in ['One', 'Two']) {
          final r = (await s.start(name, s.media, 5))!;
          await s.decide({s.upcoming(r).first: Decision.keep}, round: r);
          await s.finish(r, 134);
        }
      },
    );
    await tester.tap(find.byTooltip('Statistics'));
    await work(tester);
    await tester.scrollUntilVisible(
      find.text('2m 14s'),
      120,
      scrollable: find
          .descendant(
            of: find.byType(StatsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Two'), findsOneWidget);
    expect(find.text('Today  ·  1 reviewed'), findsOneWidget);
    await tester.tap(find.text('View all'));
    await work(tester);
    expect(find.byType(SessionRow), findsNWidgets(2));
    await tester.tap(find.text('One'));
    await work(tester);
    expect(find.text('1 reviewed', findRichText: true), findsNothing);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });
}
