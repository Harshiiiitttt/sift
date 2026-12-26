import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'design.dart';
import 'icons.dart';

// True while photos are being picked in the library, whose own actions then take
// the bar's place.
final selecting = ValueNotifier<bool>(false);

// What Back undoes inside a tab before it leaves it, by tab index. Each returns
// whether there was anything to undo.
final backSteps = <int, bool Function()>{};

// What scrolls in each tab, by tab index. A tab opens at its top, except for
// the library, which stays at the photos it was left at.
final tabTops = <int, Set<ScrollController>>{};
const libraryTab = 2;
Iterable<ScrollController> restartingTabs({int? except}) => [
  for (final MapEntry(key: tab, value: lists) in tabTops.entries)
    if (tab != libraryTab && tab != except) ...lists,
];

// Takes lists back to their top, at once or in one smooth movement.
void toTop(Iterable<ScrollController> lists, {bool smooth = false}) {
  for (final list in lists) {
    for (final at in list.positions.toList()) {
      if (!at.hasPixels || !at.hasContentDimensions) continue;
      final top = at.minScrollExtent;
      if (at.pixels == top) continue;
      if (!smooth) {
        at.jumpTo(top);
        continue;
      }
      // From far down only the last stretch is played. The rest would pass too
      // quickly to be seen, and yet have every photo on the way loaded.
      final near = top + 2.5 * at.viewportDimension;
      if (at.pixels > near) at.jumpTo(near);
      at.animateTo(top, duration: Motion.toTop, curve: Curves.easeOutCubic);
    }
  }
}

// Lends a tab's own list to [tabTops].
class TabTop extends StatefulWidget {
  const TabTop(this.tab, {super.key, required this.child});
  final int tab;
  final Widget child;
  @override
  State<TabTop> createState() => _TabTopState();
}

class _TabTopState extends State<TabTop> {
  ScrollController? list;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final now = PrimaryScrollController.maybeOf(context);
    if (now == list) return;
    tabTops[widget.tab]?.remove(list);
    if (now != null) (tabTops[widget.tab] ??= {}).add(now);
    list = now;
  }

  @override
  void dispose() {
    tabTops[widget.tab]?.remove(list);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// Has a page start from its top when the page above it leaves. This runs as
// the leaving begins, so the page is already there in its first frame. Sheets,
// dialogs and the photo viewer lie over a page without leaving it, and the
// viewer's photo has to fly back to where it was.
class FromTop extends NavigatorObserver {
  void _uncover(Route<dynamic>? gone, Route<dynamic>? page) {
    if (gone is! PageRoute || !gone.opaque || gone.fullscreenDialog) return;
    if (page is! ModalRoute) return;
    void rewind() {
      final inside = page.subtreeContext;
      final list = inside == null || !inside.mounted
          ? null
          : PrimaryScrollController.maybeOf(inside);
      toTop([?list, ...restartingTabs()]);
    }

    // Pages the router takes away go while others are being built.
    SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks
        ? SchedulerBinding.instance.addPostFrameCallback((_) => rewind())
        : rewind();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _uncover(route, previousRoute);
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _uncover(route, previousRoute);
  @override
  void didStartUserGesture(
    Route<dynamic> route,
    Route<dynamic>? previousRoute,
  ) => _uncover(route, previousRoute);
}

double navHeight(BuildContext context) =>
    math.max(56.0, 40 + MediaQuery.textScalerOf(context).scale(12)) + 12;

// The floating capsule shared by the tabs and the library's actions.
class NavCapsule extends StatelessWidget {
  const NavCapsule({super.key, required this.child, this.width = 440});
  final Widget child;
  // As wide as it gets, on screens with the room.
  final double width;
  @override
  Widget build(BuildContext context) {
    final colors = context.ink;
    return Container(
      constraints: BoxConstraints(maxWidth: width),
      height: navHeight(context),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(80),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .15),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(80),
        border: Border.all(color: colors.line),
      ),
      child: child,
    );
  }
}

