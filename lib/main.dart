import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'design.dart';
import 'navigation.dart';
import 'deck.dart';
import 'store.dart';
import 'review.dart';
import 'session.dart';
import 'statistics.dart';
import 'browse.dart';
import 'library.dart';
import 'settings.dart';
import 'smart.dart';
import 'sharing.dart';
import 'telemetry.dart';
import 'tutorial.dart';

final _sinceStart = Stopwatch();

Future<void> main() async {
  _sinceStart.start();
  WidgetsFlutterBinding.ensureInitialized();
  watchErrors();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Inter',
    ], await rootBundle.loadString('assets/Inter-OFL.txt'));
    yield LicenseEntryWithLineBreaks([
      'Sample photos • Flutter',
    ], await rootBundle.loadString('assets/Flutter-LICENSE'));
  });
  await launch();
}

Future<void> launch() async {
  try {
    final model = await Sift.open();
    runApp(
      ProviderScope(
        overrides: [siftProvider.overrideWith((ref) => model)],
        child: const App(),
      ),
    );
  } catch (_) {
    runApp(
      MaterialApp(
        theme: InkSet.dark.theme(),
        home: Scaffold(
          body: Message(
            'Storage unavailable',
            'Check free space and try opening your local history again.',
            action: MainButton('Retry', launch),
          ),
        ),
      ),
    );
  }
}

class App extends ConsumerStatefulWidget {
  const App({super.key});
  @override
  ConsumerState<App> createState() => _AppState();
}

class _AppState extends ConsumerState<App> {
  static const tabs = ['/home', '/clean', '/library'];
  late final router = GoRouter(
    initialLocation: ref.read(siftProvider).flag('onboarded') ? '/home' : '/',
    observers: [FromTop(), if (Telemetry.address.isNotEmpty) PageWatch()],
    routes: [
      GoRoute(path: '/', builder: (_, s) => const Welcome()),
      StatefulShellRoute(
        builder: (_, s, shell) => _Shell(shell),
        navigatorContainerBuilder: (context, shell, children) {
          final owner = context.findAncestorStateOfType<_ShellState>()!;
          return TabPages(
            index: shell.currentIndex,
            motion: owner.tabs,
            select: owner.select,
            children: children,
          );
        },
        branches: [
          for (final e in const {
            '/home': HomePage(),
            '/clean': CleanPage(),
            '/library': LibraryPage(),
          }.entries)
            StatefulShellBranch(
              // A drag shows the page beside before it has been chosen.
              preload: true,
              routes: [
                GoRoute(
                  path: e.key,
                  builder: (_, s) =>
                      Gate(child: TabTop(tabs.indexOf(e.key), child: e.value)),
                ),
              ],
            ),
        ],
      ),
      GoRoute(
        path: '/settings',
        pageBuilder: (_, s) =>
            SlidePage(key: s.pageKey, child: const SettingsPage()),
      ),
      GoRoute(
        path: '/months',
        pageBuilder: (_, s) => SlidePage(
          key: s.pageKey,
          child: MonthsPage(yearly: s.extra == true),
        ),
      ),
      GoRoute(
        path: '/stats',
        pageBuilder: (_, s) =>
            SlidePage(key: s.pageKey, child: const StatsPage()),
      ),
      GoRoute(
        path: '/pending',
        pageBuilder: (_, s) =>
            SlidePage(key: s.pageKey, child: const PendingPage()),
      ),
      GoRoute(
        path: '/session',
        pageBuilder: (context, s) =>
            sessionRoute(context, s.pageKey, s.extra! as Round),
      ),
      GoRoute(
        path: '/smart',
        pageBuilder: (_, s) =>
            SlidePage(key: s.pageKey, child: SmartPage(s.extra! as SmartMode)),
      ),
    ],
  );
  late final AppLifecycleListener life;
  Timer? debounce;
  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.imageCache.maximumSizeBytes = 48 * 1024 * 1024;
    final scan = ref.read(siftProvider).discovery;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) scan.start();
    });
    final telemetry = ref.read(siftProvider).telemetry..begin();
    if (_sinceStart.isRunning) {
      WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) {
        telemetry.measureOnce('startup', _sinceStart.elapsedMilliseconds);
        _sinceStart.stop();
      });
    }
    GestureBinding.instance.pointerRouter.addGlobalRoute(touched);
    life = AppLifecycleListener(
      onPause: () {
        scan.paused = true;
        ref.read(siftProvider).telemetry.flush();
      },
      onResume: () {
        scan.paused = false;
        scan.wake();
        refresh();
      },
    );
    PhotoManager.addChangeCallback(changed);
    if (ref.read(siftProvider).flag('onboarded')) {
      scheduleMicrotask(() {
        if (mounted) unawaited(ref.read(siftProvider).refresh());
      });
    }
  }

  // Background scanning gives way whenever the screen is in use.
  void touched(PointerEvent _) => ref.read(siftProvider).discovery.touch();
  void changed(MethodCall event) => refresh();
  void refresh() {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 450), () {
      final s = ref.read(siftProvider);
      if (s.flag('onboarded') && !s.deleting) s.refresh();
    });
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(touched);
    PhotoManager.removeChangeCallback(changed);
    if (PhotoManager.notifyingOfChange) {
      unawaited(PhotoManager.stopChangeNotify());
    }
    debounce?.cancel();
    life.dispose();
    router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(
      siftProvider.select((s) => s.prefs['theme'] ?? 'dark'),
    );
    final reduced = ref.watch(siftProvider.select((s) => s.flag('motion')));
    return MaterialApp.router(
      title: 'Sift',
      debugShowCheckedModeBanner: false,
      theme: InkSet.light.theme(),
      darkTheme: InkSet.dark.theme(),
      themeMode: ThemeMode.values.byName(theme),
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: reduced || MediaQuery.disableAnimationsOf(context),
        ),
        // Screens without an app bar also need readable status icons.
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: context.ink.overlay,
          // A list still gliding is as much in use as one under a finger.
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (_) {
              ref.read(siftProvider).discovery.touch();
              return false;
            },
            child: child!,
          ),
        ),
      ),
    );
  }
}

