import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'design.dart';

// True while photos are being picked in the library, whose own actions then take
// the bar's place.
final selecting = ValueNotifier<bool>(false);

// What Back undoes inside a tab before it leaves it, by tab index. Each returns
// whether there was anything to undo.
final backSteps = <int, bool Function()>{};

double navHeight(BuildContext context) =>
    math.max(56.0, 40 + MediaQuery.textScalerOf(context).scale(12)) + 12;

// The floating capsule shared by the tabs and the library's actions.
class NavCapsule extends StatelessWidget {
  const NavCapsule({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final colors = context.ink;
    return Container(
      constraints: const BoxConstraints(maxWidth: 440),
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

// One continuous position in tab units. Both the pages and the pill read it.
// Only a completed journey changes the last settled tab.
class TabMotion {
  TabMotion(TickerProvider vsync, int index, {this.onChanged})
    : position = AnimationController(
        vsync: vsync,
        upperBound: 3,
        value: index.toDouble(),
      ),
      from = index.toDouble(),
      target = index,
      _settled = index;

  final AnimationController position;
  final VoidCallback? onChanged;
  double from;
  int target, _settled;
  bool dragging = false;
  bool paired = false;
  double _stretchPhase = 0;

  double get progress {
    if (!position.isAnimating || from == target) return 1;
    return ((position.value - from) / (target - from)).clamp(0.0, 1.0);
  }

  double get stretch =>
      math.sin(_stretchPhase + (math.pi - _stretchPhase) * progress);

  void glide(int index, {required bool still}) {
    // Redirect without snapping a stretched pill back to its resting width.
    _stretchPhase = math.asin(stretch);
    from = position.value;
    paired = target < 2 && index < 2 && from <= 1;
    dragging = false;
    target = index;
    // animateTo cancels the previous ticker future, including its completion.
    position
        .animateTo(
          index.toDouble(),
          duration: still ? Duration.zero : const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        )
        .then((_) {
          if (_settled == index || dragging || target != index) return;
          _settled = index;
          onChanged?.call();
        });
  }

  void dispose() => position.dispose();
}

// Only Home and Clean share a horizontal gesture. Library and Settings
// retain their own gestures and enter with a short lateral fade.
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
  final ValueChanged<int> select;
  final List<Widget> children;
  @override
  State<TabPages> createState() => _TabPagesState();
}

class _TabPagesState extends State<TabPages> {
  TabMotion get motion => widget.motion;
  double travel = 0;

  void start(DragStartDetails _) {
    if (motion.position.value > 1) return;
    motion.position.stop();
    motion.dragging = true;
    motion.paired = true;
    travel = motion.position.value;
  }

  void drag(DragUpdateDetails details) {
    if (!motion.dragging) return;
    travel = (travel - details.delta.dx / context.size!.width).clamp(0.0, 1.0);
    if (!context.still) motion.position.value = travel;
  }

  void end([DragEndDetails? details]) {
    if (!motion.dragging) return;
    motion.dragging = false;
    final velocity = -(details?.primaryVelocity ?? 0) / context.size!.width;
    final destination = details == null
        ? widget.index
        : velocity.abs() > .9
        ? (velocity > 0 ? 1 : 0)
        : travel.round();
    if (destination == widget.index) {
      motion.glide(destination, still: context.still);
    } else {
      widget.select(destination);
    }
  }

  @override
  Widget build(BuildContext context) {
    final beside = widget.index < 2;
    // An accepted drag recognizer can report an OS cancellation as a normal
    // end with zero velocity. Handle the raw event before it reaches the arena.
    return Listener(
      onPointerCancel: (_) => end(),
      child: GestureDetector(
        onHorizontalDragStart: beside ? start : null,
        onHorizontalDragUpdate: beside ? drag : null,
        onHorizontalDragEnd: beside ? end : null,
        onHorizontalDragCancel: beside ? end : null,
        excludeFromSemantics: true,
        child: AnimatedBuilder(
          animation: motion.position,
          builder: (context, _) {
            final sideBySide =
                beside &&
                motion.paired &&
                motion.position.value != widget.index;
            final arrival = sideBySide ? 1.0 : motion.progress;
            return Stack(
              fit: StackFit.expand,
              children: [
                for (final (i, page) in widget.children.indexed)
                  _page(i, page, sideBySide, arrival),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _page(int i, Widget page, bool sideBySide, double arrival) {
    final active = i == widget.index;
    final shown = active || sideBySide && i < 2;
    final dx = sideBySide
        ? i - motion.position.value
        : (motion.target - motion.from).sign * .04 * (1 - arrival);
    return Offstage(
      offstage: !shown,
      child: TickerMode(
        enabled: shown,
        child: IgnorePointer(
          ignoring: !active,
          child: FractionalTranslation(
            translation: Offset(dx, 0),
            child: Opacity(
              opacity: arrival,
              child: RepaintBoundary(child: page),
            ),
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
  static const tabs = ['Home', 'Clean', 'Library', 'Settings'];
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
          child: LayoutBuilder(
            builder: (context, box) {
              final slot = box.maxWidth / 4;
              return AnimatedBuilder(
                animation: Listenable.merge([tabsMotion.position, iconMotion]),
                builder: (context, _) {
                  final t = tabsMotion.progress;
                  final x = tabsMotion.position.value;
                  final stretch = tabsMotion.stretch;
                  // Stretch around the true center, even near the rail ends.
                  final room = 2 * math.min(x, 3 - x);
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
                      for (int i = 0; i < 4; i++)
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

class _TabGlyph extends CustomPainter {
  const _TabGlyph(this.index, this.color, this.fill, this.anim);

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
      case 3:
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
