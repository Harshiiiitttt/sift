// The fake player below implements the interface video_player is built on.
// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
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
import 'package:sift/library.dart';
import 'package:sift/media.dart';
import 'package:sift/session.dart';
import 'package:sift/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class Item extends Media {
  Item(int i, {bool video = false})
    : super(
        AssetEntity(
          id: '$i',
          typeInt: video ? 2 : 1,
          width: 900,
          height: 1100,
          duration: video ? 42 : 0,
          title: 'Item $i',
          relativePath: 'DCIM/Camera/',
          createDateSecond: 1766350000 - i * 1000,
        ),
        1000000 * (i + 1),
      );
  @override
  Future<Uint8List?> thumbnail(int side) async => File(
    'assets/${['coast', 'city', 'bridge'][int.parse(id) % 3]}.jpg',
  ).readAsBytesSync();
  @override
  Future<File?> file({bool original = false}) async => File('assets/coast.jpg');
}

class Items extends Gallery {
  Items(this.items);
  final List<Media> items;
  @override
  Future<GalleryResult> load({
    bool ask = false,
    void Function(List<Media>)? firstPage,
  }) async => (
    permission: PermissionState.authorized,
    media: items,
    albums: <AssetPathEntity>[],
  );
}

// Plays instantly. Each player stays at the position the test gives it.
class FakeVideo extends VideoPlayerPlatform {
  int created = 0;
  final positions = <int, Duration>{};
  final playing = <int>{};
  final disposed = <int>{};
  final seeks = <(int, Duration)>[];
  final volumes = <int, double>{};
  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    positions[++created] = Duration.zero;
    return created;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 42),
      size: const Size(90, 160),
    ),
  );
  @override
  Future<void> dispose(int playerId) async {
    playing.remove(playerId);
    disposed.add(playerId);
  }

  @override
  Future<void> play(int playerId) async => playing.add(playerId);
  @override
  Future<void> pause(int playerId) async => playing.remove(playerId);
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async =>
      volumes[playerId] = volume;
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {
    seeks.add((playerId, position));
    positions[playerId] = position;
  }

  @override
  Future<Duration> getPosition(int playerId) async => positions[playerId]!;
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(color: Colors.teal);
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    for (final (name, file) in const [
      ('Inter', 'assets/Inter.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      (
        'packages/lucide_icons_flutter/Lucide',
        'packages/lucide_icons_flutter/assets/lucide.ttf',
      ),
    ]) {
      await (FontLoader(name)..addFont(rootBundle.load(file))).load();
    }
  });

  final boundary = GlobalKey();
  Future<Sift> open(
    WidgetTester tester,
    List<Media> items, [
    Size size = const Size(390, 844),
  ]) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return (await tester.runAsync(() async {
      final s = await Sift.open(
        factory: databaseFactoryFfi,
        gallery: Items(items),
      );
      await s.refresh();
      return s;
    }))!;
  }

  Future<void> show(
    WidgetTester tester,
    Sift s,
    Widget home, {
    InkSet ink = InkSet.dark,
    double text = 1,
  }) => tester.pumpWidget(
    RepaintBoundary(
      key: boundary,
      child: ProviderScope(
        overrides: [siftProvider.overrideWith((ref) => s)],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ink.theme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
          home: home,
        ),
      ),
    ),
  );
  Future<void> work(WidgetTester tester, {bool settle = true}) async {
    for (int i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (settle) await tester.pumpAndSettle();
  }

  // Writes .tools/<name>.png when run with --dart-define=SIFT_PREVIEW=true.
  Future<void> capture(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('SIFT_PREVIEW')) return;
    await tester.runAsync(() async {
      final box =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('.tools/$name.png').writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> close(WidgetTester tester, Sift s) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(s.db.close);
  }

  for (final (ink, name) in const [
    (InkSet.dark, 'dark'),
    (InkSet.light, 'light'),
  ]) {
    testWidgets('session shows marked items once, in the top bar ($name)', (
      tester,
    ) async {
      final s = await open(tester, [for (int i = 0; i < 9; i++) Item(i)]);
      final r = (await tester.runAsync(() => s.start('Recent', s.media, 0)))!;
      await show(tester, s, SessionPage(r), ink: ink);
      await work(tester);
      expect(find.byTooltip('Review marked items'), findsOneWidget);
      expect(find.textContaining('MB'), findsOneWidget); // The caption.
      await tester.runAsync(
        () => s.decide({
          for (final m in s.media.skip(5).take(3)) m: Decision.trash,
        }),
      );
      await work(tester);
      final queue = find.byTooltip('Review marked items');
      expect(
        find.descendant(of: queue, matching: find.text('3 · 21 MB')),
        findsOneWidget,
      );
      expect(find.byType(Pill), findsNothing);
      expect(find.textContaining('estimated savings'), findsNothing);
      expect(
        find.descendant(of: find.byType(AppBar), matching: queue),
        findsOneWidget,
      );
      for (final label in [
        'Save and exit',
        'Focus mode',
        'Review marked items',
        'Undo',
        'Mark for deletion',
        'Favourite',
        'Keep',
      ]) {
        final size = tester.getSize(find.byTooltip(label));
        expect(size.width, greaterThanOrEqualTo(44), reason: label);
        expect(size.height, greaterThanOrEqualTo(44), reason: label);
      }
      expect(find.text(' · 1 / 9'), findsOneWidget);
      expect(tester.getCenter(find.byType(FittedBox).first).dy, lessThan(48));
      final title = tester
          .getRect(find.text('Recent'))
          .expandToInclude(tester.getRect(find.text(' · 1 / 9')));
      expect(title.center.dx, closeTo(195, 1));
      final meter = tester.getRect(find.byType(LinearProgressIndicator));
      expect((meter.left, meter.right, meter.height), (0, 390, 2));
      // Four circles in a centred row, with no words under them.
      final dock = [
        for (final label in ['Undo', 'Mark for deletion', 'Keep', 'Favourite'])
          tester.getRect(
            find.ancestor(
              of: find.byTooltip(label),
              matching: find.byType(IconButton),
            ),
          ),
      ];
      expect([for (final r in dock) r.width], [48, 58, 58, 48]);
      expect([for (final r in dock) r.height], [48, 58, 58, 48]);
      for (int i = 1; i < 4; i++) {
        expect(dock[i].left - dock[i - 1].right, 16);
      }
      expect((dock.first.left + dock.last.right) / 2, 195);
      for (final word in ['Undo', 'Delete', 'Favourite', 'Keep']) {
        expect(find.text(word), findsNothing);
      }
      final photo = tester.getRect(find.byType(MediaTile).last);
      // Six percent inside the 14 margins, centred.
      expect(photo.width, closeTo(362 * .94, .1));
      expect(photo.center.dx, closeTo(195, .1));
      // The photos behind are shown as they are.
      expect(
        find.descendant(
          of: find.byType(Deck),
          matching: find.byType(ColoredBox),
        ),
        findsNWidgets(3),
      );
      expect(find.text('Dec 22, 2025 · 1.0 MB · Camera'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await capture(tester, 'redesign-session-$name');
      await close(tester, s);
    });

    testWidgets('review shows square tiles and one floating pill ($name)', (
      tester,
    ) async {
      final s = await open(tester, [for (int i = 0; i < 12; i++) Item(i)]);
      await tester.runAsync(
        () => s.decide({for (final m in s.media) m: Decision.trash}),
      );
      await show(tester, s, const PendingPage(), ink: ink);
      await work(tester);
      final tile = tester.getSize(find.byType(GridView));
      final cell = (tile.width - 32 - 10) / 2;
      final grid =
          tester.widget<GridView>(find.byType(GridView)).gridDelegate
              as SliverGridDelegateWithFixedCrossAxisCount;
      expect(grid.childAspectRatio, 1);
      // Inset inside its square cell while selected.
      final media = find.byType(MediaTile).first;
      expect(tester.getRect(media).width, closeTo(cell * .95, .01));

      List<BoxDecoration> marks(String tooltip) => tester
          .widgetList<Container>(
            find.descendant(
              of: find.byTooltip(tooltip),
              matching: find.byType(Container),
            ),
          )
          .map((e) => e.decoration)
          .whereType<BoxDecoration>()
          .toList();
      expect(marks('Deselect').first.color, Colors.white);
      expect(
        tester
            .widgetList<DecoratedBox>(find.byType(DecoratedBox))
            .map((e) => e.decoration)
            .whereType<BoxDecoration>()
            .where(
              (d) =>
                  d.border is Border &&
                  (d.border! as Border).top.color.withValues(alpha: 1) ==
                      ink.coral,
            ),
        isEmpty,
      );
      await tester.tap(find.byTooltip('Deselect').first);
      await tester.pumpAndSettle();
      expect(tester.getRect(media).width, closeTo(cell, .01));
      final ring = marks('Select').single;
      expect(ring.color, isNot(Colors.white));
      expect((ring.border! as Border).top.color, Colors.white);
      expect(find.text('11 items'), findsOneWidget);
      expect(find.text('11 photos'), findsOneWidget);
      expect(find.text('Select all'), findsOneWidget);
      expect(find.text('Delete 11 items · 77.0 MB'), findsOneWidget);
      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button.style!.backgroundColor!.resolve({}), ink.danger);
      expect(tester.takeException(), isNull);
      await capture(tester, 'redesign-review-$name');
      await close(tester, s);
    });

    testWidgets('a selected library photo shrinks in its cell ($name)', (
      tester,
    ) async {
      final s = await open(tester, [for (int i = 0; i < 9; i++) Item(i)]);
      await show(tester, s, const Scaffold(body: LibraryPage()), ink: ink);
      await work(tester);
      double scale() => tester
          .widget<AnimatedScale>(
            find
                .ancestor(
                  of: find.byType(MediaTile).first,
                  matching: find.byType(AnimatedScale),
                )
                .first,
          )
          .scale;
      expect(scale(), 1);
      final full = tester.getRect(find.byType(MediaTile).first).width;
      await tester.longPress(find.byType(MediaTile).first);
      await tester.pumpAndSettle();
      expect(scale(), .93);
      expect(
        tester.getRect(find.byType(MediaTile).first).width,
        closeTo(full * .93, .01),
      );
      await capture(tester, 'redesign-library-$name');
      await close(tester, s);
    });
  }

  for (final text in [1.0, 2.0]) {
    testWidgets('narrow screens keep both pages on one line (text x$text)', (
      tester,
    ) async {
      final s = await open(tester, [
        for (int i = 0; i < 130; i++) Item(i, video: i.isOdd),
      ], const Size(320, 568));
      final r = (await tester.runAsync(() async {
        await s.decide({
          for (final m in s.media.skip(9).take(120)) m: Decision.trash,
        });
        return s.start('Recent', s.media, 0);
      }))!;
      await show(tester, s, const PendingPage(), text: text);
      await work(tester);
      final label = find.textContaining('Delete 120 items');
      expect(
        tester
            .renderObject<RenderParagraph>(
              find.descendant(of: label, matching: find.byType(RichText)),
            )
            .didExceedMaxLines,
        false,
      );
      expect(tester.getSize(find.byType(FilledButton)).height, lessThan(60));
      expect(tester.takeException(), isNull);
      await show(tester, s, SessionPage(r), text: text);
      await work(tester);
      expect(tester.takeException(), isNull);
      await capture(tester, 'redesign-narrow-$text');
      await close(tester, s);
    });
  }

  for (final (undone, reverse, still) in [
    for (final d in Decision.values)
      for (final reverse in [false, true]) (d, reverse, false),
    (Decision.star, false, true),
    (Decision.keep, false, true),
  ]) {
    testWidgets('undoing ${undone.name} returns from where it went '
        '(reverse: $reverse, still: $still)', (tester) async {
      const key = Key('card');
      await tester.pumpWidget(
        MaterialApp(
          theme: InkSet.dark.theme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!,
          ),
          home: Scaffold(
            body: Deck(
              cards: const [ColoredBox(key: key, color: Colors.blue)],
              caption: 'Photo',
              reverse: reverse,
              commit: (_) async {},
              undo: () async => undone,
            ),
          ),
        ),
      );
      final home = tester.getCenter(find.byKey(key));
      await tester.tap(find.byTooltip('Undo'));
      await tester.pump();
      final start = tester.getCenter(find.byKey(key)) - home;
      double opacity() => tester
          .widget<Opacity>(
            find
                .ancestor(of: find.byKey(key), matching: find.byType(Opacity))
                .first,
          )
          .opacity;
      if (still) {
        expect(start, Offset.zero);
      } else if (undone == Decision.star) {
        expect(start.dx, closeTo(0, .01));
        expect(start.dy, closeTo(-600 * .45, 1));
        expect(opacity(), closeTo(0, .01));
      } else {
        final fromRight = (undone == Decision.keep) != reverse;
        expect(start.dx * (fromRight ? 1 : -1), greaterThan(150));
        // Nothing on the way names the decision being taken back.
        expect(find.text('Photo'), findsOneWidget);
      }
      await tester.pump(const Duration(milliseconds: 180));
      if (!still) {
        final middle = tester.getCenter(find.byKey(key)) - home;
        expect(middle.distance, lessThan(start.distance));
      }
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.byKey(key)), home);
      expect(opacity(), 1);
    });
  }

  testWidgets('session undo reports the decision it took back', (tester) async {
    final s = await open(tester, [for (int i = 0; i < 4; i++) Item(i)]);
    final r = (await tester.runAsync(() => s.start('Recent', s.media, 0)))!;
    await show(tester, s, SessionPage(r));
    await work(tester);
    for (final d in Decision.values) {
      await tester.runAsync(() => s.decide({s.media.first: d}, round: r));
      await tester.pump();
      final deck = tester.widget<Deck>(find.byType(Deck));
      expect(await tester.runAsync(deck.undo!), d);
      expect(r.actions, isEmpty);
      await tester.pump();
    }
    await work(tester);
    await close(tester, s);
  });

  testWidgets('a video keeps its place through focus mode and fullscreen', (
    tester,
  ) async {
    final video = FakeVideo();
    final before = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = video;
    addTearDown(() => VideoPlayerPlatform.instance = before);
    final s = await open(tester, [Item(0, video: true), Item(1)]);
    final r = (await tester.runAsync(() => s.start('Recent', s.media, 0)))!;
    await show(tester, s, SessionPage(r));
    await work(tester, settle: false);
    expect(video.created, 1);
    expect(video.playing, {1});

    // Focus mode leaves the same player running.
    final card = tester.state(find.byType(InlineVideoCard));
    for (int i = 0; i < 2; i++) {
      await tester.tap(
        find.byTooltip(i == 0 ? 'Focus mode' : 'Exit focus mode'),
      );
      await work(tester, settle: false);
      expect(tester.state(find.byType(InlineVideoCard)), same(card));
      expect(video.created, 1);
      expect(video.playing, {1});
    }

    // Fullscreen plays at once, from the card's position.
    video.positions[1] = const Duration(seconds: 7);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.byType(InlineVideoCard));
    await work(tester, settle: false);
    await work(tester, settle: false);
    expect(find.byType(Movie), findsOneWidget);
    expect(video.created, 2);
    expect(video.seeks, contains((2, const Duration(seconds: 7))));
    expect(video.playing, {2});

    // Silent until asked, and silent again on request.
    expect(video.volumes[2], 0);
    expect(
      tester.getSize(find.byTooltip('Unmute')).shortestSide,
      greaterThanOrEqualTo(44),
    );
    await tester.tap(find.byTooltip('Unmute'));
    await tester.pump();
    expect(video.volumes[2], 1);
    await tester.tap(find.byTooltip('Mute'));
    await tester.pump();
    expect(video.volumes[2], 0);
    expect(find.byTooltip('Unmute'), findsOneWidget);

    // The card goes on from where the viewer stopped.
    video.positions[2] = const Duration(seconds: 19);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    await tester.pageBack();
    await work(tester, settle: false);
    await work(tester, settle: false);
    expect(find.byType(Movie), findsNothing);
    expect(video.disposed, contains(2));
    expect(video.playing.length, 1);
    expect(video.positions[video.playing.single], const Duration(seconds: 19));
    expect(tester.takeException(), isNull);
    await close(tester, s);
  });
}
