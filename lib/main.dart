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
import 'session.dart';
import 'browse.dart';
import 'library.dart';
import 'settings.dart';
import 'smart.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
  late final router = GoRouter(
    initialLocation: ref.read(siftProvider).flag('onboarded') ? '/home' : '/',
    routes: [
      GoRoute(path: '/', builder: (_, s) => const Welcome()),
      StatefulShellRoute.indexedStack(
        builder: (_, s, shell) => _Shell(shell),
        branches: [
          for (final e in const {
            '/home': HomePage(),
            '/clean': CleanPage(),
            '/library': LibraryPage(),
            '/settings': SettingsPage(),
          }.entries)
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: e.key,
                  builder: (_, s) =>
                      e.key == '/settings' ? e.value : Gate(child: e.value),
                ),
              ],
            ),
        ],
      ),
      GoRoute(
        path: '/months',
        builder: (_, s) => MonthsPage(yearly: s.extra == true),
      ),
      GoRoute(path: '/stats', builder: (_, s) => const StatsPage()),
      GoRoute(path: '/pending', builder: (_, s) => const PendingPage()),
      GoRoute(
        path: '/session',
        builder: (_, s) => SessionPage(s.extra! as Round),
      ),
      GoRoute(
        path: '/smart',
        builder: (_, s) => SmartPage(s.extra! as SmartMode),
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
    GestureBinding.instance.pointerRouter.addGlobalRoute(touched);
    life = AppLifecycleListener(
      onPause: () => scan.paused = true,
      onResume: () {
        scan.paused = false;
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
          child: child!,
        ),
      ),
    );
  }
}

// Holds the tabs, and decides what Back means while no page is open above them.
class _Shell extends StatefulWidget {
  const _Shell(this.shell);
  final StatefulNavigationShell shell;
  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  // Runs while a second Back would leave the app.
  Timer? leaving;
  int get index => widget.shell.currentIndex;

  @override
  void didUpdateWidget(_Shell old) {
    super.didUpdateWidget(old);
    if (old.shell.currentIndex == index) return;
    leaving?.cancel();
    leaving = null;
  }

  @override
  void dispose() {
    leaving?.cancel();
    super.dispose();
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
        body: _TabArrival(index: index, child: widget.shell),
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
            child: SiftNav(index: index, select: widget.shell.goBranch),
          ),
        ),
      ),
    ),
  );
}

// A new tab fades in from the side it lies on. The tabs themselves stay alive
// underneath, so none of them is rebuilt.
class _TabArrival extends StatefulWidget {
  const _TabArrival({required this.index, required this.child});
  final int index;
  final Widget child;
  @override
  State<_TabArrival> createState() => _TabArrivalState();
}

class _TabArrivalState extends State<_TabArrival>
    with SingleTickerProviderStateMixin {
  late final motion = AnimationController(
    vsync: this,
    duration: Motion.filter,
    value: 1,
  );
  late final arrival = CurvedAnimation(
    parent: motion,
    curve: Curves.easeOutCubic,
  );
  double from = 0;
  @override
  void didUpdateWidget(_TabArrival old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index || context.still) return;
    from = widget.index > old.index ? 16 : -16;
    motion.forward(from: 0);
  }

  @override
  void dispose() {
    arrival.dispose();
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: arrival,
    child: AnimatedBuilder(
      animation: arrival,
      child: widget.child,
      builder: (_, child) => Transform.translate(
        offset: Offset(from * (1 - arrival.value), 0),
        child: child,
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
  static const samples = ['coast', 'city', 'bridge'];
  int page = 0, trial = 0;
  bool asking = false;
  Timer? tutorialFinish;
  final decided = <Decision>[];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && context.still) setState(() => page = 1);
    });
  }

  @override
  void dispose() {
    tutorialFinish?.cancel();
    super.dispose();
  }

  void showPrivacy() {
    tutorialFinish?.cancel();
    if (!mounted || page != 1) return;
    setState(() => page = 2);
  }

  Future<void> advanceTutorial(Decision decision) async {
    if (!mounted || page != 1 || trial >= samples.length) return;
    decided.add(decision);
    setState(() => trial++);
    if (trial < samples.length) return;

    // Deck commits after the fling finishes. Remove it before fading to
    // privacy so the final photo cannot reappear during the transition.
    if (context.still) {
      showPrivacy();
    } else {
      tutorialFinish = Timer(const Duration(milliseconds: 350), showPrivacy);
    }
  }

  Future<Decision?> undoTutorial() async {
    if (!mounted || page != 1 || trial == 0 || trial >= samples.length) {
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
            1 => Column(
              key: const ValueKey(1),
              children: [
                gap,
                Padding(
                  padding: gutter,
                  child: Row(
                    children: [
                      const Mark(),
                      space,
                      Text('Sift', style: style(24, 720)),
                      const Spacer(),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: context.ink.soft,
                          foregroundColor: context.ink.text,
                          minimumSize: const Size(72, 44),
                        ),
                        onPressed: showPrivacy,
                        child: const Text('Skip'),
                      ),
                    ],
                  ),
                ),
                if (MediaQuery.sizeOf(context).height > 700) ...[
                  gap,
                  Text('Swipe. Sort. Sift.', style: style(30, 740)),
                  const SizedBox(height: 6),
                ],
                Text(
                  '${(trial + 1).clamp(1, samples.length)} / ${samples.length}',
                  style: style(13, 550, context.ink.muted),
                  semanticsLabel:
                      'Tutorial step ${(trial + 1).clamp(1, samples.length)} of ${samples.length}',
                ),
                const SizedBox(height: 12),
                const _SwipeCues(),
                Expanded(
                  child: trial == samples.length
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
                            for (int i = trial; i < samples.length; i++)
                              Image.asset(
                                'assets/${samples[i]}.jpg',
                                fit: BoxFit.cover,
                                key: ValueKey(i),
                              ),
                          ],
                          caption: switch (trial) {
                            0 => 'Swipe right to keep',
                            1 => 'Swipe left to mark for deletion',
                            2 => 'Swipe up to favourite',
                            _ => '',
                          },
                          undo: trial > 0 && trial < samples.length
                              ? undoTutorial
                              : null,
                          commit: advanceTutorial,
                          last: trial == samples.length - 1,
                          haptics: s.flag('haptic', true),
                        ),
                ),
                Padding(
                  padding: gutter,
                  child: MainButton(
                    'Continue',
                    showPrivacy,
                    icon: LucideIcons.arrowRight,
                  ),
                ),
                gap,
              ],
            ),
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
                      'Sift works offline. No accounts, uploads, or ads.',
                      textAlign: TextAlign.center,
                      style: style(16, 470, context.ink.muted),
                    ),
                    const SizedBox(height: 28),
                    for (final e in [
                      (LucideIcons.shieldCheck, '100% on-device'),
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

// What each swipe does, laid out in the direction it goes. Shown only here.
class _SwipeCues extends StatelessWidget {
  const _SwipeCues();
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    return Padding(
      padding: gutter,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (icon, swipe, result, color) in [
              (LucideIcons.arrowLeft, 'Swipe left', 'Delete', c.dangerText),
              (LucideIcons.arrowUp, 'Swipe up', 'Add to favourites', c.gold),
              (LucideIcons.arrowRight, 'Swipe right', 'Keep', c.lime),
            ])
              Expanded(
                child: MergeSemantics(
                  child: Column(
                    children: [
                      Icon(icon, size: 18, color: color),
                      const SizedBox(height: 4),
                      Text(swipe, maxLines: 1, style: style(12, 500, c.muted)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          result,
                          maxLines: 1,
                          style: style(13, 650, c.text),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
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
