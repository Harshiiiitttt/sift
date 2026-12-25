// Dedicated emulator target. Never imported by lib/main.dart.
import 'dart:async';
import 'dart:developer';
import 'dart:io';
import 'package:sqflite/sqflite.dart';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sift/main.dart';
import 'package:sift/discovery.dart';
import 'package:sift/navigation.dart';
import 'package:sift/store.dart';
import 'package:sift/session.dart';
import 'package:sift/deck.dart';
import 'package:sift/design.dart';

final binding = WidgetsFlutterBinding.ensureInitialized();
final frames = <ui.FrameTiming>[];
final watch = Stopwatch();
int pointer = 0;
void mark(String name) {
  final ms = watch.elapsedMicroseconds / 1000;
  Timeline.instantSync(name, arguments: {'ms': ms});
  debugPrint('SIFT_PERF $name ms=$ms rss=${ProcessInfo.currentRss}');
}

Element? find(bool Function(Widget) predicate) {
  Element? result;
  void visit(Element e) {
    if (result != null) return;
    if (predicate(e.widget)) {
      result = e;
      return;
    }
    e.visitChildren(visit);
  }

  visit(binding.rootElement!);
  return result;
}

Future<void> waitFor(bool Function() ready) async {
  final timeout = Stopwatch()..start();
  while (!ready()) {
    if (timeout.elapsed.inSeconds > 100) throw StateError('profile timeout');
    await binding.endOfFrame;
  }
}

Future<void> gesture(Offset p, {bool drag = false}) async {
  final id = ++pointer;
  binding.handlePointerEvent(
    PointerDownEvent(pointer: id, position: p, timeStamp: watch.elapsed),
  );
  if (drag) {
    for (int i = 0; i < 10; i++) {
      await binding.endOfFrame;
      p += const Offset(16, 0);
      binding.handlePointerEvent(
        PointerMoveEvent(
          pointer: id,
          position: p,
          delta: const Offset(16, 0),
          timeStamp: watch.elapsed,
        ),
      );
    }
  }
  binding.handlePointerEvent(
    PointerUpEvent(pointer: id, position: p, timeStamp: watch.elapsed),
  );
}

// Taps through what Home offers, slowly and then quicker than it can settle.
Future<void> switching() async {
  final bar = find((w) => w is SlideSwitch);
  if (bar == null) return mark('home-switch-missing');
  final labels = (bar.widget as SlideSwitch).labels;
  mark('home-switch-${labels.join("/").replaceAll(" ", "_")}');
  for (final (name, pause) in [('settled', 900), ('rapid', 110)]) {
    await Future<void>.delayed(const Duration(seconds: 2));
    frames.clear();
    final times = <int>[];
    for (int i = 1; i <= 12; i++) {
      final box =
          find((w) => w is SlideSwitch)!.findRenderObject()! as RenderBox;
      final t = Stopwatch()..start();
      await gesture(
        box.localToGlobal(
          Offset(
            box.size.width * (i % labels.length + .5) / labels.length,
            box.size.height / 2,
          ),
        ),
      );
      await binding.endOfFrame;
      times.add(t.elapsedMicroseconds);
      await Future<void>.delayed(Duration(milliseconds: pause));
    }
    await Future<void>.delayed(const Duration(seconds: 1));
    debugPrint('SIFT_PERF home-switch-$name first-frame=${times.join(",")}');
    report('home-switch-$name');
  }
}

void report(String name) {
  for (final part in [true, false]) {
    final data =
        frames
            .map(
              (f) => (part ? f.buildDuration : f.rasterDuration).inMicroseconds,
            )
            .toList()
          ..sort();
    if (data.isNotEmpty) {
      debugPrint(
        'SIFT_PERF $name ${part ? "ui" : "raster"} frames=${data.length} p50=${data[data.length ~/ 2]} p95=${data[(data.length * .95).floor()]} over16=${data.where((x) => x > 16667).length}',
      );
    }
  }
}

// Steady finger scrolling, with no fling, so every run covers the same rows.
Future<void> scroll(String name) async {
  final view = binding.platformDispatcher.views.first;
  final size = view.physicalSize / view.devicePixelRatio;
  await Future<void>.delayed(const Duration(seconds: 1));
  frames.clear();
  final timer = Stopwatch()..start();
  for (int pass = 0; pass < 8; pass++) {
    final id = ++pointer;
    var p = Offset(size.width / 2, size.height * .72);
    binding.handlePointerEvent(
      PointerDownEvent(pointer: id, position: p, timeStamp: watch.elapsed),
    );
    for (int i = 0; i < 24; i++) {
      await binding.endOfFrame;
      p += const Offset(0, -14);
      binding.handlePointerEvent(
        PointerMoveEvent(
          pointer: id,
          position: p,
          delta: const Offset(0, -14),
          timeStamp: watch.elapsed,
        ),
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 120));
    binding.handlePointerEvent(
      PointerUpEvent(pointer: id, position: p, timeStamp: watch.elapsed),
    );
  }
  debugPrint('SIFT_PERF $name total=${timer.elapsedMilliseconds}ms');
  await Future<void>.delayed(const Duration(seconds: 1));
  report(name);
}

