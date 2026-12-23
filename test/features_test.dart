import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sift/browse.dart';
import 'package:sift/deck.dart';
import 'package:sift/design.dart';
import 'package:sift/discovery.dart';
import 'package:sift/effects.dart';
import 'package:sift/gallery.dart';
import 'package:sift/history.dart';
import 'package:sift/library.dart';
import 'package:sift/media.dart';
import 'package:sift/session.dart';
import 'package:sift/smart.dart' show SmartPage, visibleMatches;
import 'package:sift/store.dart';
import 'package:sift/totals.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class Item extends Media {
  Item(String id, {DateTime? date, int size = 1000000, bool video = false})
    : super(
        AssetEntity(
          id: id,
          typeInt: video ? 2 : 1,
          width: 900,
          height: 1100,
          duration: video ? 42 : 0,
          title: 'Item $id',
          createDateSecond:
              (date ?? DateTime(2025, 11, 5)).millisecondsSinceEpoch ~/ 1000,
        ),
        size,
      );
  @override
  Future<Uint8List?> thumbnail(int side) async =>
      File('assets/coast.jpg').readAsBytesSync();
  @override
  Future<File?> file({bool original = false}) async => null;
}

class Albums extends Gallery {
  Albums(this.items);
  List<Media> items;
  final folder = AssetPathEntity(id: 'family', name: 'Family');
  Set<String> inside = {};
  bool broken = false;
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
  Future<List<AssetPathEntity>> folders() async =>
      broken ? throw StateError('offline') : [folder];
  @override
  Future<Set<String>> album(AssetPathEntity path) async => {
    for (final m in items)
      if (inside.contains(m.id)) m.key,
  };
  @override
  Future<Set<String>> remove(List<Media> requested) async {
    final keys = requested.map((m) => m.key).toSet();
    items = items.where((m) => !keys.contains(m.key)).toList();
    return keys;
  }
}

