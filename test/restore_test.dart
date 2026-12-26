import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sift/browse.dart';
import 'package:sift/deck.dart';
import 'package:sift/library.dart';
import 'package:sift/media.dart';
import 'package:sift/session.dart';
import 'support.dart';

void main() {
  setUpAll(loadFonts);

  // A hero that hands its photo to a flight keeps only an empty space, and a
  // photo left like that is still in the tree but offstage.
  void whole(WidgetTester tester, Type page, {String? reason}) {
    final all = find.descendant(
      of: find.byType(page),
      matching: find.byType(MediaTile, skipOffstage: false),
      skipOffstage: false,
    );
    expect(all, findsWidgets, reason: reason);
    for (final e in all.evaluate()) {
      bool hidden = false;
      e.visitAncestorElements((up) {
        if (up.widget.runtimeType == page) return false;
        final w = up.widget;
        if (w is Offstage && w.offstage) hidden = true;
        return true;
      });
      expect(
        hidden,
        isFalse,
        reason: '${reason ?? ''} ${(e.widget as MediaTile).item.id} is gone',
      );
    }
  }

  Future<void> back(WidgetTester tester) => tester.binding.handlePopRoute();

  for (final video in [false, true]) {
    testWidgets('the front ${video ? 'video' : 'photo'} is back after every '
        'visit to its session', (tester) async {
      await launchApp(tester, [
        for (int i = 0; i < 12; i++) Pic(i, video: video && i == 0),
      ]);
      for (int i = 0; i < 3; i++) {
        await tester.tap(
          find.text(i == 0 ? 'Start sifting' : 'Resume session'),
        );
        await work(tester);
        expect(find.byType(SessionPage), findsOneWidget);
        await back(tester);
        await work(tester);
        whole(tester, HomePage, reason: 'visit $i,');
      }
      // Looking closer in between, and leaving at once, change nothing.
      await tester.tap(find.text('Resume session'));
      await work(tester);
      await tester.tap(find.byType(Deck));
      await work(tester);
      expect(find.byType(Viewer), findsOneWidget);
      await back(tester);
      await work(tester);
      whole(tester, SessionPage);
      await back(tester);
      await work(tester);
      whole(tester, HomePage);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });
  }

  testWidgets('interrupted flights leave no photo behind', (tester) async {
    await launchApp(tester, [for (int i = 0; i < 12; i++) Pic(i)]);
    for (final (open, shut) in const [
      (16, 16),
      (60, 0),
      (150, 40),
      (300, 120),
      (430, 200),
    ]) {
      final label = find.text('Start sifting').evaluate().isEmpty
          ? 'Resume session'
          : 'Start sifting';
      await tester.tap(find.text(label));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();
      await tester.pump(Duration(milliseconds: open));
      await back(tester);
      await tester.pump();
      await tester.pump(Duration(milliseconds: shut));
      // Back in before the way out has finished.
      await tester.tap(find.text('Resume session'), warnIfMissed: false);
      await tester.pump();
      await tester.pump(Duration(milliseconds: open));
      if (find.byType(SessionPage).evaluate().isNotEmpty) await back(tester);
      await work(tester);
      expect(find.byType(SessionPage), findsNothing);
      whole(tester, HomePage, reason: 'after $open and $shut ms,');
    }
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  testWidgets('a preview gives every photo back to the library', (
    tester,
  ) async {
    await launchApp(tester, [
      for (int i = 0; i < 12; i++) Pic(i, video: i == 1),
    ]);
    await tester.tap(find.text('Library'));
    await work(tester);
    for (int round = 0; round < 2; round++) {
      for (int i = 0; i < 3; i++) {
        await tester.tap(
          find.descendant(
            of: find.byType(LibraryPage),
            matching: find.byWidgetPredicate(
              (w) => w is MediaTile && w.item.id == '$i',
            ),
          ),
        );
        await work(tester);
        // On to the next one, so another photo flies home.
        if (round == 1) {
          await tester.fling(
            find.byType(Viewer),
            const Offset(-300, 0),
            1500,
            warnIfMissed: false,
          );
          await work(tester);
        }
        await back(tester);
        await work(tester);
        whole(tester, LibraryPage, reason: 'round $round, photo $i,');
      }
    }
    // Opened again before the last one has quite closed.
    for (int i = 0; i < 4; i++) {
      await tester.tap(find.byType(MediaTile).first, warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      if (find.byType(Viewer).evaluate().isNotEmpty) await back(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 230));
    }
    if (find.byType(Viewer).evaluate().isNotEmpty) await back(tester);
    await work(tester);
    whole(tester, LibraryPage, reason: 'after hurrying,');
    // Pulled down to close.
    await tester.tap(find.byType(MediaTile).first);
    await work(tester);
    await tester.timedDrag(
      find.byType(Viewer),
      const Offset(0, 260),
      const Duration(milliseconds: 200),
    );
    await work(tester);
    expect(find.byType(Viewer), findsNothing);
    whole(tester, LibraryPage, reason: 'after a pull,');
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  testWidgets('photos changed outside the app are replaced, not blanked', (
    tester,
  ) async {
    final items = [for (int i = 0; i < 12; i++) Pic(i)];
    final s = await launchApp(tester, items);
    await tester.tap(find.text('Start sifting'));
    await work(tester);
    (s.gallery as Pics).items = items.skip(1).toList();
    await tester.runAsync(s.refresh);
    await work(tester);
    await back(tester);
    await work(tester);
    whole(tester, HomePage);
    final front = find.byWidgetPredicate(
      (w) => '${w.key}'.startsWith("[<'now-"),
    );
    expect(front, findsNWidgets(3));
    expect(
      tester
          .widget<MediaTile>(
            find.descendant(of: front.first, matching: find.byType(MediaTile)),
          )
          .item
          .id,
      '1',
    );
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });
}