Future<void> main() async {
  if (!const bool.fromEnvironment('SIFT_BENCH')) {
    throw StateError('Only use on a disposable benchmark device');
  }
  watch.start();
  binding.addTimingsCallback(frames.addAll);
  FlutterError.onError = (e) =>
      debugPrint('BENCH_ERROR ${e.exception}\n${e.stack}');
  final s = await Sift.open(
    factory: databaseFactory,
    path: '${await getDatabasesPath()}/sift-performance.db',
  );
  s.addListener(
    () => debugPrint(
      'BENCH_STATE ${s.permission} ${s.media.length} ${s.error} ${s.loading}',
    ),
  );
  // Keep background scanning busy throughout, as on a first launch.
  await s.db.delete('scans');
  // Start a fresh run without resuming the previous benchmark's short queue.
  s.rounds.clear();
  // Simulate an onboarded user with OS access granted via adb.
  s.prefs['onboarded'] = true;
  mark('db');
  runApp(
    ProviderScope(
      overrides: [siftProvider.overrideWith((ref) => s)],
      child: const App(),
    ),
  );
  await binding.endOfFrame;
  mark('first');
  await waitFor(
    () =>
        s.access &&
        s.media.isNotEmpty &&
        find((w) => w is Text && w.data == 'Start sifting') != null,
  );
  mark('actionable');
  await waitFor(() => !s.loading);
  mark('indexed-${s.media.length}');
  await Future<void>.delayed(const Duration(seconds: 5));
  await switching();
  int home = 0, library = 0;
  for (final i in [1, 2, 0, 2, 1, 0]) {
    final bar = find((w) => w is SiftNav)!;
    final box = bar.findRenderObject()! as RenderBox;
    final p = box.localToGlobal(Offset(box.size.width / 2 + (i - 1) * 94, 32));
    final t = Stopwatch()..start();
    await gesture(p);
    await waitFor(() => find((w) => w is SiftNav && w.index == i) != null);
    await binding.endOfFrame;
    mark('nav-$i-${t.elapsedMicroseconds}');
    await Future<void>.delayed(const Duration(milliseconds: 650));
    if (i == 0 && home++ == 1) {
      await scroll('home');
      final list = find((w) => w is Scrollable && w.controller == null);
      ((list as StatefulElement?)?.state as ScrollableState?)?.position.jumpTo(
        0,
      );
      await binding.endOfFrame;
    }
    if (i == 2 && library++ == 0) await scroll('library');
  }
  final start =
      find((w) => w is Text && w.data == 'Start sifting')!.findRenderObject()!
          as RenderBox;
  await gesture(start.localToGlobal(start.size.center(Offset.zero)));
  await waitFor(() => find((w) => w is SessionPage) != null);
  await Future<void>.delayed(const Duration(seconds: 2));
  frames.clear();
  final times = <int>[];
  mark('swiping');
  for (int i = 0; i < 12; i++) {
    final r = s.rounds.first;
    final before = r.count;
    final box = find((w) => w is Deck)!.findRenderObject()! as RenderBox;
    final t = Stopwatch()..start();
    await gesture(box.localToGlobal(box.size.center(Offset.zero)), drag: true);
    await waitFor(() => r.count > before);
    times.add(t.elapsedMicroseconds);
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  await Future<void>.delayed(const Duration(seconds: 2));
  debugPrint('SIFT_PERF times=${times.join(",")}');
  report('swipe');
  mark('swipes-finished');
  final owner = Object();
  final scan = s.discovery;
  final timer = Stopwatch()..start();
  scan.watch(owner, SmartMode.duplicates);
  bool found() =>
      scan.groups[SmartMode.duplicates]!.values.any((g) => g.length > 1);
  await waitFor(() => found() || !scan.busy(SmartMode.duplicates));
  mark(
    'duplicates-found-${found()}-${timer.elapsedMilliseconds}ms-scanning-${scan.busy(SmartMode.duplicates)}',
  );
  scan.leave(owner);
  mark('done');
}
