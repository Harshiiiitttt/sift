import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sift/badges.dart';
import 'package:sift/browse.dart';
import 'package:sift/deck.dart';
import 'package:sift/discovery.dart';
import 'package:sift/gallery.dart';
import 'package:sift/main.dart';
import 'package:sift/navigation.dart';
import 'package:sift/refresh.dart';
import 'package:sift/session.dart';
import 'package:sift/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final photo = File('assets/coast.jpg').readAsBytesSync();

class Item extends Media {
  Item(int i, {int size = 7100000})
    : super(
        AssetEntity(
          id: '$i',
          typeInt: 1,
          width: 900,
          height: 1100,
          title: 'Item $i',
          createDateSecond:
              DateTime.now()
                  .subtract(Duration(days: 40 + i))
                  .millisecondsSinceEpoch ~/
              1000,
        ),
        size + i,
      );
  @override
  Future<Uint8List?> thumbnail(int side) async => photo;
  @override
  Future<File?> file({bool original = false}) async => File('assets/coast.jpg');
}

// Hands over its first items at once, and the rest when told to.
class Shelf extends Gallery {
  Shelf(this.items, {this.first});
  final List<Media> items;
  final int? first;
  Completer<void>? gate;
  int loads = 0;
  @override
  Future<GalleryResult> load({
    bool ask = false,
    void Function(List<Media>)? firstPage,
  }) async {
    loads++;
    onPermission?.call(PermissionState.authorized);
    if (first != null) onPage?.call(items.take(first!).toList());
    if (gate != null) await gate!.future;
    if (first != null) onPage?.call(items.skip(first!).toList());
    return (
      permission: PermissionState.authorized,
      media: items,
      albums: <AssetPathEntity>[],
    );
  }

  @override
  Future<Set<String>> remove(List<Media> requested) async => {
    for (final m in requested) m.key,
  };
}

const tick = 'HapticFeedbackType.selectionClick';