void main() {
  sqfliteFfiInit();
  Future<Sift> open(Gallery gallery, [String? path]) async {
    final s = await Sift.open(
      factory: databaseFactoryFfi,
      gallery: gallery,
      path: path,
    );
    await s.refresh();
    return s;
  }

  test('sensitivity scales the distance and the flick', () {
    Decision? swipe(double dx, String level, {double speed = 0}) => direction(
      Offset(dx, 0),
      Offset(speed, 0),
      300,
      false,
      sensitivities[level]!,
    );
    expect(swipe(70, 'sensitive'), Decision.keep);
    expect(swipe(70, 'balanced'), isNull);
    expect(swipe(90, 'balanced'), Decision.keep);
    expect(swipe(90, 'relaxed'), isNull);
    expect(swipe(-110, 'relaxed'), Decision.trash);
    expect(swipe(30, 'sensitive', speed: 700), Decision.keep);
    expect(swipe(30, 'balanced', speed: 700), isNull);
  });

  test('on this day keeps unreviewed photos from earlier years only', () async {
    final now = DateTime(2025, 6, 15, 9);
    final items = [
      Item('today', date: DateTime(2025, 6, 15, 8)),
      Item('a', date: DateTime(2024, 6, 15)),
      Item('b', date: DateTime(2021, 6, 15, 23, 59)),
      Item('near', date: DateTime(2024, 6, 16)),
      Item('month', date: DateTime(2024, 5, 15)),
      Item('clip', date: DateTime(2023, 6, 15), video: true),
    ];
    final s = await open(Albums(items));
    List<String> ids() => s.memoriesOn(now).map((m) => m.id).toList();
    expect(ids(), ['a', 'b']);
    await s.decide({items[1]: Decision.keep});
    expect(ids(), ['b']);
    expect(s.memoriesOn(now.add(const Duration(days: 1))).single.id, 'near');
    await s.db.close();
  });

  test('protected albums stay out of cleanup and survive a restart', () async {
    final dir = await Directory.systemTemp.createTemp('sift_shield');
    final items = [for (int i = 0; i < 4; i++) Item('$i', size: 60000000)];
    final gallery = Albums(items)..inside = {'0', '1'};
    final path = '${dir.path}/test.db';
    var s = await open(gallery, path);
    final before = (await s.start('Recent', s.media, 0))!;
    expect(before.keys.length, 4);
    await s.protect(gallery.folder, true);

    void check() {
      expect(s.media.length, 4);
      expect(s.shielded, 2);
      expect(s.isProtected(items[0]), true);
      for (final list in [s.images, s.large, s.months.values.single]) {
        expect(list.map((m) => m.id), ['2', '3']);
      }
      expect(visibleMatches(s, items).map((m) => m.id), ['2', '3']);
      expect(s.upcoming(s.unfinished.last).map((m) => m.id), ['2', '3']);
    }

    check();
    expect((await s.start('Random', s.media, 0))!.keys.length, 2);
    expect(await s.start('Mine', items.take(2), 0), isNull);
    // An explicit choice in the library still counts once.
    await s.decide({items[0]: Decision.keep});
    expect(s.reviewed, 1);
    expect(s.reviewedIn(s.images), 0);
    await s.db.close();

    // The saved members hold even when albums cannot be read.
    gallery.broken = true;
    s = await open(gallery, path);
    check();
    gallery
      ..broken = false
      ..inside = {'0', '1', '2'};
    await s.refresh();
    expect(s.shielded, 3);
    await s.protect(gallery.folder, false);
    expect(s.shielded, 0);
    expect(s.images.length, 4);
    await s.db.close();
    await dir.delete(recursive: true);
  });

  test(
    'a milestone is reported once, by the deletion that passes it',
    () async {
      expect(milestoneFor(99999999), 0);
      expect(milestoneFor(100000000), 100000000);
      expect(milestoneFor(90000000000), 25000000000);
      expect(milestones.map(milestoneLabel), [
        '100 MB',
        '500 MB',
        '1 GB',
        '5 GB',
        '10 GB',
        '25 GB',
      ]);
      final items = [for (int i = 0; i < 4; i++) Item('$i', size: 60000000)];
      final s = await open(Albums(items));
      await s.decide({for (final m in items) m: Decision.trash});
      Future<int> delete(int i) async {
        await s.deleteSelected({items[i].key});
        return s.reached;
      }

      expect(await delete(0), 0);
      expect(await delete(1), 100000000);
      expect(s.prefs['milestone'], 100000000);
      expect(await delete(2), 0);
      expect(s.milestone, 100000000);
      await s.reset();
      expect(s.milestone, 0);
      expect(await s.db.query('prefs', where: "name='milestone'"), isEmpty);
      await s.db.close();
    },
  );

  group('screens', () {
    setUpAll(() async {
      final font = FontLoader('Inter')
        ..addFont(rootBundle.load('assets/Inter.ttf'));
      await font.load();
    });
    Future<Sift> load(WidgetTester tester, List<Media> items) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      return (await tester.runAsync(() => open(Albums(items))))!;
    }

    Future<void> show(
      WidgetTester tester,
      Sift s,
      Widget home, {
      bool still = false,
    }) => tester.pumpWidget(
      ProviderScope(
        overrides: [siftProvider.overrideWith((ref) => s)],
        child: MaterialApp(
          theme: InkSet.dark.theme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    Future<void> work(WidgetTester tester, {bool settle = true}) async {
      for (int i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      if (settle) await tester.pumpAndSettle();
    }

    Future<void> close(WidgetTester tester, Sift s) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(s.db.close);
    }

    for (final still in [false, true]) {
      testWidgets('focus mode clears the session and enlarges the photo '
          '(still: $still)', (tester) async {
        final s = await load(tester, [for (int i = 0; i < 4; i++) Item('$i')]);
        final r = (await tester.runAsync(() => s.start('Recent', s.media, 0)))!;
        await show(tester, s, SessionPage(r), still: still);
        await work(tester);
        final card = find.byKey(ValueKey(s.media.first.key)).first;
        final before = tester.getSize(card);
        expect(find.textContaining('estimated savings'), findsOneWidget);
        expect(find.text('Tap photo to zoom'), findsOneWidget);
        await tester.tap(find.byTooltip('Focus mode'));
        if (still) {
          await tester.pump();
          await tester.pump();
        } else {
          await tester.pumpAndSettle();
        }
        expect(find.textContaining('estimated savings'), findsNothing);
        expect(find.text('Tap photo to zoom'), findsNothing);
        expect(find.byTooltip('Undo').hitTestable(), findsNothing);
        expect(find.byTooltip('Keep').hitTestable(), findsOneWidget);
        expect(tester.getSize(card).width, greaterThan(before.width));
        expect(
          tester.getCenter(find.byTooltip('Mark for deletion')).dx +
              tester.getCenter(find.byTooltip('Keep')).dx,
          closeTo(390, 2),
        );
        await tester.tap(find.byTooltip('Focus mode'));
        await tester.pumpAndSettle();
        expect(tester.getSize(card), before);
        expect(tester.takeException(), isNull);
        await close(tester, s);
      });
    }

    testWidgets('quick clean labels match in size on narrow phones', (
      tester,
    ) async {
      final s = await load(tester, [Item('a')]);
      for (final width in [320.0, 360.0, 412.0]) {
        tester.view.physicalSize = Size(width, 800);
        await show(tester, s, const Scaffold(body: HomePage()));
        await tester.pump(const Duration(milliseconds: 500));
        final heights = {
          for (final name in ['Random', 'Screenshots', 'Duplicates'])
            tester.getRect(find.text(name)).height.toStringAsFixed(1),
        };
        expect(heights.length, 1);
        if (width >= 360) {
          expect(
            tester.widget<Text>(find.text('Screenshots')).style!.fontSize,
            greaterThan(13),
          );
        }
      }
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('session progress follows a drag and springs back', (
      tester,
    ) async {
      final s = await load(tester, [for (int i = 0; i < 4; i++) Item('$i')]);
      final r = (await tester.runAsync(() => s.start('Recent', s.media, 0)))!;
      await show(tester, s, SessionPage(r));
      await work(tester);
      double bar() => tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value!;
      expect(bar(), 0);
      final g = await tester.startGesture(tester.getCenter(find.byType(Deck)));
      await g.moveBy(const Offset(30, 0));
      await g.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(bar(), inExclusiveRange(.05, .25));
      await g.up();
      await tester.pumpAndSettle();
      expect(bar(), 0);
      await tester.tap(find.byTooltip('Keep'));
      await tester.pump(const Duration(milliseconds: 400));
      await work(tester);
      expect(bar(), .25);
      expect(r.count, 1);
      await tester.tap(find.byTooltip('Undo'));
      await work(tester);
      expect(bar(), 0);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('an unplayable video keeps its thumbnail and badge', (
      tester,
    ) async {
      final s = await load(tester, [Item('v', video: true), Item('p')]);
      final r = (await tester.runAsync(() => s.start('Recent', s.media, 0)))!;
      await show(tester, s, SessionPage(r));
      await work(tester);
      expect(find.byType(InlineVideoCard), findsOneWidget);
      expect(find.text('0:42'), findsOneWidget);
      expect(find.text('Tap to play video'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('library shows its count and scrubs by date', (tester) async {
      final s = await load(tester, [
        for (int i = 0; i < 1200; i++)
          Item('$i', date: DateTime(2025, 11, 28).subtract(Duration(days: i))),
      ]);
      await show(tester, s, const Scaffold(body: LibraryPage()));
      await tester.pump();
      expect(find.text('1,200 items'), findsOneWidget);
      expect(find.text('Hold and drag to select'), findsOneWidget);
      final thumb = find.byKey(const ValueKey('scrubber'));
      expect(thumb.hitTestable(), findsNothing);
      await tester.drag(find.byType(GridView), const Offset(0, -200));
      await tester.pump(const Duration(milliseconds: 300));
      expect(thumb.hitTestable(), findsOneWidget);
      final offset = tester.widget<GridView>(find.byType(GridView)).controller!;
      final g = await tester.startGesture(tester.getCenter(thumb));
      await g.moveBy(const Offset(0, 30));
      await g.moveBy(const Offset(0, 200));
      await tester.pump(const Duration(milliseconds: 300));
      final max = offset.position.maxScrollExtent;
      expect(offset.offset, inExclusiveRange(max * .3, max * .7));
      // The thumb stays under the finger, and the pill names that month.
      expect(find.textContaining(RegExp(r'^\w+ 202[34]$')), findsWidgets);
      await g.moveBy(const Offset(0, 900));
      await tester.pump();
      expect(offset.offset, max);
      await g.up();
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(thumb.hitTestable(), findsNothing);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('duplicate extras are marked in one tap, originals are not', (
      tester,
    ) async {
      final items = <Media>[
        for (int i = 0; i < 5; i++)
          Item('$i', date: DateTime(2020, 1, 1 + i), size: 8400000),
      ];
      final s = await load(tester, items);
      await tester.runAsync(() => s.favourite([items[4]], true));
      s.discovery.groups[SmartMode.duplicates]!.addAll({
        'x': items.sublist(0, 3),
        'y': items.sublist(3),
      });
      // Its progress bar runs until the scan ends, so frames never settle.
      await show(tester, s, const SmartPage(SmartMode.duplicates));
      await work(tester, settle: false);
      expect(find.text('Set 1 · 3 identical'), findsOneWidget);
      expect(find.text('Original'), findsNWidgets(2));
      await tester.tap(find.text('Mark 2 extras'));
      await work(tester, settle: false);
      expect(s.pending.map((m) => m.id), ['1', '2']);
      expect(s.deleted, 0);
      expect(find.text('Set 1 · 2 identical'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('pick-${items[3].key}')));
      await work(tester, settle: false);
      expect(find.text('Selected'), findsOneWidget);
      await tester.tap(find.text('Clear'));
      await work(tester, settle: false);
      await tester.tap(find.text('Mark all extra copies'));
      await work(tester, settle: false);
      // The favourite is the original of the second set.
      expect(s.pending.map((m) => m.id), ['1', '2', '3']);
      expect(find.text('Review marked (3)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('a past session lists its choices and can restore one', (
      tester,
    ) async {
      final s = await load(tester, [for (int i = 0; i < 3; i++) Item('$i')]);
      final r = (await tester.runAsync(() async {
        final r = (await s.start('Recent', s.media, 0))!;
        await s.decide({s.media[0]: Decision.trash}, round: r);
        await s.decide({s.media[1]: Decision.keep}, round: r);
        await s.decide({s.media[2]: Decision.star}, round: r);
        await s.finish(r, 9);
        return r;
      }))!;
      await show(tester, s, const StatsPage());
      await tester.scrollUntilVisible(find.text('Recent'), 200);
      await tester.tap(find.text('Recent'));
      await work(tester);
      expect(find.byType(SessionHistory), findsOneWidget);
      expect(find.byType(MediaTile), findsNWidgets(3));
      await tester.tap(find.text('Marked'));
      await tester.pumpAndSettle();
      expect(find.byType(MediaTile), findsOneWidget);
      await tester.tap(find.byTooltip('Restore to kept'));
      await work(tester);
      expect(s.states[s.media[0].key], Decision.keep);
      expect(find.textContaining('Marked, now kept'), findsOneWidget);
      expect(r.count, 3);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('on this day appears only when there is something to show', (
      tester,
    ) async {
      final now = DateTime.now();
      final items = [
        for (final y in [2, 4])
          Item('$y', date: DateTime(now.year - y, now.month, now.day)),
        Item('other', date: now.subtract(const Duration(days: 40))),
      ];
      final s = await load(tester, items);
      await show(tester, s, Scaffold(body: OnThisDayCard(s)));
      expect(find.text('On this day'), findsOneWidget);
      expect(
        find.text('2 memories · ${now.year - 4}–${now.year - 2}'),
        findsOneWidget,
      );
      await tester.runAsync(
        () => s.decide({for (final m in items) m: Decision.keep}),
      );
      await show(tester, s, Scaffold(body: OnThisDayCard(s, top: 1)));
      expect(find.text('On this day'), findsNothing);
      await close(tester, s);
    });

    testWidgets('deletion result shows before, after and the milestone', (
      tester,
    ) async {
      final list = [Item('a', size: 100000000)];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DeletionStatus(
              list,
              MediaTotals(list),
              true,
              null,
              () {},
              before: 400000000,
              milestone: 100000000,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('400 MB'), findsOneWidget);
      expect(find.text('300 MB'), findsOneWidget);
      expect(find.text('Milestone reached · 100 MB freed'), findsOneWidget);
      await tester.pumpWidget(
        const MaterialApp(home: BeforeAfter(2007000000, 1984000000)),
      );
      await tester.pumpAndSettle();
      expect(find.text('2.01 GB'), findsOneWidget);
      expect(find.text('1.98 GB'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
