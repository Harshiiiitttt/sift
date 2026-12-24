import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sift/design.dart';
import 'package:sift/effects.dart';
import 'package:sift/gallery.dart';
import 'package:sift/media.dart';
import 'package:sift/session.dart';
import 'package:sift/store.dart';
import 'package:sift/totals.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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
  int asked = 0;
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
    asked = requested.length;
    final n = await answer.future;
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

  // Writes .tools/<name>.png when run with --dart-define=SIFT_PREVIEW=true.
  Future<void> capture(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('SIFT_PREVIEW')) return;
    await tester.runAsync(() async {
      final box =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await box.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '.tools/delete-$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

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
  }) async {
    phone(tester);
    final gallery = Trash([for (int i = 0; i < count; i++) Item(i)]);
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
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await real(tester);
    await tester.pumpAndSettle();
    return (s, gallery);
  }

  Future<void> accept(WidgetTester tester, String button) async {
    await tester.tap(find.text(button));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(
      find.textContaining('will be freed from your gallery'),
      findsOneWidget,
    );
    expect(find.text('Cancel').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pump();
    // The dialog's own exit.
    await tester.pump(const Duration(milliseconds: 230));
    await real(tester);
  }

  double opacity(WidgetTester tester, int i) => tester
      .widget<FadeTransition>(
        find
            .descendant(
              of: find
                  .ancestor(
                    of: find.byType(MediaTile).at(i),
                    matching: find.byType(AnimatedOpacity),
                  )
                  .first,
              matching: find.byType(FadeTransition),
            )
            .first,
      )
      .opacity
      .value;
  double width(WidgetTester tester, int i) =>
      tester.getRect(find.byType(MediaTile).at(i)).width;

  for (final (ink, name) in const [
    (InkSet.dark, 'dark'),
    (InkSet.light, 'light'),
  ]) {
    testWidgets('tiles compress and dissolve before the summary ($name)', (
      tester,
    ) async {
      final (s, gallery) = await queue(tester, ink: ink);
      // Selected tiles already sit five percent inside their cells.
      final cell = (390 - 32 - 10) / 2;
      expect(width(tester, 0), closeTo(cell * .95, .5));
      final button = tester.getRect(find.byType(FilledButton));
      expect(find.text('300 MB to free'), findsOneWidget);
      expect(find.text('6 photos'), findsOneWidget);
      await capture(tester, '$name-0');
      await accept(tester, 'Delete 6 items · 300 MB');
      expect(gallery.asked, 6);
      expect(find.byType(DeletionStatus), findsNothing);
      expect(find.text('Deleting 0 of 6…'), findsOneWidget);
      expect(tester.getRect(find.byType(FilledButton)), button);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('6 items'), findsOneWidget);
      await capture(tester, '$name-1');
      // Nothing can be changed or left behind part way.
      await tester.tap(
        find.byTooltip('Restore to kept').first,
        warnIfMissed: false,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(PendingPage), findsOneWidget);
      expect(s.pending.length, 6);

      gallery.answer.complete(6);
      await real(tester);
      // The rows hold their places while each tile goes in turn.
      expect(find.byType(MediaTile), findsNWidgets(6));
      expect(find.byType(DeletionStatus), findsNothing);
      await tester.pump(const Duration(milliseconds: 200));
      expect(opacity(tester, 0), lessThan(.4));
      expect(width(tester, 0), lessThan(cell * .9));
      expect(opacity(tester, 5), 1);
      await capture(tester, '$name-2');
      await tester.pump(const Duration(milliseconds: 245));
      expect(opacity(tester, 5), 0);
      expect(find.text('Deleting 6 of 6…'), findsOneWidget);
      expect(find.text('0 items'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump();
      expect(find.byType(DeletionStatus), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 420));
      await capture(tester, '$name-3');
      await tester.pumpAndSettle();
      expect(find.byType(MediaTile), findsNothing);
      expect(find.text('Removed'), findsOneWidget);
      // The figure at the top, and everything freed so far.
      expect(find.text('300 MB'), findsNWidgets(2));
      expect(find.text('300 MB → 0 B'), findsOneWidget);
      expect(find.text('6 photos removed from gallery'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await capture(tester, '$name-4');
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.byType(PendingPage), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('a hundred photos leave as fast as eight', (tester) async {
    final (_, gallery) = await queue(tester, count: 100, marked: 100);
    await accept(tester, 'Delete 100 items · 5.0 GB');
    gallery.answer.complete(100);
    await real(tester);
    await tester.pump(const Duration(milliseconds: 560));
    await tester.pump();
    expect(find.byType(DeletionStatus), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('5.0 GB'), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a partial deletion keeps the rest and returns to the queue', (
    tester,
  ) async {
    final (s, gallery) = await queue(tester, count: 8);
    await accept(tester, 'Delete 6 items · 300 MB');
    gallery.answer.complete(2);
    await real(tester);
    await tester.pump(const Duration(milliseconds: 230));
    expect(opacity(tester, 0), 0);
    expect(opacity(tester, 5), 1);
    await tester.pumpAndSettle();
    expect(find.text('Partially removed'), findsOneWidget);
    expect(
      find.text('4 items were not removed and stay in your queue.'),
      findsOneWidget,
    );
    expect(find.text('2 / 6'), findsOneWidget);
    await tester.tap(find.text('Back to queue'));
    await tester.pumpAndSettle();
    expect(find.byType(MediaTile), findsNWidgets(4));
    expect(find.textContaining('Delete 4 items'), findsOneWidget);
    // A second attempt starts afresh and can be cancelled by the system.
    gallery.answer = Completer()..complete(0);
    await accept(tester, 'Delete 4 items · 200 MB');
    await tester.pumpAndSettle();
    expect(find.text('Nothing removed'), findsOneWidget);
    expect(find.text('0 / 4'), findsOneWidget);
    expect(find.text('Gallery size'), findsNothing);
    await capture(tester, 'none');
    await tester.tap(find.text('Back to queue'));
    await tester.pumpAndSettle();
    expect(s.pending.length, 4);
    expect(opacity(tester, 0), 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('reduce motion goes straight to the final figures', (
    tester,
  ) async {
    final (_, gallery) = await queue(tester, still: true);
    gallery.answer.complete(6);
    await tester.tap(find.text('Delete 6 items · 300 MB'));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Delete'));
    await tester.pump();
    await real(tester);
    // No time has passed on the animation clock.
    expect(find.text('Removed'), findsOneWidget);
    expect(find.text('300 MB'), findsNWidgets(2));
    expect(find.text('Done').hitTestable(), findsOneWidget);
    expect(tester.hasRunningAnimations, false);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the summary rolls, settles, then offers a way on', (
    tester,
  ) async {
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
    await tester.pumpWidget(
      app(
        Scaffold(
          body: DeletionStatus(
            list,
            MediaTotals(list),
            120000000,
            () {},
            before: 400000000,
            total: 140000000,
            milestone: 100000000,
            haptics: true,
          ),
        ),
        InkSet.light,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('100 MB'), findsNothing);
    expect(find.text('Done').hitTestable(), findsNothing);
    expect(taps, isEmpty);
    await tester.pumpAndSettle();
    expect(taps, ['HapticFeedbackType.lightImpact']);
    for (final text in [
      '100 MB',
      '400 MB → 300 MB',
      '1 photo and 1 video removed from gallery',
      '+120 MB',
      '100 MB freed',
      '−100 MB freed',
      'Total freed',
      'Next: 500 MB',
      'Done',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.byType(Panel), findsNothing);
    expect(find.byType(Pill), findsNothing);
  });

  for (final ink in [InkSet.dark, InkSet.light]) {
    for (final text in [1.0, 2.0]) {
      testWidgets(
        'every result fits a small ${ink == InkSet.dark ? "dark" : "light"} '
        'screen, text x$text',
        (tester) async {
          phone(tester, const Size(320, 568));
          final list = [Item(0), Item(1, size: 0), Item(2, video: true)];
          for (final n in [0, 1, 3]) {
            await tester.pumpWidget(
              app(
                Scaffold(
                  body: DeletionStatus(
                    key: ValueKey(n),
                    list,
                    MediaTotals(list.take(n)),
                    -5,
                    () {},
                    before: 34370000000,
                    milestone: 100000000,
                    remaining: n < 3,
                  ),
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