// One continuous position in tab units, read by both the pages and the pill.
//
// The pages lie side by side on a strip, normally in tab order. A tap that
// skips a tab lays just the two ends next to each other, so the one between
// never comes into view, while the pill still travels past it.
class TabMotion {
  TabMotion(TickerProvider vsync, int index)
    : position = AnimationController(
        vsync: vsync,
        upperBound: _natural.length - 1,
        value: index.toDouble(),
      ),
      from = index.toDouble(),
      target = index;

  static const _natural = [0, 1, 2];
  final AnimationController position;
  double from;
  // The tab last chosen, which the pill is on or on its way to.
  int target;
  bool dragging = false;
  // Called once the pages have come to rest and only one is on screen.
  VoidCallback? rested;
  double _stretchPhase = 0;
  List<int> _strip = _natural;
  double _viewFrom = 0, _viewTo = 0, _held = 0;

  double get progress {
    if (!position.isAnimating || from == target) return 1;
    return ((position.value - from) / (target - from)).clamp(0.0, 1.0);
  }

  double get stretch =>
      math.sin(_stretchPhase + (math.pi - _stretchPhase) * progress);

  // Where on the strip the screen is.
  double get _view => identical(_strip, _natural)
      ? position.value
      : dragging
      ? (position.value - _strip.first) / (_strip.last - _strip.first)
      : _viewFrom + (_viewTo - _viewFrom) * progress;

  // How many widths a page is from the middle, or null when it takes no part.
  double? offsetOf(int tab) {
    final slot = _strip.indexOf(tab);
    return slot < 0 ? null : slot - _view;
  }

  // Moves on from wherever everything is now. A [velocity] in tabs a second,
  // left by a finger, carries over into the movement.
  void glide(int index, {required bool still, double velocity = 0}) {
    // Redirect without snapping a stretched pill back to its resting width.
    _stretchPhase = math.asin(stretch.clamp(0.0, 1.0));
    final x = position.value;
    final here = x.round();
    var view = _view;
    if (identical(_strip, _natural) &&
        (x - here).abs() < .001 &&
        (index - here).abs() > 1) {
      _strip = here < index ? [here, index] : [index, here];
      view = here < index ? 0 : 1;
    } else if (!_strip.contains(index)) {
      // The skipped tab was chosen on the way past. It joins at the side the
      // pill is heading for, because its own place is no longer there.
      if (index > x) {
        _strip = [..._strip, index];
      } else {
        _strip = [index, ..._strip];
        view++;
      }
    }
    _viewFrom = view;
    _viewTo = _strip.indexOf(index).toDouble();
    from = x;
    dragging = false;
    target = index;
    // Cancels the previous ticker future, including its completion.
    final run = velocity == 0 || still
        ? position.animateTo(
            index.toDouble(),
            duration: still ? Duration.zero : Motion.tab,
            curve: Curves.easeOutCubic,
          )
        : position.animateWith(_Settle(x, index.toDouble(), velocity));
    run.then((_) {
      if (dragging || target != index) return;
      _strip = _natural;
      rested?.call();
    });
  }

  // Hands the pages to a finger, unless they are between places on the strip
  // that do not follow the order of the tabs.
  bool grab() {
    for (int i = 1; i < _strip.length; i++) {
      if (_strip[i] < _strip[i - 1]) return false;
    }
    _held = _view;
    position.stop();
    return dragging = true;
  }

  double _tabAt(double slot) {
    final i = slot.floor().clamp(0, _strip.length - 2);
    return _strip[i] + (_strip[i + 1] - _strip[i]) * (slot - i);
  }

  void pull(double widths, {required bool still}) {
    _held = (_held + widths).clamp(0.0, _strip.length - 1.0);
    if (!still) position.value = _tabAt(_held);
  }

  // The tab to land on for a finger lifted at [velocity] widths a second.
  int landing(double velocity) =>
      _strip[velocity.abs() > .9
          ? (velocity > 0 ? _held.ceil() : _held.floor())
          : _held.round()];
  // The same velocity in tabs, which are further apart when one is skipped.
  double paced(double velocity) =>
      velocity * (_strip.last - _strip.first) / (_strip.length - 1);