// Holds the tabs, and decides what Back means while no page is open above them.
class _Shell extends ConsumerStatefulWidget {
  const _Shell(this.shell);
  final StatefulNavigationShell shell;
  @override
  ConsumerState<_Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<_Shell>
    with SingleTickerProviderStateMixin {
  // A page goes back to its top once it is out of sight, however it was left,
  // so that it is there from the first moment it comes into view again.
  late final TabMotion tabs = TabMotion(this, index)
    ..rested = () => toTop(restartingTabs(except: tabs.target));
  // Runs while a second Back would leave the app.
  Timer? leaving;
  int get index => widget.shell.currentIndex;

  @override
  void didUpdateWidget(_Shell old) {
    super.didUpdateWidget(old);
    if (old.shell.currentIndex == index) return;
    // Buttons on a page can open another tab without going through [select].
    if (tabs.target != index) tabs.glide(index, still: context.still);
    leaving?.cancel();
    leaving = null;
  }

  @override
  void dispose() {
    leaving?.cancel();
    tabs.dispose();
    super.dispose();
  }

  // Every tap and finished swipe arrives here once. The tick and the movement
  // answer at once, and neither waits for the page or for the other.
  void select(int to, {double velocity = 0}) {
    final changed = to != tabs.target;
    if (changed && ref.read(siftProvider).flag('haptic', true)) {
      HapticFeedback.selectionClick();
    }
    if (changed || tabs.dragging) {
      tabs.glide(to, still: context.still, velocity: velocity);
    }
    // The tab already open, or one caught before it was out of sight.
    // Coming back to the library leaves it where it was.
    if (!changed || to != libraryTab) {
      toTop(tabTops[to] ?? const {}, smooth: !context.still);
    }
    if (changed) widget.shell.goBranch(to);
  }

  // Back undoes steps within the current tab only. Other tabs are places of
  // their own, not steps on the way here.
  void back() {
    if (backSteps[index]?.call() ?? false) return;
    if (leaving?.isActive ?? false) {
      SystemNavigator.pop();
      return;
    }
    const pause = Duration(seconds: 2);
    leaving = Timer(pause, () {});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Press back again to exit'),
          duration: pause,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) back();
    },
    // Each tab has a navigator of its own, which reports that it has nothing to
    // pop. Android would then close the app without asking the shell.
    child: NotificationListener<NavigationNotification>(
      onNotification: (notice) {
        if (notice.canHandlePop) return false;
        const NavigationNotification(canHandlePop: true).dispatch(context);
        return true;
      },
      child: Scaffold(
        extendBody: true,
        body: widget.shell,
        // Its animation must not repaint the page behind it.
        bottomNavigationBar: RepaintBoundary(
          child: ValueListenableBuilder(
            valueListenable: selecting,
            // Hidden in place, so the page keeps its bottom padding.
            builder: (context, hidden, child) => IgnorePointer(
              ignoring: hidden,
              child: ExcludeSemantics(
                excluding: hidden,
                child: AnimatedOpacity(
                  opacity: hidden ? 0 : 1,
                  duration: context.time(Motion.filter),
                  child: child,
                ),
              ),
            ),
            child: SiftNav(index: index, select: select, motion: tabs),
          ),
        ),
      ),
    ),
  );
}

