import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sift/analysis.dart';
import 'package:sift/deck.dart';
import 'package:sift/design.dart';
import 'package:sift/navigation.dart';
import 'package:sift/store.dart';

void main() {
  test(
    'file hashing matches identical originals and distinguishes other photos',
    () async {
      final file = File('assets/coast.jpg');
      final hash = await fileDigest(file.path);
      expect(hash, await fileDigest(file.absolute.path));
      expect(hash, isNot(await fileDigest('assets/bridge.jpg')));
      expect(features(await file.readAsBytes()).focus, greaterThan(0));
    },
  );
  test(
    'swipe threshold, quick flick, reversed directions and vertical guard',
    () {
      Decision? move(
        double dx,
        double dy, {
        double speed = 0,
        bool reverse = false,
      }) => direction(Offset(dx, dy), Offset(speed, 0), 300, reverse);
      expect(move(-35, 0), isNull);
      expect(move(-200, 0), Decision.trash);
      expect(move(120, 0), Decision.keep);
      expect(move(160, 0, reverse: true), Decision.trash);
      expect(move(30, 0, speed: 1150), Decision.keep);
      expect(move(2, 3, speed: 2000), isNull);
      expect(move(30, -150), Decision.star);
      expect(move(40, 180), isNull);
    },
  );
  test(
    'perceptual grouping handles signed values and excludes distant images',
    () {
      expect(near(-1, 0), false);
      expect(near(0, 63), true);
      expect(near(0, 127), false);
      expect(similar({'a': 0, 'b': 7, 'c': -1}), [
        ['a', 'b'],
      ]);
      final blank = img.Image(width: 40, height: 40);
      expect(features(Uint8List.fromList(img.encodePng(blank))).focus, 0);
      expect(classify('Grand total 12.90'), 'Receipts');
      expect(classify('Type a message'), 'Conversations');
    },
  );
  testWidgets('a cancelled drag returns, a committed swipe fires only once', (
    tester,
  ) async {
    final decisions = <Decision>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: InkSet.dark.theme(),
        home: Scaffold(
          body: Deck(
            cards: const [ColoredBox(key: Key('photo'), color: Colors.blue)],
            caption: 'Photo',
            commit: (d) async => decisions.add(d),
          ),
        ),
      ),
    );
    await tester.drag(find.byKey(const Key('photo')), const Offset(38, 0));
    await tester.pumpAndSettle();
    expect(decisions, isEmpty);
    await tester.drag(find.byKey(const Key('photo')), const Offset(-240, 0));
    await tester.tap(find.byTooltip('Keep'));
    await tester.pumpAndSettle();
    expect(decisions, [Decision.trash]);
  });
  testWidgets('aborted drags overshoot, settle, and allow a mid-return grab', (
    tester,
  ) async {
    final decisions = <Decision>[];
    const key = Key('elastic');
    final card = find.byKey(key);
    await tester.pumpWidget(
      MaterialApp(
        theme: InkSet.dark.theme(),
        home: Scaffold(
          body: Deck(
            cards: const [ColoredBox(key: key, color: Colors.blue)],
            caption: 'Photo',
            commit: (d) async => decisions.add(d),
          ),
        ),
      ),
    );
    final origin = tester.getCenter(card);
    for (final axis in const [Offset(-1, 0), Offset(1, 0), Offset(0, -1)]) {
      double displacement() {
        final delta = tester.getCenter(card) - origin;
        return delta.dx * axis.dx + delta.dy * axis.dy;
      }

      final gesture = await tester.startGesture(origin);
      await gesture.moveBy(axis * 30);
      await gesture.moveBy(axis * 48);
      await tester.pump();
      expect(displacement(), greaterThan(30));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 165));
      expect(displacement(), lessThan(-2));
      final grabbed = tester.getCenter(card);
      final second = await tester.startGesture(grabbed);
      await tester.pump(const Duration(milliseconds: 100));
      expect((tester.getCenter(card) - grabbed).distance, lessThan(1));
      await second.moveBy(axis * 30);
      await second.moveBy(axis * 45);
      await tester.pump();
      expect(displacement(), greaterThan(15));
      await second.up();
      await tester.pumpAndSettle();
      expect(tester.getCenter(card), origin);
      expect(decisions, isEmpty);
    }
  });

  for (final still in [false, true]) {
    testWidgets('favourite commits once after lift (reduce motion: $still)', (
      tester,
    ) async {
      final decisions = <Decision>[];
      const key = Key('favourite');
      final card = find.byKey(key);
      await tester.pumpWidget(
        MaterialApp(
          theme: InkSet.dark.theme(),
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: const Size(800, 600),
                disableAnimations: still,
              ),
              child: Deck(
                cards: const [
                  ColoredBox(key: key, color: Colors.blue),
                  ColoredBox(key: Key('next'), color: Colors.green),
                ],
                caption: 'Photo',
                commit: (d) async => decisions.add(d),
              ),
            ),
          ),
        ),
      );
      final origin = tester.getCenter(card);
      final gesture = await tester.startGesture(origin);
      await gesture.moveBy(const Offset(0, -30));
      await gesture.moveBy(const Offset(0, -110));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      expect(find.byType(CircleAvatar), still ? findsNothing : findsOneWidget);
      await gesture.up();
      await tester.pump();
      if (!still) {
        await tester.pump(const Duration(milliseconds: 150));
        final lifted = tester.getCenter(card);
        expect(lifted.dy, lessThan(origin.dy));
        expect(decisions, isEmpty);
        await tester.pump(const Duration(milliseconds: 150));
        expect(tester.getCenter(card).dy, lessThan(lifted.dy));
        expect(decisions, isEmpty);
        await tester.pumpAndSettle();
      }
      expect(decisions, [Decision.star]);
      expect(tester.getCenter(card), origin);
    });
  }
  testWidgets('custom bar handles interrupted tab transitions at small width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var tab = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: InkSet.dark.theme(),
        home: StatefulBuilder(
          builder: (context, update) => Scaffold(
            bottomNavigationBar: SiftNav(
              index: tab,
              select: (i) => update(() => tab = i),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tab, 2);
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(tab, 0);
    expect(tester.takeException(), isNull);
  });
  testWidgets('a tap held while the pill lands stays on its own tab', (
    tester,
  ) async {
    final taps = <int>[];
    Widget bar(int index) => MaterialApp(
      theme: InkSet.dark.theme(),
      home: Scaffold(
        bottomNavigationBar: SiftNav(index: index, select: taps.add),
      ),
    );
    await tester.pumpWidget(bar(0));
    await tester.pumpWidget(bar(1));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('trail')), findsOneWidget);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Library')),
    );
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.byKey(const ValueKey('trail')), findsNothing);
    await gesture.up();
    await tester.pump();
    expect(taps, [2]);
  });
  for (final still in [false, true]) {
    testWidgets('every tab plays its own icon and rests (still: $still)', (
      tester,
    ) async {
      final taps = <int>[];
      Widget bar(int index) => MaterialApp(
        theme: InkSet.light.theme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: Scaffold(
          bottomNavigationBar: SiftNav(index: index, select: taps.add),
        ),
      );
      Future<Uint8List> pixels() async => (await tester.runAsync(() async {
        final box = tester.renderObject<RenderRepaintBoundary>(
          find
              .ancestor(
                of: find.byType(SiftNav),
                matching: find.byType(RepaintBoundary),
              )
              .first,
        );
        final image = await box.toImage();
        final data = await image.toByteData();
        image.dispose();
        return data!.buffer.asUint8List();
      }))!;
      await tester.pumpWidget(bar(0));
      final home = await pixels();
      for (final next in [1, 2, 3, 0]) {
        await tester.pumpWidget(bar(next));
        await tester.pump();
        if (still) {
          expect(find.byKey(const ValueKey('trail')), findsNothing);
          final now = await pixels();
          await tester.pump(const Duration(milliseconds: 300));
          expect(await pixels(), now);
          continue;
        }
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const ValueKey('pill')), findsOneWidget);
        expect(find.byKey(const ValueKey('trail')), findsOneWidget);
        // The pill has landed, and the icon is still finishing.
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byKey(const ValueKey('trail')), findsNothing);
        expect(tester.hasRunningAnimations, true);
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.hasRunningAnimations, false);
      }
      // Back where it began, down to the pixel.
      expect(await pixels(), home);
      for (final (i, name) in [
        'Home',
        'Clean',
        'Library',
        'Settings',
      ].indexed) {
        await tester.tap(find.text(name));
        expect(taps.last, i);
      }
      expect(tester.takeException(), isNull);
    });
  }
  for (final still in [false, true]) {
    testWidgets('the next card springs into place (reduce motion: $still)', (
      tester,
    ) async {
      final cards = ValueNotifier([1, 2, 3]);
      await tester.pumpWidget(
        MaterialApp(
          theme: InkSet.dark.theme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!,
          ),
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: cards,
              builder: (_, list, _) => Deck(
                cards: [
                  for (final i in list)
                    ColoredBox(key: ValueKey(i), color: Colors.blue),
                ],
                caption: 'Photo',
                commit: (_) async => cards.value = list.skip(1).toList(),
              ),
            ),
          ),
        ),
      );
      final home = tester.getCenter(find.byKey(const ValueKey(1)));
      await tester.tap(find.byTooltip('Keep'));
      double highest = 0, last = 0, jump = 0;
      double? before;
      for (int i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final at = tester.getCenter(find.byKey(const ValueKey(2)));
        if (before != null) {
          jump = jump > (at.dx - before).abs() ? jump : (at.dx - before).abs();
        }
        before = at.dx;
        last = (at - home).distance;
        if (home.dy - at.dy > highest) highest = home.dy - at.dy;
      }
      expect(cards.value, [2, 3]);
      expect(last, 0);
      if (still) {
        expect(highest, 0);
      } else {
        // Lifts past its place, without a visible jump on the way.
        expect(highest, greaterThan(4));
        expect(jump, lessThan(4));
      }
      await tester.pumpAndSettle();
    });
  }
}