  void dispose() => position.dispose();
}

// A spring with no bounce, which stops where it first arrives.
class _Settle extends Simulation {
  _Settle(this.from, this.to, double velocity)
    : spring = SpringSimulation(
        SpringDescription.withDampingRatio(mass: 1, stiffness: 420),
        from,
        to,
        velocity,
        tolerance: const Tolerance(distance: .0005, velocity: .01),
      );
  final double from, to;
  final SpringSimulation spring;
  @override
  double x(double time) {
    if (spring.isDone(time)) return to;
    final x = spring.x(time);
    return from < to ? math.min(x, to) : math.max(x, to);
  }

  @override
  double dx(double time) => isDone(time) ? 0 : spring.dx(time);
  @override
  bool isDone(double time) => x(time) == to;
}

typedef TabSelect = void Function(int index, {double velocity});

// The tabs, side by side. They follow a finger sideways, and gestures inside a
// page that claim the same finger go first.
class TabPages extends StatefulWidget {
  const TabPages({
    super.key,
    required this.index,
    required this.motion,
    required this.select,
    required this.children,
  });
  final int index;
  final TabMotion motion;
  final TabSelect select;
  final List<Widget> children;
  @override
  State<TabPages> createState() => _TabPagesState();
}

class _TabPagesState extends State<TabPages> {
  TabMotion get motion => widget.motion;
  final fingers = <int>{};
  // A pinch keeps the pages still until every finger has lifted.
  bool pinched = false;

  void down(PointerDownEvent e) {
    fingers.add(e.pointer);
    if (fingers.length < 2) return;
    pinched = true;
    end();
  }

  void up(PointerEvent e) {
    fingers.remove(e.pointer);
    if (fingers.isEmpty) pinched = false;
  }

  void start(DragStartDetails _) {
    // Photos being picked stay with their own tab, whose bar is hidden.
    if (!pinched && !selecting.value) motion.grab();
  }

  void drag(DragUpdateDetails details) {
    if (!motion.dragging) return;
    motion.pull(-details.delta.dx / context.size!.width, still: context.still);
  }

  void end([DragEndDetails? details]) {
    if (!motion.dragging) return;
    final speed = -(details?.primaryVelocity ?? 0) / context.size!.width;
    final to = details == null ? motion.target : motion.landing(speed);
    final velocity = motion.paced(speed);
    if (to == motion.target) {
      motion.glide(to, still: context.still, velocity: velocity);
    } else {
      widget.select(to, velocity: velocity);
    }
  }

  @override
  Widget build(BuildContext context) {
    // An accepted drag recognizer can report an OS cancellation as a normal
    // end with zero velocity. Handle the raw event before it reaches the arena.
    return Listener(
      onPointerDown: down,
      onPointerUp: up,
      onPointerCancel: (e) {
        up(e);
        end();
      },
      child: GestureDetector(
        onHorizontalDragStart: start,
        onHorizontalDragUpdate: drag,
        onHorizontalDragEnd: end,
        onHorizontalDragCancel: end,
        excludeFromSemantics: true,
        child: AnimatedBuilder(
          animation: motion.position,
          builder: (context, _) => Stack(
            fit: StackFit.expand,
            children: [
              for (final (i, page) in widget.children.indexed) _page(i, page),
            ],
          ),
        ),
      ),
    );
  }

  Widget _page(int i, Widget page) {
    final active = i == widget.index;
    final offset = context.still ? null : motion.offsetOf(i);
    // The next page is laid out as soon as it is chosen, just out of view.
    final shown = active || offset != null && offset.abs() < .999;
    return Offstage(
      offstage: !shown,
      child: TickerMode(
        enabled: shown,
        child: IgnorePointer(
          ignoring: !active,
          child: FractionalTranslation(
            translation: Offset(shown ? offset ?? 0 : 0, 0),
            child: RepaintBoundary(child: page),
          ),
        ),
      ),
    );
  }
}