class Welcome extends ConsumerStatefulWidget {
  const Welcome({super.key});
  @override
  ConsumerState<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends ConsumerState<Welcome> {
  int page = 0, trial = 0;
  bool asking = false;
  Timer? tutorialFinish;
  final decided = <Decision>[];
  // How far the front photo has been dragged towards a decision.
  final dragged = ValueNotifier<double>(0);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final lesson in Lesson.values) {
        precacheImage(lesson.image, context);
      }
      if (context.still) setState(() => page = 1);
    });
  }

  @override
  void dispose() {
    tutorialFinish?.cancel();
    dragged.dispose();
    super.dispose();
  }

  void showPrivacy() {
    tutorialFinish?.cancel();
    if (!mounted || page != 1) return;
    setState(() => page = 2);
  }

  Future<void> advanceTutorial(Decision decision) async {
    if (!mounted || page != 1 || trial >= Lesson.values.length) return;
    decided.add(decision);
    setState(() => trial++);
    if (trial < Lesson.values.length) return;

    // Deck commits after the fling finishes. Remove it before fading to
    // privacy so the final photo cannot reappear during the transition.
    if (context.still) {
      showPrivacy();
    } else {
      tutorialFinish = Timer(const Duration(milliseconds: 350), showPrivacy);
    }
  }

  Future<Decision?> undoTutorial() async {
    if (!mounted || page != 1 || trial == 0 || trial >= Lesson.values.length) {
      return null;
    }
    setState(() => trial--);
    return decided.removeLast();
  }

  Future<void> enter(bool ask) async {
    if (asking) return;
    setState(() => asking = true);
    final s = ref.read(siftProvider);
    if (!s.flag('onboarded')) await s.set('onboarded', true);
    unawaited(s.refresh(ask: ask));
    if (mounted) context.go('/home');
  }

  // Three practice photos on the same deck and buttons as a real session. They
  // are the app's own pictures, and nothing here reaches the gallery.
  Widget tutorial(BuildContext context, Sift s) {
    const lessons = Lesson.values;
    final reverse = s.flag('reverse');
    final lesson = lessons[trial.clamp(0, lessons.length - 1)];
    return Column(
      key: const ValueKey(1),
      children: [
        const SizedBox(height: 6),
        TutorialHeader(trial, showPrivacy),
        const SizedBox(height: 14),
        TutorialCue(lesson, reverse: reverse),
        const SizedBox(height: 6),
        Expanded(
          child: trial == lessons.length
              ? Center(
                  child: Icon(
                    LucideIcons.circleCheck,
                    color: context.ink.lime,
                    size: 56,
                    semanticLabel: 'Tutorial complete',
                  ),
                )
              : Deck(
                  cards: [
                    for (int i = trial; i < lessons.length; i++)
                      Stack(
                        key: ValueKey(i),
                        fit: StackFit.expand,
                        children: [
                          Image(
                            image: lessons[i].image,
                            fit: BoxFit.cover,
                            excludeFromSemantics: true,
                          ),
                          if (i == trial)
                            GestureGuide(lessons[i].way(reverse), dragged),
                        ],
                      ),
                  ],
                  // The words above say it instead.
                  caption: '',
                  spread: 1,
                  suggested: lesson.decision,
                  progress: dragged,
                  reverse: reverse,
                  ratio: s.swipeRatio,
                  undo: trial > 0 ? undoTutorial : null,
                  commit: advanceTutorial,
                  last: trial == lessons.length - 1,
                  haptics: s.flag('haptic', true),
                ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: MainButton(
            'Continue',
            showPrivacy,
            icon: LucideIcons.arrowRight,
          ),
        ),
        const SizedBox(height: 10),
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.4,
          child: Text(
            'Practice photos only',
            style: style(13, 480, context.ink.muted),
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(siftProvider);
    final splash = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Mark(size: 82),
        Text('Sift', style: style(46, 760)),
        gap,
        Text('Swipe. Sort. Sift.', style: style(16, 500, context.ink.muted)),
      ],
    );
    return Scaffold(
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: Duration(milliseconds: context.still ? 0 : 250),
          child: switch (page) {
            0 => Center(
              key: const ValueKey(0),
              child: context.still
                  ? splash
                  : splash
                        .animate(
                          onComplete: (_) {
                            if (mounted && page == 0) setState(() => page = 1);
                          },
                        )
                        .fadeIn(duration: 400.ms)
                        .slideY(
                          begin: .08,
                          curve: Curves.easeOutCubic,
                          duration: 570.ms,
                        ),
            ),
            1 => tutorial(context, s),
            _ => Center(
              key: const ValueKey(2),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(26),
                child: Column(
                  children: [
                    Panel(
                      radius: 32,
                      padding: const EdgeInsets.all(26),
                      child: Icon(
                        LucideIcons.lockKeyhole,
                        color: context.ink.lime,
                        size: 47,
                      ),
                    ),
                    const SizedBox(height: 25),
                    Text(
                      'Your gallery stays\non your phone.',
                      textAlign: TextAlign.center,
                      style: style(32, 740),
                    ),
                    gap,
                    Text(
                      s.telemetry.available
                          ? 'Sift works offline. No accounts or ads, and your photos are never uploaded.'
                          : 'Sift works offline. No accounts, uploads, or ads.',
                      textAlign: TextAlign.center,
                      style: style(16, 470, context.ink.muted),
                    ),
                    const SizedBox(height: 28),
                    for (final e in [
                      (
                        LucideIcons.shieldCheck,
                        s.telemetry.available
                            ? 'Photos checked on-device'
                            : '100% on-device',
                      ),
                      (LucideIcons.circleCheck, 'Safe deletion review'),
                      (LucideIcons.sparkles, 'Smart duplicate & blur scans'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Panel(
                          radius: 18,
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              Icon(e.$1, color: context.ink.lime, size: 22),
                              space,
                              Expanded(
                                child: Text(e.$2, style: style(16, 540)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    gap,
                    Text(
                      'Swipe left to mark an item. Restore it any time before confirming deletion.',
                      textAlign: TextAlign.center,
                      style: style(14, 460, context.ink.muted),
                    ),
                    const SizedBox(height: 30),
                    MainButton(
                      'Choose gallery access',
                      asking ? null : () => enter(true),
                    ),
                    gap,
                    Center(
                      child: TextButton(
                        onPressed: asking ? null : () => enter(false),
                        child: const Text('Decide later'),
                      ),
                    ),
                    if (s.telemetry.available)
                      TextButton(
                        onPressed: asking ? null : () => showSharing(context),
                        child: Text(
                          'Help improve Sift (optional)',
                          style: style(13.5, 520, context.ink.muted),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          },
        ),
      ),
    );
  }
}

class Gate extends ConsumerWidget {
  const Gate({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(siftProvider.select((s) => (s.permission, s.loading, s.error)));
    final s = ref.read(siftProvider);
    if ((s.access || s.loading || s.permission == null) && s.error == null) {
      return child;
    }
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: gutter,
          child: Panel(
            padding: EdgeInsets.zero,
            child: Message(
              'Choose your photos',
              s.error ??
                  'Allow gallery access to start cleaning. Your choices and photos stay on this device.',
              action: Column(
                children: [
                  MainButton('Allow access', () => s.refresh(ask: true)),
                  TextButton(
                    onPressed: PhotoManager.openSetting,
                    child: const Text('Open system settings'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