void main() {
  final haptics = <String>[];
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

  // Writes .tools/polish-<name>.png with --dart-define=SIFT_PREVIEW=true.
  Future<void> capture(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('SIFT_PREVIEW')) return;
    await tester.runAsync(() async {
      final box =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '.tools/polish-$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> work(WidgetTester tester, {bool settle = true}) async {
    for (int i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (settle) await tester.pumpAndSettle();
  }

  Future<Sift> launch(
    WidgetTester tester, {
    int count = 30,
    bool still = false,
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
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = (await tester.runAsync(() async {
      final s = await Sift.open(
        factory: databaseFactoryFfi,
        gallery: Shelf([for (int i = 0; i < count; i++) Item(i)]),
      );
      await s.set('onboarded', true);
      if (still) await s.set('motion', true);
      await s.refresh();
      await prepare?.call(s);
      return s;
    }))!;
    // Scans have tests of their own.
    s.discovery.suspendWarmup = true;
    addTearDown(s.db.close);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: ProviderScope(
          overrides: [siftProvider.overrideWith((ref) => s)],
          child: const App(),
        ),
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
  double pill(WidgetTester tester) =>
      tester.getCenter(find.byKey(const ValueKey('pill'))).dx;

  TabMotion motion(WidgetTester tester) => tester
      .widget<TabPages>(find.byType(TabPages, skipOffstage: false))
      .motion;
  Finder navTab(int index) => find.byKey(ValueKey('tab-$index'));

  testWidgets(
    'rapid taps redirect from the visible position and tick at once',
    (tester) async {
      await launch(tester);
      int ticks = 0;
      for (final target in [2, 1, 2]) {
        final before = pill(tester);
        final indicator = find.byKey(const ValueKey('pill'));
        final width = tester.getSize(indicator).width;
        final goal = tester.getCenter(navTab(target)).dx;
        await tester.tap(navTab(target));
        await tester.pump();
        await tester.pump();
        expect(pill(tester), closeTo(before, .01));
        expect(tester.getSize(indicator).width, closeTo(width, .01));
        await tester.pump(const Duration(milliseconds: 90));
        expect(
          pill(tester),
          inExclusiveRange(
            before < goal ? before : goal,
            before < goal ? goal : before,
          ),
        );
        // Each accepted change ticks at once, long before the pill arrives.
        expect(haptics, List.filled(++ticks, tick));
      }
      await tester.pumpAndSettle();
      expect(tab(tester), 2);
      expect(pill(tester), closeTo(tester.getCenter(navTab(2)).dx, .01));
      await tester.tap(navTab(2));
      await tester.pumpAndSettle();
      expect(haptics, List.filled(3, tick));
      await close(tester);
    },
  );

  testWidgets('a tap takes over a held swipe without a stale release', (
    tester,
  ) async {
    await launch(tester);
    final hand = await tester.startGesture(const Offset(350, 420));
    await hand.moveBy(const Offset(-30, 0));
    await hand.moveBy(const Offset(-135, 0));
    await tester.pump();
    final before = pill(tester);
    expect(motion(tester).dragging, isTrue);
    await tester.tap(navTab(2));
    await tester.pump();
    await tester.pump();
    expect(pill(tester), closeTo(before, .01));
    await tester.pump(const Duration(milliseconds: 48));
    expect(pill(tester), greaterThan(before));
    await hand.up();
    await tester.pumpAndSettle();
    expect(tab(tester), 2);
    expect(pill(tester), closeTo(tester.getCenter(navTab(2)).dx, .01));
    expect(haptics, ['HapticFeedbackType.selectionClick']);
    await close(tester);
  });

  testWidgets(
    'pages and pill stay together through interrupted and cancelled gestures',
    (tester) async {
      await launch(tester);
      final home = pill(tester);
      final stride = tester.getCenter(navTab(1)).dx - home;
      void inSync() {
        final page = tester.getRect(find.byType(HomePage));
        expect(
          (pill(tester) - home) / stride,
          closeTo(-page.left / page.width, .001),
        );
      }

      final hand = await tester.startGesture(const Offset(350, 420));
      await hand.moveBy(const Offset(-30, 0));
      await hand.moveBy(const Offset(-220, 0));
      await tester.pump();
      inSync();
      expect(pill(tester), greaterThan(home + stride / 2));
      await hand.cancel();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      inSync();
      final returning = pill(tester);
      await tester.tap(navTab(1));
      await tester.pump();
      await tester.pump();
      expect(pill(tester), closeTo(returning, .01));
      await tester.pump(const Duration(milliseconds: 80));
      inSync();
      expect(pill(tester), greaterThan(returning));
      expect(haptics, [tick]);
      await tester.pumpAndSettle();
      expect(tab(tester), 1);
      expect(haptics, ['HapticFeedbackType.selectionClick']);
      haptics.clear();
      final reverse = await tester.startGesture(const Offset(60, 420));
      await reverse.moveBy(const Offset(30, 0));
      await reverse.moveBy(const Offset(220, 0));
      await tester.pump();
      inSync();
      await reverse.cancel();
      await tester.pumpAndSettle();
      expect(tab(tester), 1);
      expect(pill(tester), closeTo(home + stride, .01));
      expect(haptics, isEmpty);
      await close(tester);
    },
  );

  testWidgets('reduced motion and muted haptics apply to taps and swipes', (
    tester,
  ) async {
    await launch(
      tester,
      still: true,
      prepare: (s) async {
        await s.set('haptic', false);
      },
    );
    await tester.tap(navTab(1));
    await tester.pump();
    await tester.pump();
    expect(pill(tester), closeTo(tester.getCenter(navTab(1)).dx, .01));
    await tester.fling(find.byType(CleanPage), const Offset(180, 0), 1100);
    await tester.pumpAndSettle();
    expect(tab(tester), 0);
    expect(haptics, isEmpty);
    await close(tester);
  });

  testWidgets('pill travels directly on every frame of a tab change', (
    tester,
  ) async {
    await launch(tester);
    for (final target in [1, 0, 2, 1, 2, 0]) {
      final goal = tester.getCenter(navTab(target)).dx;
      final frames = [pill(tester)];
      await tester.tap(navTab(target));
      await tester.pump();
      for (int frame = 0; frame < 42; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        frames.add(pill(tester));
      }
      final direction = (goal - frames.first).sign;
      for (int i = 1; i < frames.length; i++) {
        expect(
          (frames[i] - frames[i - 1]) * direction,
          greaterThanOrEqualTo(-.01),
          reason: 'reverse at frame $i toward $target ($goal): $frames',
        );
      }
      expect(frames.last, closeTo(goal, .01));
      expect(tab(tester), target);
    }
    await close(tester);
  });

  testWidgets('a sideways drag moves between the tabs', (tester) async {
    await launch(tester);
    final home = pill(tester);
    expect(find.byType(CleanPage), findsNothing);
    var hand = await tester.startGesture(const Offset(300, 420));
    for (int i = 0; i < 5; i++) {
      await hand.moveBy(const Offset(-20, 0));
      await tester.pump(const Duration(milliseconds: 40));
    }
    // Both pages are up, side by side, and the pill comes along.
    final left = tester.getRect(find.byType(HomePage)).left;
    expect(left, inExclusiveRange(-100, -40));
    expect(
      tester.getRect(find.byType(CleanPage)).left,
      closeTo(left + 390, .5),
    );
    expect(pill(tester), greaterThan(home + 5));
    await capture(tester, 'slide');
    expect(haptics, isEmpty);
    // Let go too early, and everything goes back.
    await tester.pump(const Duration(milliseconds: 200));
    await hand.up();
    await tester.pumpAndSettle();
    expect(tab(tester), 0);
    expect(pill(tester), closeTo(home, .5));
    expect(find.byType(CleanPage), findsNothing);

    // Crossing the midpoint is still reversible until the finger lifts.
    hand = await tester.startGesture(const Offset(350, 420));
    for (int i = 0; i < 13; i++) {
      await hand.moveBy(const Offset(-20, 0));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pump(const Duration(milliseconds: 200));
    expect(haptics, isEmpty);
    await hand.up();
    // Letting go is what decides it.
    expect(haptics, [tick]);
    await tester.pumpAndSettle();
    expect(tab(tester), 1);
    expect(haptics.length, 1);
    expect(tester.getRect(find.byType(CleanPage)).left, 0);
    expect(find.byType(HomePage), findsNothing);
    expect(motion(tester).dragging, isFalse);
    expect(motion(tester).position.isAnimating, isFalse);

    // Library is further left, and nothing is beyond it.
    for (int i = 0; i < 2; i++) {
      await tester.fling(find.byType(TabPages), const Offset(-200, 0), 1200);
      await work(tester);
      expect(tab(tester), 2);
    }
    await tester.fling(find.byType(TabPages), const Offset(200, 0), 1200);
    await tester.pumpAndSettle();
    expect(tab(tester), 1);
    // A flick right is the way back.
    await tester.fling(find.byType(CleanPage), const Offset(120, 0), 1200);
    await tester.pumpAndSettle();
    expect(tab(tester), 0);
    expect(pill(tester), closeTo(home, .5));
    // The bar slides the same two pages, and only ticks for a new tab.
    haptics.clear();
    await tester.tap(find.text('Clean').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(find.byType(HomePage), findsOneWidget);
    expect(find.byType(CleanPage), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(HomePage), findsNothing);
    expect(haptics.length, 1);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  for (final still in [false, true]) {
    testWidgets('the bar opens Clean before any drag (still: $still)', (
      tester,
    ) async {
      await launch(tester, still: still);
      await tester.tap(find.text('Clean'));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(CleanPage)).left, 0);
      expect(find.byType(HomePage), findsNothing);
      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(HomePage)).left, 0);
      await close(tester);
    });
  }

  testWidgets('reduce motion changes page without sliding', (tester) async {
    await launch(tester, still: true);
    final hand = await tester.startGesture(const Offset(350, 420));
    for (int i = 0; i < 13; i++) {
      await hand.moveBy(const Offset(-20, 0));
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(tester.getRect(find.byType(HomePage)).left, 0);
    expect(find.byType(CleanPage), findsNothing);
    await hand.up();
    await tester.pump();
    await tester.pump();
    expect(tab(tester), 1);
    expect(tester.getRect(find.byType(CleanPage)).left, 0);
    await close(tester);
  });

  testWidgets('swiping photos never changes tab', (tester) async {
    final s = await launch(tester);
    await tester.tap(find.text('Start sifting'));
    await work(tester);
    expect(find.byType(SessionPage), findsOneWidget);
    final r = s.rounds.first;
    for (final way in [const Offset(-220, 0), const Offset(220, 0)]) {
      await tester.drag(find.byType(Deck), way);
      await work(tester);
      // The choice is saved once the photo has gone.
      await work(tester);
    }
    expect(r.count, 2);
    expect(motion(tester).dragging, isFalse);
    expect(motion(tester).position.isAnimating, isFalse);
    await tester.tap(find.byTooltip('Save and exit'));
    await work(tester);
    expect(tab(tester), 0);
    await close(tester);
  });

  testWidgets(
    'Start and Resume expand the next unreviewed photo into the deck',
    (tester) async {
      final s = await launch(tester);
      for (final (i, label) in ['Start sifting', 'Resume session'].indexed) {
        final item = s.media[i];
        await tester.tap(find.text(label));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        final flight = find.byKey(const ValueKey('session-photo-flight'));
        await tester.pump(const Duration(milliseconds: 65));
        expect(flight, findsOneWidget);
        expect(
          find.descendant(of: flight, matching: find.byKey(ValueKey(item.key))),
          findsOneWidget,
        );
        final start = tester.getSize(flight);
        await tester.pump(const Duration(milliseconds: 155));
        expect(tester.getSize(flight).height, greaterThan(start.height));
        await work(tester);
        expect(flight, findsNothing);
        expect(s.upcoming(s.rounds.first).first.key, item.key);
        if (i == 0) {
          await tester.drag(find.byType(Deck), const Offset(240, 0));
          await work(tester);
          await work(tester);
          await tester.tap(find.byTooltip('Save and exit'));
          await work(tester);
        }
      }
      await close(tester);
    },
  );

  for (final still in [false, true]) {
    testWidgets('the front photo flies into the session (still: $still)', (
      tester,
    ) async {
      final s = await launch(tester, still: still);
      final m = s.media.first;
      await tester.tap(find.text('Start sifting'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      if (still) {
        await tester.pump();
        expect(find.byType(HomePage), findsNothing);
      } else {
        await tester.pump(const Duration(milliseconds: 150));
        final flight = find.byWidgetPredicate(
          (w) => w is Hero && w.tag == 'deal-${m.key}',
          skipOffstage: false,
        );
        expect(flight, findsNWidgets(2));
        await capture(tester, 'session');
      }
      await work(tester);
      expect(find.byType(SessionPage), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is Hero && '${w.tag}'.startsWith('deal'),
          skipOffstage: false,
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('pulling turns the photo stack over, then refreshes '
        '(still: $still)', (tester) async {
      final s = await launch(tester, still: still);
      final shelf = s.gallery as Shelf;
      final before = shelf.loads;
      final mark = find.byKey(const ValueKey('refresh-mark'));
      double faceWidth() => tester
          .widget<Transform>(find.byKey(const ValueKey('refresh-front')))
          .transform
          .entry(0, 0);
      double top() => tester.getTopLeft(find.byType(ListView).first).dy;
      final rest = top();
      var hand = await tester.startGesture(const Offset(190, 200));
      await hand.moveBy(const Offset(0, 20));
      await hand.moveBy(const Offset(0, 30));
      await tester.pump();
      final little = top(), firstWidth = faceWidth();
      expect(mark, still ? findsOneWidget : findsNothing);
      expect(little, greaterThan(rest));
      await hand.moveBy(const Offset(0, 25));
      await tester.pump();
      expect(top(), greaterThan(little));
      if (!still) await capture(tester, 'pull');
      expect(mark, findsOneWidget);
      if (still) {
        expect(faceWidth(), 1);
      } else {
        expect(faceWidth(), isNot(closeTo(firstWidth, .01)));
      }
      // Going back up closes the gap before the page scrolls.
      await hand.moveBy(const Offset(0, -25));
      await tester.pump();
      expect(top(), closeTo(little, .5));
      expect(faceWidth(), closeTo(firstWidth, .01));
      await hand.up();
      await tester.pumpAndSettle();
      expect(top(), rest);
      expect(shelf.loads, before);
      expect(haptics, isEmpty);

      shelf.gate = Completer();
      hand = await tester.startGesture(const Offset(190, 200));
      await hand.moveBy(const Offset(0, 20));
      await hand.moveBy(const Offset(0, 160));
      await tester.pump();
      expect(haptics.length, 1);
      expect(mark, findsOneWidget);
      expect(faceWidth(), closeTo(1, .01));
      expect(shelf.loads, before);
      await hand.up();
      await tester.pump();
      expect(shelf.loads, before + 1);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(top(), closeTo(rest + SiftRefresh.hold, 1));
      if (!still) await capture(tester, 'refreshing');
      shelf.gate!.complete();
      await work(tester);
      expect(top(), rest);
      expect(find.byKey(const ValueKey('refresh-mark')), findsNothing);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('a new badge is celebrated once (still: $still)', (
      tester,
    ) async {
      final s = await launch(
        tester,
        still: still,
        prepare: (s) async {
          for (final (i, size) in [60000000, 60000000, 400000000].indexed) {
            await s.db.insert('removals', {
              'media': 'gone-$i',
              'bytes': size,
              'day': '2026-12-01',
            });
            s.recovered += size;
          }
        },
      );
      expect(s.newBadges, [100000000, 500000000]);
      await tester.tap(find.byTooltip('Statistics'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.ensureVisible(find.byType(BadgeShelf));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 350));
      Finder party() => find.byWidgetPredicate(
        (w) =>
            w is CustomPaint &&
            '${w.foregroundPainter.runtimeType}' == '_Confetti',
      );
      expect(party(), still ? findsNothing : findsWidgets);
      if (!still) await capture(tester, 'badges-new');
      await work(tester);
      expect(party(), findsNothing);
      expect(s.newBadges, isEmpty);
      expect(s.prefs['badges'], [100000000, 500000000]);
      expect(find.text('Earned'), findsNWidgets(2));
      if (!still) await capture(tester, 'badges');
      expect(find.text('480 MB to go'), findsOneWidget);
      await tester.pageBack();
      await work(tester);
      await tester.tap(find.byTooltip('Statistics'));
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(party(), findsNothing);
      }
      await close(tester);
    });
  }

  testWidgets('Random is offered again after another session', (tester) async {
    final s = await launch(tester);
    await tester.tap(find.byTooltip('Random shuffle'));
    await work(tester);
    final random = s.rounds.first;
    await tester.drag(find.byType(Deck), const Offset(220, 0));
    await work(tester);
    await work(tester);
    await tester.tap(find.byTooltip('Save and exit'));
    await work(tester);
    // Last opened, so it leads.
    expect(find.text('Resume session'), findsOneWidget);
    expect(find.textContaining('1 of 20 reviewed'), findsOneWidget);
    expect(find.text('Resume Random'), findsNothing);

    await tester.runAsync(() async {
      final other = (await s.start('Recent', s.media, 5))!;
      s.opened(other);
    });
    await work(tester);
    expect(find.text('Resume Random'), findsOneWidget);
    expect(find.text('1 of 20'), findsOneWidget);
    await capture(tester, 'random');
    await tester.tap(find.text('Resume Random'));
    await work(tester);
    expect(tester.widget<SessionPage>(find.byType(SessionPage)).round, random);
    expect(random.count, 1);
    await tester.tap(find.byTooltip('Save and exit'));
    await work(tester);
    expect(s.current, random);
    expect(s.rounds.where((r) => r.label == 'Random'), hasLength(1));
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  test('Random resumes in place while the gallery is still loading', () async {
    final dir = await Directory.systemTemp.createTemp('sift_random');
    final items = [for (int i = 0; i < 60; i++) Item(i)];
    Future<Sift> open(Shelf shelf) => Sift.open(
      factory: databaseFactoryFfi,
      path: '${dir.path}/test.db',
      gallery: shelf,
    );
    var s = await open(Shelf(items));
    await s.refresh();
    // The photo it stops at is far beyond the first page.
    final order = [items[3], items[50], items[5], items[40], items[1]];
    var r = (await s.start('Random', order, 0))!;
    s.opened(r);
    await s.decide({items[3]: Decision.keep}, round: r);
    await s.start('Recent', items, 5);
    await s.db.close();

    final shelf = Shelf(items, first: 10)..gate = Completer();
    s = await open(shelf);
    final loading = s.refresh();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    r = s.current!;
    expect((r.label, r.count, s.media.length), ('Random', 1, 10));
    expect(s.opening(r), true);
    // Found by name too, so shuffling does not start a second one.
    expect(s.unfinished.where((r) => r.label == 'Random'), hasLength(1));
    shelf.gate!.complete();
    await loading;
    expect(s.opening(r), false);
    expect(s.upcoming(r).map((m) => m.id), ['50', '5', '40', '1']);
    await s.db.close();
    await dir.delete(recursive: true);
  });

  test('running counts agree with counting the whole gallery', () async {
    final items = [for (int i = 0; i < 40; i++) Item(i, size: 49999990)];
    final s = await Sift.open(
      factory: databaseFactoryFfi,
      gallery: Shelf(items),
    );
    await s.refresh();
    await s.decide({
      for (final m in items.take(13)) m: Decision.keep,
      items[20]: Decision.trash,
    });
    for (final list in [
      s.media,
      s.images,
      s.large,
      s.memories,
      ...s.months.values,
    ]) {
      // A copy has no running count, so it is counted.
      expect(s.progress(list), s.progress(list.toList()));
    }
    await s.db.close();
  });

  testWidgets('an empty duplicates scan says so', (tester) async {
    final s = await launch(tester);
    s.discovery.suspendWarmup = false;
    await tester.tap(find.text('Clean'));
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    await tester.tap(find.text('Duplicates'));
    for (int i = 0; i < 100 && s.discovery.busy(SmartMode.duplicates); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Zero duplicates left'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    s.discovery.suspendWarmup = true;
    await close(tester);
  });
}
