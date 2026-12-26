import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sift/design.dart';
import 'package:sift/gallery.dart';
import 'package:sift/media.dart';
import 'package:sift/review.dart';
import 'package:sift/session.dart';
import 'package:sift/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class Photo extends Media {
  Photo(int i)
    : super(
        AssetEntity(
          id: '$i',
          typeInt: 1,
          width: 900,
          height: 1100,
          title: 'Photo $i',
          createDateSecond: 1766350000 - i * 1000,
        ),
        1000000 * (i + 1),
      );
  @override
  Future<Uint8List?> thumbnail(int side) async =>
      File('assets/coast.jpg').readAsBytesSync();
  @override
  Future<File?> file({bool original = false}) async => File('assets/coast.jpg');
}

class Photos extends Gallery {
  @override
  Future<GalleryResult> load({
    bool ask = false,
    void Function(List<Media>)? firstPage,
  }) async => (
    permission: PermissionState.authorized,
    media: List<Media>.generate(4, Photo.new),
    albums: <AssetPathEntity>[],
  );
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    final font = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/Inter.ttf'));
    await font.load();
  });

  Future<Sift> open(WidgetTester tester) async => (await tester.runAsync(
    () async {
      final s = await Sift.open(factory: databaseFactoryFfi, gallery: Photos());
      await s.refresh();
      return s;
    },
  ))!;
  Future<void> show(
    WidgetTester tester,
    Sift s,
    Widget home, {
    bool still = false,
    double text = 1,
    InkSet ink = InkSet.dark,
  }) => tester.pumpWidget(
    ProviderScope(
      overrides: [siftProvider.overrideWith((ref) => s)],
      child: MaterialApp(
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
    ),
  );
  // Lets database and image work finish between frames.
  Future<void> work(WidgetTester tester) async {
    for (int i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> close(WidgetTester tester, Sift s) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(s.db.close);
  }

  for (final (size, text, fits) in const [
    (Size(390, 844), 1.0, true),
    (Size(360, 640), 1.0, true),
    (Size(360, 640), 2.0, false),
  ]) {
    testWidgets('completion at $size, text x$text, fits one screen: $fits', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 24);
      addTearDown(tester.view.reset);
      final s = await open(tester);
      final round = (await tester.runAsync(() async {
        final r = (await s.start('Recent', s.media.take(2), 0))!;
        await s.decide({s.media[0]: Decision.keep}, round: r);
        await s.decide({s.media[1]: Decision.trash}, round: r);
        return r;
      }))!;
      await show(tester, s, Completion(round, 75), text: text);
      await work(tester);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final label in const [
        'All sifted',
        'Gallery size',
        'Session time',
        'Undo',
        '1 kept (50%)',
        '1 marked (50%)',
        'Reviewed',
        'Review 1 deletion',
        'New session',
        'Home',
      ]) {
        expect(find.text(label), findsOneWidget);
        if (fits) expect(find.text(label).hitTestable(), findsOneWidget);
      }
      final extent = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position
          .maxScrollExtent;
      expect(extent, fits ? 0 : greaterThan(0));
      await close(tester, s);
    });
  }

  for (final (still, ink) in const [
    (false, InkSet.dark),
    (true, InkSet.light),
  ]) {
    testWidgets('restore leaves the grid and can be undone (still: $still)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await open(tester);
      await tester.runAsync(
        () => s.decide({for (final m in s.media) m: Decision.trash}),
      );
      await show(tester, s, const PendingPage(), still: still, ink: ink);
      await tester.pumpAndSettle();
      expect(find.textContaining('Slide to delete 4'), findsOneWidget);
      // Offered on a photo once it is no longer selected.
      expect(find.byTooltip('Restore to kept'), findsNothing);
      await tester.tap(find.byTooltip('Deselect').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Restore to kept').first);
      await tester.pump();
      if (!still) {
        // Dropped from the selection at once, but still animating out.
        expect(s.pending.length, 4);
        await tester.pump(const Duration(milliseconds: 200));
      }
      await work(tester);
      await tester.pumpAndSettle();
      expect(s.pending.length, 3);
      expect(s.marked.size, 9000000);
      expect(find.textContaining('Slide to delete 3'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await work(tester);
      await tester.pumpAndSettle();
      expect(s.pending.length, 4);
      expect(s.marked.size, 10000000);
      // Back as it was: waiting, and not selected.
      expect(find.textContaining('Slide to delete 3'), findsOneWidget);
      expect(find.byTooltip('Deselect'), findsNWidgets(3));
      expect(find.byTooltip('Select'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });
  }

  testWidgets('restore still commits when the page closes mid-animation', (
    tester,
  ) async {
    final s = await open(tester);
    await tester.runAsync(() => s.decide({s.media.first: Decision.trash}));
    await show(
      tester,
      s,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const PendingPage()),
          ),
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Deselect'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Restore to kept'));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pageBack();
    await work(tester);
    await tester.pumpAndSettle();
    expect(s.states[s.media.first.key], Decision.keep);
    expect(tester.takeException(), isNull);
    await close(tester, s);
  });

  for (final still in [false, true]) {
    testWidgets('viewer opens, resists a short drag, dismisses on a long one '
        '(still: $still)', (tester) async {
      final s = await open(tester);
      final m = s.media.first;
      await show(
        tester,
        s,
        Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox.square(
              dimension: 100,
              child: Builder(
                builder: (context) => GestureDetector(
                  onTap: () => preview(context, m),
                  child: MediaHero(m, child: MediaTile(m)),
                ),
              ),
            ),
          ),
        ),
        still: still,
      );
      await work(tester);
      await tester.tap(find.byType(MediaTile));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      if (!still) {
        // In flight: larger than the tile and not yet full size.
        final width = tester.getSize(find.byType(MediaTile)).width;
        expect(width, greaterThan(100));
        expect(width, lessThan(480));
      }
      await work(tester);
      expect(find.byType(Viewer), findsOneWidget);
      final center = tester.getCenter(find.byType(Viewer));
      Future<void> drag(double dy) async {
        final g = await tester.startGesture(center);
        for (int i = 0; i < 10; i++) {
          await g.moveBy(Offset(0, dy / 10));
          await tester.pump(const Duration(milliseconds: 60));
        }
        await g.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
      }

      await drag(70);
      expect(find.byType(Viewer), findsOneWidget);
      await drag(-200);
      expect(find.byType(Viewer), findsOneWidget);
      await drag(260);
      expect(find.byType(Viewer), findsNothing);
      expect(tester.getSize(find.byType(MediaTile)), const Size(100, 100));
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });
  }
}
