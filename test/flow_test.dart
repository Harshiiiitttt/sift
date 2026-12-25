import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sift/deck.dart';
import 'package:sift/design.dart';
import 'package:sift/gallery.dart';
import 'package:sift/main.dart';
import 'package:sift/navigation.dart';
import 'package:sift/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class TutorialImage extends Media {
  TutorialImage(int i)
    : super(
        AssetEntity(
          id: '$i',
          typeInt: 1,
          width: 900,
          height: 1100,
          title: 'Photo $i',
          createDateSecond: 1766350000 - i * 1000000,
        ),
        1050000 + i * 89000,
      );
  @override
  Future<Uint8List?> thumbnail(int side) async {
    final name = ['coast', 'city', 'bridge'][int.parse(id) % 3];
    return (await rootBundle.load('assets/$name.jpg')).buffer.asUint8List();
  }
}

class TutorialGallery extends Gallery {
  @override
  Future<GalleryResult> load({
    bool ask = false,
    void Function(List<Media>)? firstPage,
  }) async => (
    permission: PermissionState.limited,
    media: List<Media>.generate(12, TutorialImage.new),
    albums: <AssetPathEntity>[],
  );
}

void main() {
  for (final still in [false, true]) {
    testWidgets(
      'Tutorial finishes after three swipes (reduce motion: $still)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final s = (await tester.runAsync(() async {
          sqfliteFfiInit();
          return Sift.open(
            factory: databaseFactoryFfi,
            gallery: TutorialGallery(),
          );
        }))!;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [siftProvider.overrideWith((ref) => s)],
            child: MaterialApp(
              theme: InkSet.dark.theme(),
              home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(390, 844),
                  disableAnimations: still,
                ),
                child: const Welcome(),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 1300));
        await tester.pumpAndSettle();

        int cardCount() => tester.widget<Deck>(find.byType(Deck)).cards.length;
        Finder card(int index) => find.descendant(
          of: find.byType(Deck),
          matching: find.byKey(ValueKey(index)),
        );
        expect(cardCount(), 3);
        expect(find.bySemanticsLabel('Tutorial step 1 of 3'), findsOneWidget);
        await tester.drag(card(0), const Offset(180, 0));
        await tester.pumpAndSettle();
        expect(cardCount(), 2);
        expect(
          find.bySemanticsLabel('Swipe left to mark for deletion'),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('Tutorial step 2 of 3'), findsOneWidget);

        await tester.tap(find.byTooltip('Undo'));
        await tester.pumpAndSettle();
        expect(cardCount(), 3);
        expect(find.bySemanticsLabel('Swipe right to keep'), findsOneWidget);
        await tester.drag(card(0), const Offset(180, 0));
        await tester.pumpAndSettle();
        await tester.drag(card(1), const Offset(-180, 0));
        await tester.pumpAndSettle();
        expect(cardCount(), 1);
        expect(find.bySemanticsLabel('Tutorial step 3 of 3'), findsOneWidget);
        expect(find.bySemanticsLabel('Swipe up to favourite'), findsOneWidget);

        await tester.drag(card(2), const Offset(0, -180));
        if (still) {
          await tester.pump();
        } else {
          // The final fling and any completion beat must finish automatically.
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pumpAndSettle();
        }
        expect(find.text('Your gallery stays\non your phone.'), findsOneWidget);
        expect(find.byType(Deck), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(s.db.close);
      },
    );
  }

  for (final action in ['Skip', 'Continue']) {
    testWidgets('Tutorial $action opens privacy mid-deck', (tester) async {
      final s = (await tester.runAsync(() async {
        sqfliteFfiInit();
        return Sift.open(
          factory: databaseFactoryFfi,
          gallery: TutorialGallery(),
        );
      }))!;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [siftProvider.overrideWith((ref) => s)],
          child: MaterialApp(theme: InkSet.dark.theme(), home: const Welcome()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Keep'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Tutorial step 2 of 3'), findsOneWidget);
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(find.text('Your gallery stays\non your phone.'), findsOneWidget);
      expect(find.byType(Deck), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(s.db.close);
    });
  }

  testWidgets('onboard with sample images and navigate every page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = (await tester.runAsync(() async {
      sqfliteFfiInit();
      final font = FontLoader('Inter')
        ..addFont(rootBundle.load('assets/Inter.ttf'));
      await font.load();
      final material = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await material.load();
      final icons = FontLoader('packages/lucide_icons_flutter/Lucide');
      final manifest = await rootBundle.loadString('FontManifest.json');
      if (manifest.contains(
        'packages/lucide_icons_flutter/assets/lucide.ttf',
      )) {
        icons.addFont(
          rootBundle.load('packages/lucide_icons_flutter/assets/lucide.ttf'),
        );
        await icons.load();
      }
      return Sift.open(factory: databaseFactoryFfi, gallery: TutorialGallery());
    }))!;
    final boundary = GlobalKey();
    Future<void> capture(String name) async {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();
      if (!const bool.fromEnvironment('SIFT_PREVIEW')) return;
      await tester.runAsync(() async {
        final box =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final image = await box.toImage(pixelRatio: 1.5);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '.tools/$name.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: ProviderScope(
          overrides: [siftProvider.overrideWith((ref) => s)],
          child: const App(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pumpAndSettle();
    expect(find.byType(SiftNav), findsNothing);
    await capture('welcome');
    await tester.tap(find.byTooltip('Keep'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Swipe left to mark for deletion'),
      findsOneWidget,
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Choose gallery access'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(find.byType(SiftNav), findsOneWidget);
    await capture('home');
    for (final tab in ['Clean', 'Library', 'Settings', 'Home']) {
      if (tab == 'Settings') {
        // A page of its own, over the tabs and their bar.
        await tester.tap(
          find.descendant(
            of: find.byType(SiftNav),
            matching: find.text('Home'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
        expect(find.byType(SiftNav), findsNothing);
        expect(tester.takeException(), isNull);
        await capture(tab);
        await tester.pageBack();
        await tester.pumpAndSettle();
        continue;
      }
      await tester.tap(
        find.descendant(of: find.byType(SiftNav), matching: find.text(tab)),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (tab != 'Home') await capture(tab);
      if (tab == 'Library') {
        await tester.tap(
          find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == 'Square grid layout',
          ),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pumpAndSettle();
        final origin = tester.getTopLeft(find.byType(GridView));
        final drag = await tester.startGesture(origin + const Offset(50, 60));
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pump();
        await drag.moveTo(origin + const Offset(330, 60));
        await tester.pump();
        expect(find.text('3 selected'), findsOneWidget);
        await drag.moveTo(origin + const Offset(180, 60));
        await tester.pump();
        expect(find.text('2 selected'), findsOneWidget);
        await drag.up();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Cancel'));
        await tester.pumpAndSettle();
      }
    }
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Start sifting'));
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pumpAndSettle();
    expect(find.byType(SiftNav), findsNothing);
    await capture('session');
    await tester.tap(find.byTooltip('Save and exit'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await s.decide({
        s.media.first: Decision.trash,
        s.media[1]: Decision.trash,
      });
      await s.set('theme', 'light');
      await s.set('motion', true);
    });
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Review marked items'));
    await tester.pumpAndSettle();
    expect(find.byType(SiftNav), findsNothing);
    await capture('review');
    await tester.tap(find.text('Deselect all'));
    await tester.pumpAndSettle();
    expect(find.text('0 items'), findsOneWidget);
    await tester.tap(find.byTooltip('Select').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Delete 1 item'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(s.pending.length, 2);
    expect(s.deleted, 0);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Statistics'));
    await tester.pumpAndSettle();
    expect(find.text('2 media reviewed'), findsOneWidget);
    await capture('statistics');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(s.db.close);
  });
}
