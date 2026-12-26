// Writes pictures of the medals to .tools/previews. It does nothing unless run
// with --dart-define=SIFT_PREVIEW=true.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sift/badges.dart';
import 'package:sift/design.dart';
import 'package:sift/effects.dart';
import 'package:sift/gallery.dart';
import 'package:sift/review.dart';
import 'package:sift/store.dart';
import 'support.dart';

const _preview = bool.fromEnvironment('SIFT_PREVIEW');

void main() {
  setUpAll(loadFonts);
  final photos = _preview
      ? [
          for (final name in const ['coast', 'bridge', 'city'])
            File('assets/$name.jpg').readAsBytesSync(),
        ]
      : const <Uint8List>[];
  final boundary = GlobalKey();
  Future<void> shoot(WidgetTester tester, String name, double ratio) =>
      tester.runAsync(() async {
        final box =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final image = await box.toImage(pixelRatio: ratio);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        File('.tools/previews/$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(data!.buffer.asUint8List());
        image.dispose();
      });

  Widget sheet(
    InkSet ink,
    Widget Function(Achievement) medal, {
    String? note,
  }) => RepaintBoundary(
    key: boundary,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ink.theme(),
      home: Scaffold(
        body: GridView.count(
          crossAxisCount: 3,
          childAspectRatio: 200 / 250,
          children: [
            for (final a in achievements)
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  medal(a),
                  const SizedBox(height: 14),
                  Text(a.name, style: style(16, 650, ink.text)),
                  Text(
                    milestoneLabel(a.size),
                    style: style(13, 500, ink.muted),
                  ),
                ],
              ),
          ],
        ),
      ),
    ),
  );

  testWidgets('medals', skip: !_preview, (tester) async {
    tester.view.physicalSize = const Size(600, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (ink, name) in const [
      (InkSet.dark, 'dark'),
      (InkSet.light, 'light'),
    ]) {
      for (final earned in const [true, false]) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          sheet(ink, (a) => Medal(a, earned: earned, size: 156)),
        );
        await tester.pumpAndSettle();
        await shoot(tester, 'badges-$name${earned ? "" : "-locked"}', 2);
      }
    }
    // Each plays at its own length, side by side, then they rest together.
    final play = {
      for (final a in achievements)
        a: AnimationController(
          vsync: tester,
          duration: Duration(milliseconds: a.play),
        ),
    };
    addTearDown(() => [for (final c in play.values) c.dispose()]);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      sheet(
        InkSet.dark,
        (a) => Medal(a, earned: true, size: 156, play: play[a]),
      ),
    );
    for (int ms = 0; ms <= 1560; ms += 40) {
      for (final e in play.entries) {
        e.value.value = (ms / e.key.play).clamp(0.0, 1.0);
      }
      await tester.pump();
      await shoot(
        tester,
        'unlock/${(ms ~/ 40).toString().padLeft(3, "0")}',
        1.2,
      );
    }
  });

  Future<void> shootApp(WidgetTester tester, String name, [double ratio = 2]) =>
      tester.runAsync(() async {
        final layer = tester.binding.renderViews.first.debugLayer!;
        final size = tester.view.physicalSize;
        final image = await (layer as OffsetLayer).toImage(
          Offset.zero & size,
          pixelRatio: ratio,
        );
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        File('.tools/previews/$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(data!.buffer.asUint8List());
        image.dispose();
      });

  Future<void> decode(WidgetTester tester) async {
    for (final e in find.byType(Image).evaluate().toList()) {
      await tester.runAsync(
        () => precacheImage(
          (e.widget as Image).image,
          e,
        ).timeout(const Duration(seconds: 2), onTimeout: () {}),
      );
    }
    await tester.pumpAndSettle();
  }

  for (final (theme, size) in const [
    ('dark', Size(400, 844)),
    ('light', Size(400, 844)),
    ('dark', Size(320, 568)),
    ('light', Size(480, 1040)),
  ]) {
    final name = '$theme-${size.width.toInt()}';
    testWidgets('screens $name', skip: !_preview, (tester) async {
      final items = [
        for (int i = 0; i < 60; i++) Shot(i, photos[i % 3], size: 3600000 + i),
      ];
      final gallery = Bin(items);
      final s = await launchApp(
        tester,
        items,
        theme: theme,
        size: size,
        gallery: gallery,
        prepare: (s) async {
          await s.db.insert('removals', {
            'media': 'old',
            'bytes': 480000000,
            'day': '2026-11-03',
          });
          s
            ..recovered = 480000000
            ..deleted = 96;
          await s.celebrated([100000000]);
          final now = DateTime.now();
          for (final (i, n) in const [80, 130, 145, 210, 110].indexed) {
            s.activity[dayKey(DateTime(now.year, now.month - 5 + i, 4))] = n;
          }
          final r = (await s.start('December 2026', s.media, 40))!;
          for (final (i, m) in s.media.take(40).toList().indexed) {
            await s.decide({
              m: i < 9 ? Decision.trash : Decision.keep,
            }, round: r);
          }
          await s.finish(r, 134);
        },
      );
      await decode(tester);
      await shootApp(tester, '$name/home');
      await tester.tap(find.byTooltip('Statistics'));
      await tester.pump();
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        if (i == 3) await decode(tester);
      }
      await decode(tester);
      await shootApp(tester, '$name/statistics');
      await tester.tap(find.byTooltip('Achievements'));
      await work(tester);
      await shootApp(tester, '$name/achievements');
      await tester.tap(find.text('First Sweep'));
      await work(tester);
      await shootApp(tester, '$name/award');
      await tester.pageBack();
      await work(tester);
      await tester.pageBack();
      await work(tester);
      await tester.pageBack();
      await work(tester);
      await tester.tap(find.byTooltip('Review marked items'));
      await work(tester);
      await decode(tester);
      await shootApp(tester, '$name/review');
      if (size.width != 400) {
        await tester.tap(find.byTooltip('Expand photo'));
        await work(tester);
        await decode(tester);
        await shootApp(tester, '$name/review-large');
      }
      int frame = 0;
      Future<void> film(int ms) async {
        for (int t = 0; t < ms; t += 40) {
          await tester.pump(const Duration(milliseconds: 40));
          if (size.width == 400) {
            await shootApp(
              tester,
              '$name/delete/${(frame++).toString().padLeft(3, "0")}',
              1,
            );
          }
        }
      }

      final bar = tester.getRect(find.byType(DeleteSlider));
      final hand = await tester.startGesture(
        bar.centerLeft + const Offset(32, 0),
      );
      for (int i = 0; i < 20; i++) {
        await hand.moveBy(Offset((bar.width - 64) / 20, 0));
        await film(40);
      }
      await hand.up();
      await film(240);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      for (
        int i = 0;
        i < 20 && !find.byType(DeletionStatus).evaluate().isNotEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      await film(2080);
      await shootApp(tester, '$name/result');
      await film(1600);
      await work(tester);
      await shootApp(tester, '$name/unlock');
      expect(tester.takeException(), isNull);
      expect(s.deleted, 105);
      await closeApp(tester);
    });
  }
}

class Shot extends Pic {
  Shot(super.i, this.data, {super.size});
  final Uint8List data;
  @override
  Future<Uint8List?> thumbnail(int side) async => data;
}

class Bin extends Pics {
  Bin(super.items);
  @override
  Future<Set<String>> remove(List<Media> requested) async {
    final keys = {for (final m in requested) m.key};
    items = [
      for (final m in items)
        if (!keys.contains(m.key)) m,
    ];
    return keys;
  }
}
