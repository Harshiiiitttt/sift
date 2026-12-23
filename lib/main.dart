import 'dart:async';
import 'package:flutter/foundation.dart';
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
        builder: (_, s, shell) => Scaffold(
          body: shell,
          bottomNavigationBar: SiftNav(
            index: shell.currentIndex,
            select: (index) => shell.goBranch(index),
          ),
        ),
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
        child: child!,
      ),
    );
  }
}

class Welcome extends ConsumerStatefulWidget {
  const Welcome({super.key});
  @override
  ConsumerState<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends ConsumerState<Welcome> {
  int page = 0, trial = 0;
  bool asking = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && context.still) setState(() => page = 1);
    });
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
    const samples = ['coast', 'city', 'bridge'];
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
                Padding(
                  padding: gutter,
                  child: Row(
                    children: [
                      const Mark(),
                      space,
                      Text('Sift', style: style(24, 720)),
                      const Spacer(),
                      TextButton(
                        onPressed: () => setState(() => page = 2),
                        child: const Text('Skip'),
                      ),
                    ],
                  ),
                ),
                if (MediaQuery.sizeOf(context).height > 530) ...[
                  gap,
                  Text('Swipe. Sort. Sift.', style: style(30, 740)),
                  const SizedBox(height: 6),
                ],
                Expanded(
                  child: Deck(
                    cards: [
                      for (int i = 0; i < 3; i++)
                        Image.asset(
                          'assets/${samples[(i + trial) % 3]}.jpg',
                          fit: BoxFit.cover,
                          key: ValueKey(i + trial),
                        ),
                    ],
                    caption: switch (trial) {
                      0 => 'Swipe right to keep',
                      1 => 'Swipe left to mark for deletion',
                      2 => 'Swipe up to favourite',
                      _ => 'Try another swipe or continue',
                    },
                    undo: trial > 0
                        ? () async => setState(() => trial--)
                        : null,
                    commit: (d) async => setState(() => trial++),
                    haptics: s.flag('haptic', true),
                  ),
                ),
                Padding(
                  padding: gutter,
                  child: MainButton(
                    'Continue',
                    () => setState(() => page = 2),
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      LucideIcons.lockKeyhole,
                      color: context.ink.lime,
                      size: 46,
                    ),
                    const SizedBox(height: 28),
                    Text(
                      'Your gallery stays\non your phone.',
                      style: style(33, 740),
                    ),
                    gap,
                    Text(
                      'Sift works offline. No account, uploads or ads. Choose the photos and videos you want to organise.',
                      style: style(16, 460, context.ink.muted),
                    ),
                    gap,
                    Text(
                      'Swiping left only marks an item. You can restore it at any time before you confirm deletion.',
                      style: style(16, 460, context.ink.muted),
                    ),
                    const SizedBox(height: 40),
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
    );
  }
}