class SiftNav extends StatefulWidget {
  const SiftNav({
    super.key,
    required this.index,
    required this.select,
    this.motion,
  });
  final TabMotion? motion;
  final int index;
  final ValueChanged<int> select;
  @override
  State<SiftNav> createState() => _SiftNavState();
}

class _SiftNavState extends State<SiftNav> with TickerProviderStateMixin {
  static const tabs = ['Home', 'Clean', 'Library'];
  static const _slot = 94.0;
  // Isolated previews of the bar have no shell to own its motion.
  TabMotion? local;
  TabMotion get tabsMotion =>
      widget.motion ?? (local ??= TabMotion(this, widget.index));
  // Plays the new tab's own icon movement, a little longer than the pill's.
  late final iconMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
    value: 1,
  );
  @override
  void didUpdateWidget(SiftNav oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    local?.glide(widget.index, still: context.still);
    if (context.still) {
      iconMotion.value = 1;
    } else {
      iconMotion.forward(from: 0);
    }
  }

  @override
  void dispose() {
    iconMotion.dispose();
    local?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.ink;
    final height = navHeight(context) - 12;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: Center(
        heightFactor: 1,
        child: NavCapsule(
          width: _slot * tabs.length + 12,
          child: LayoutBuilder(
            builder: (context, box) {
              final slot = box.maxWidth / tabs.length;
              return AnimatedBuilder(
                animation: Listenable.merge([tabsMotion.position, iconMotion]),
                builder: (context, _) {
                  final t = tabsMotion.progress;
                  final x = tabsMotion.position.value;
                  final stretch = tabsMotion.stretch;
                  // Stretch around the true center, even near the rail ends.
                  final room = 2 * math.min(x, tabs.length - 1 - x);
                  final width = math.min(.98 + .28 * stretch, 1 + room);
                  Widget pill(
                    String id,
                    double at,
                    double width,
                    double h,
                    Color color,
                  ) => Positioned(
                    key: ValueKey(id),
                    left: ((at + .5) * slot - width * .5).clamp(
                      0,
                      box.maxWidth - width,
                    ),
                    top: (height - h) / 2,
                    width: width,
                    height: h,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(height),
                      ),
                    ),
                  );
                  // Keep decoration out of the tab list, and key every child:
                  // a held tap must never be handed to a neighbouring tab.
                  return Stack(
                    children: [
                      Positioned.fill(
                        key: const ValueKey('decoration'),
                        child: IgnorePointer(
                          child: Stack(
                            children: [
                              if (t < 1)
                                pill(
                                  'trail',
                                  x - (x - tabsMotion.from) * (1 - t),
                                  slot,
                                  height * .96,
                                  // Fades under the pill as it arrives.
                                  colors.muted.withValues(
                                    alpha:
                                        .16 * ((1 - t) / .14).clamp(0.0, 1.0),
                                  ),
                                ),
                              pill(
                                'pill',
                                x,
                                slot * width,
                                height * (1 - .09 * stretch),
                                colors.lime,
                              ),
                            ],
                          ),
                        ),
                      ),
                      for (int i = 0; i < tabs.length; i++)
                        Positioned(
                          key: ValueKey('tab-$i'),
                          left: i * slot,
                          top: 0,
                          width: slot,
                          height: height,
                          child: Builder(
                            builder: (context) {
                              final proximity = (1 - (i - x).abs() * 1.65)
                                  .clamp(0.0, 1.0);
                              final active = i == widget.index;
                              // Crossing a tab en route shouldn't select it.
                              final fill =
                                  active ||
                                      tabsMotion.dragging ||
                                      i == tabsMotion.from.round()
                                  ? proximity
                                  : 0.0;
                              final lift = active && !context.still
                                  ? math.sin(math.pi * iconMotion.value) *
                                        proximity
                                  : 0.0;
                              final color = Color.lerp(
                                colors.muted,
                                colors.contrast,
                                proximity,
                              )!;
                              return Semantics(
                                button: true,
                                selected: i == widget.index,
                                label: tabs[i],
                                onTap: () => widget.select(i),
                                excludeSemantics: true,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => widget.select(i),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Transform.translate(
                                        offset: Offset(0, -1.6 * lift),
                                        child: CustomPaint(
                                          size: const Size.square(23),
                                          painter: _TabGlyph(
                                            i,
                                            color,
                                            fill,
                                            active ? iconMotion.value : 1,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          tabs[i],
                                          style: style(
                                            12,
                                            active ? 650 : 550,
                                            color,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

// The way into Settings from a page's top bar. The gear turns as it is tapped.
class SettingsButton extends StatefulWidget {
  const SettingsButton({super.key, required this.haptics});
  final bool haptics;
  @override
  State<SettingsButton> createState() => _SettingsButtonState();
}

class _SettingsButtonState extends State<SettingsButton>
    with SingleTickerProviderStateMixin {
  late final turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
    value: 1,
  );
  bool open = false;

  Future<void> tap() async {
    // A second quick tap must not open it twice.
    if (open) return;
    open = true;
    if (widget.haptics) HapticFeedback.selectionClick();
    if (!context.still) turn.forward(from: 0);
    await context.push('/settings');
    open = false;
  }

  @override
  void dispose() {
    turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RoundButton(
    quiet: true,
    tooltip: 'Settings',
    onPressed: tap,
    icon: RepaintBoundary(
      child: AnimatedBuilder(
        animation: turn,
        builder: (context, _) {
          final theme = IconTheme.of(context);
          return CustomPaint(
            size: Size.square(theme.size!),
            painter: _TabGlyph(_TabGlyph.gear, theme.color!, 0, turn.value),
          );
        },
      ),
    ),
  );
}

// Opens Statistics. The icon gives under the finger, then its columns ripple
// while the page is already on its way in.
class StatsButton extends StatefulWidget {
  const StatsButton({super.key, required this.haptics, this.dot = false});
  final bool haptics, dot;
  @override
  State<StatsButton> createState() => _StatsButtonState();
}

class _StatsButtonState extends State<StatsButton>
    with SingleTickerProviderStateMixin {
  late final play = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
    value: 1,
  );
  bool open = false, down = false;

  void press(bool value) {
    if (down != value) setState(() => down = value);
  }

  Future<void> tap() async {
    // A second quick tap must not open it twice.
    if (open) return;
    open = true;
    if (widget.haptics) HapticFeedback.selectionClick();
    if (!context.still) play.forward(from: 0);
    await context.push('/stats');
    open = false;
  }

  @override
  void dispose() {
    play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => press(true),
    onPointerUp: (_) => press(false),
    onPointerCancel: (_) => press(false),
    child: RoundButton(
      quiet: true,
      tooltip: 'Statistics',
      dot: widget.dot,
      onPressed: tap,
      icon: AnimatedScale(
        scale: down && !context.still ? .84 : 1,
        duration: context.time(down ? Motion.press : Motion.spring),
        curve: down ? Curves.easeOut : Curves.easeOutBack,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: play,
            builder: (context, _) {
              final theme = IconTheme.of(context);
              return CustomPaint(
                size: Size.square(theme.size!),
                painter: BarsIcon(theme.color!, play.value),
              );
            },
          ),
        ),
      ),
    ),
  );
}

class _TabGlyph extends CustomPainter {
  const _TabGlyph(this.index, this.color, this.fill, this.anim);

  // Drawn in the top bars rather than for a tab.
  static const gear = 3;
  final int index;
  final Color color;
  // 0 is the idle outline and 1 the solid active shape.
  final double fill;
  // The icon's own movement when chosen. It rests at 1.
  final double anim;

  // Cache both silhouettes so the pill animation only updates the paint.
  static final _home = Path()
    ..moveTo(2.2, 11)
    ..quadraticBezierTo(2.2, 9.6, 3.3, 8.7)
    ..lineTo(10.4, 2.8)
    ..quadraticBezierTo(12, 1.5, 13.6, 2.8)
    ..lineTo(20.7, 8.7)
    ..quadraticBezierTo(21.8, 9.6, 21.8, 11)
    ..lineTo(21.8, 19.4)
    ..quadraticBezierTo(21.8, 22, 19.2, 22)
    ..lineTo(15, 22)
    ..lineTo(15, 16.8)
    ..arcToPoint(
      const Offset(9, 16.8),
      radius: const Radius.circular(3),
      clockwise: false,
    )
    ..lineTo(9, 22)
    ..lineTo(4.8, 22)
    ..quadraticBezierTo(2.2, 22, 2.2, 19.4)
    ..close();

  static final _layer = Path()
    ..moveTo(10.9, 2.5)
    ..quadraticBezierTo(12, 2, 13.1, 2.5)
    ..lineTo(21.3, 6.6)
    ..quadraticBezierTo(22.7, 7.4, 21.3, 8.2)
    ..lineTo(13.1, 12.3)
    ..quadraticBezierTo(12, 12.8, 10.9, 12.3)
    ..lineTo(2.7, 8.2)
    ..quadraticBezierTo(1.3, 7.4, 2.7, 6.6)
    ..close();
  static final _midEdge = Path()
    ..moveTo(2.5, 12)
    ..lineTo(12, 16.8)
    ..lineTo(21.5, 12);
  static final _botEdge = Path()
    ..moveTo(2.5, 16.6)
    ..lineTo(12, 21.4)
    ..lineTo(21.5, 16.6);

  static final _filledTiles = _library(0);
  static final _outlinedTiles = _library(.8);

  // [left] and [right] are where the upper tile of each column ends.
  static Path _library(double inset, [double left = 13.3, double right = 8.5]) {
    final path = Path();
    for (final rect in [
      Rect.fromLTRB(1.8, 1.8, 10.9, left),
      Rect.fromLTRB(13.1, 1.8, 22.2, right),
      Rect.fromLTRB(1.8, left + 2.2, 10.9, 22.2),
      Rect.fromLTRB(13.1, right + 2.2, 22.2, 22.2),
    ]) {
      path.addRRect(
        RRect.fromRectAndRadius(
          rect.deflate(inset),
          const Radius.circular(2.5),
        ),
      );
    }
    return path;
  }

  static final _gear = _settings();
  static Path _settings() {
    final path = Path()..fillType = PathFillType.evenOdd;
    for (int tooth = 0; tooth < 8; tooth++) {
      final angle = tooth * math.pi / 4;
      Offset point(double radius, double delta) =>
          const Offset(12, 12) + Offset.fromDirection(angle + delta, radius);
      final start = point(8.2, -.24);
      if (tooth == 0) path.moveTo(start.dx, start.dy);
      void curve(Offset control, Offset end) =>
          path.quadraticBezierTo(control.dx, control.dy, end.dx, end.dy);
      curve(point(8.2, -.17), point(9.5, -.16));
      curve(point(10.5, -.15), point(10.5, -.07));
      curve(point(10.6, 0), point(10.5, .07));
      curve(point(10.5, .15), point(9.5, .16));
      curve(point(8.2, .17), point(8.2, .24));
      curve(point(8.3, math.pi / 8), point(8.2, math.pi / 4 - .24));
    }
    return path
      ..close()
      ..addOval(Rect.fromCircle(center: Offset(12, 12), radius: 3.7));
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final solid = Paint()..color = color.withValues(alpha: color.a * fill);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    void shape(Path outline, Path body, double width) {
      if (fill > 0) canvas.drawPath(body, solid);
      if (fill < 1) {
        canvas.drawPath(outline, stroke..strokeWidth = width * (1 - fill));
      }
    }

    final moving = anim > 0 && anim < 1;
    // Half a wave, up and back, over part of the movement.
    double wave(double from, double length) =>
        moving ? math.sin(math.pi * ((anim - from) / length).clamp(0, 1)) : 0;
    void about(
      Offset pivot, {
      double y = 0,
      double degrees = 0,
      double sx = 1,
      double sy = 1,
    }) {
      canvas.translate(pivot.dx, pivot.dy + y);
      canvas.rotate(degrees * math.pi / 180);
      canvas.scale(sx, sy);
      canvas.translate(-pivot.dx, -pivot.dy);
    }

    switch (index) {
      case 0:
        if (moving) _hop(about);
        shape(_home, _home, 2.1);
      case 1:
        final width = 2.1 + .5 * fill;
        // The layers part like an accordion, one after another.
        final top = math.pow(wave(0, .78), .85).toDouble();
        canvas.save();
        about(const Offset(12, 8), y: -4 * top, degrees: -4.5 * top);
        shape(_layer, _layer, 2.1);
        canvas.restore();
        for (final (edge, y) in [
          (_midEdge, -1.5 * wave(.1, .78)),
          (_botEdge, 1.7 * wave(.2, .78)),
        ]) {
          canvas.save();
          canvas.translate(0, y);
          canvas.drawPath(edge, stroke..strokeWidth = width);
          canvas.restore();
        }
      case 2:
        if (!moving) {
          shape(_outlinedTiles, _filledTiles, 2.1);
          break;
        }
        // The tall and short tiles trade places, then snap back.
        final swap = anim < .38
            ? Curves.easeOutCubic.transform(anim / .38)
            : 1 - Curves.easeOutBack.transform((anim - .38) / .62);
        final left = (13.3 + (8.2 - 13.3) * swap).clamp(7.4, 14.4);
        final right = (8.5 + (13.6 - 8.5) * swap).clamp(7.4, 14.4);
        final lift = wave(0, .85);
        about(
          const Offset(12, 12),
          y: -2.4 * lift,
          degrees: -4 * wave(0, .65),
          sx: 1 + .08 * lift,
          sy: 1 + .08 * lift,
        );
        shape(_library(.8, left, right), _library(0, left, right), 2.1);
      case gear:
        if (moving) {
          final scale = anim < .2
              ? _mix(1, .86, anim / .2)
              : anim < .6
              ? _mix(.86, 1.09, Curves.easeOutCubic.transform((anim - .2) / .4))
              : _mix(1.09, 1, Curves.easeInOut.transform((anim - .6) / .4));
          about(
            const Offset(12, 12),
            // Two of its eight teeth, so it ends looking as it rests.
            degrees: 90 * Curves.easeOutBack.transform(anim),
            sx: scale,
            sy: scale,
          );
        }
        shape(_gear, _gear, 1.9);
    }
  }

  static double _mix(double a, double b, double t) => a + (b - a) * t;

  // The house crouches, springs up, and settles on its base.
  void _hop(
    void Function(
      Offset pivot, {
      double y,
      double degrees,
      double sx,
      double sy,
    })
    about,
  ) {
    const crouch = (y: 0.0, degrees: -4.0, sx: 1.14, sy: .84);
    const leap = (y: -3.5, degrees: 3.5, sx: .92, sy: 1.11);
    const rest = (y: 0.0, degrees: 0.0, sx: 1.0, sy: 1.0);
    final (a, b, t) = anim < .26
        ? (rest, crouch, Curves.easeOutCubic.transform(anim / .26))
        : anim < .6
        ? (crouch, leap, Curves.easeOutCubic.transform((anim - .26) / .34))
        : (leap, rest, Curves.easeOutBack.transform((anim - .6) / .4));
    about(
      const Offset(12, 20),
      y: _mix(a.y, b.y, t),
      degrees: _mix(a.degrees, b.degrees, t),
      sx: _mix(a.sx, b.sx, t),
      sy: _mix(a.sy, b.sy, t),
    );
  }

  @override
  bool shouldRepaint(_TabGlyph old) =>
      old.index != index ||
      old.color != color ||
      old.fill != fill ||
      old.anim != anim;
}
