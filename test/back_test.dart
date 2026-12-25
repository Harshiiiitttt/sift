import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sift/gallery.dart';
import 'package:sift/main.dart';
import 'package:sift/media.dart';
import 'package:sift/navigation.dart';
import 'package:sift/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final picture = File('assets/coast.jpg').readAsBytesSync();

class Item extends Media {
  Item(int i, DateTime date)
    : super(
        AssetEntity(
          id: '$i',
          typeInt: 1,
          width: 900,
          height: 1100,
          title: 'Item $i',
          createDateSecond: date.millisecondsSinceEpoch ~/ 1000,
        ),
        3000000,
      );
  @override
  Future<Uint8List?> thumbnail(int side) async => picture;
  @override
  Future<File?> file({bool original = false}) async => null;
}

class Shelf extends Gallery {
  final items = [
    for (int i = 0; i < 12; i++)
      Item(i, DateTime.now().subtract(Duration(days: 100 * i + 1))),
  ];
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
  Future<List<AssetPathEntity>> folders() async => [
    AssetPathEntity(id: 'camera', name: 'Camera'),
  ];
  @override
  Future<({AssetEntity? cover, int count})> face(AssetPathEntity path) async =>
      (cover: items.first.asset, count: 2);
  @override
  Future<Set<String>> album(AssetPathEntity path) async => {
    items[0].key,
    items[1].key,
  };
}

void main() {
  final sent = <MethodCall>[];
  late Sift s;

  Future<void> work(WidgetTester tester) async {
    for (int i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  Future<void> launch(WidgetTester tester) async {
    sent.clear();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      sent.add(call);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(() async {
      sqfliteFfiInit();
      final s = await Sift.open(factory: databaseFactoryFfi, gallery: Shelf());
      await s.set('onboarded', true);
      return s;
    }))!;
    addTearDown(s.db.close);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [siftProvider.overrideWith((ref) => s)],
        child: const App(),
      ),
    );
    await work(tester);
  }

  bool exited() => sent.any((c) => c.method == 'SystemNavigator.pop');
  int tab(WidgetTester tester) =>
      tester.widget<SiftNav>(find.byType(SiftNav)).index;
  Future<void> to(WidgetTester tester, String name) async {
    await tester.tap(
      find.descendant(of: find.byType(SiftNav), matching: find.text(name)),
    );
    await work(tester);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await work(tester);
  }

  const warning = 'Press back again to exit';

  testWidgets('back unwinds the tab it is on and never changes tab', (
    tester,
  ) async {
    await launch(tester);
    // Android is told that the app will take Back, even at the very start.
    expect(
      sent
          .lastWhere(
            (c) => c.method == 'SystemNavigator.setFrameworkHandlesBack',
          )
          .arguments,
      true,
    );
    await tester.tap(find.text('Memories'));
    await tester.pumpAndSettle();
    expect(find.text('Sift memories'), findsOneWidget);
    await to(tester, 'Clean');
    await tester.tap(find.byTooltip('Settings'));
    await work(tester);
    expect(find.text('Protected albums'), findsOneWidget);
    // Back closes Settings and leaves its tab alone.
    await back(tester);
    expect(find.text('Protected albums'), findsNothing);
    expect(find.text(warning), findsNothing);
    expect(tab(tester), 1);
    await to(tester, 'Library');

    await tester.ensureVisible(find.text('Albums'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Albums'));
    await work(tester);
    await tester.tap(find.text('Camera'));
    await work(tester);
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'item 1');
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(MediaTile).first);
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);

    await back(tester);
    expect(find.text('1 selected'), findsNothing);
    expect(find.text('1'), findsOneWidget);
    await back(tester); // Out of the album, which also drops its search.
    expect(find.text('1 album'), findsOneWidget);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('0 albums'), findsOneWidget);
    await back(tester);
    expect(find.text('1 album'), findsOneWidget);
    expect(tester.testTextInput.hasAnyClients, false);
    await back(tester);
    expect(find.text('12'), findsOneWidget);
    expect(tab(tester), 2);
    expect(find.text(warning), findsNothing);
    // Nothing is left to undo here, whichever tabs came before.
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(warning), findsOneWidget);
    expect(tab(tester), 2);
    expect(exited(), false);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    // Changing tab by hand starts the count again.
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 300));
    await to(tester, 'Home');
    expect(find.text('Sift memories'), findsOneWidget);
    await back(tester);
    expect(find.text('Start sifting'), findsOneWidget);
    expect(exited(), false);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text(warning), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(warning), findsOneWidget);
    expect(
      tester.getBottomLeft(find.text(warning)).dy,
      lessThan(tester.getTopLeft(find.text('Library')).dy),
    );
    expect(exited(), false);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(exited(), true);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the warning runs out, and pages and sheets close first', (
    tester,
  ) async {
    await launch(tester);
    await tester.binding.handlePopRoute();
    // Its two seconds start once it has slid in.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 2100));
    await tester.pumpAndSettle();
    expect(find.text(warning), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(warning), findsOneWidget);
    expect(exited(), false);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text(warning), findsNothing);

    await tester.tap(find.text('All months'));
    await work(tester);
    expect(find.text('Months'), findsOneWidget);
    await tester.tap(find.byTooltip('Filter progress'));
    await tester.pumpAndSettle();
    expect(find.text('Unfinished'), findsOneWidget);
    await back(tester);
    expect(find.text('Unfinished'), findsNothing);
    expect(find.text('Months'), findsOneWidget);
    await back(tester);
    expect(find.text('Months'), findsNothing);
    expect(find.text(warning), findsNothing);

    // Coming home by hand leaves nothing to go back through.
    await to(tester, 'Clean');
    await to(tester, 'Home');
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tab(tester), 0);
    expect(find.text(warning), findsOneWidget);
    expect(exited(), false);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });
}
