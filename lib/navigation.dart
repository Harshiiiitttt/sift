import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'design.dart';

class SiftNav extends StatefulWidget {
  const SiftNav({super.key, required this.index, required this.select});
  final int index;
  final ValueChanged<int> select;
  @override
  State<SiftNav> createState() => _SiftNavState();
}

class _SiftNavState extends State<SiftNav> with SingleTickerProviderStateMixin {
  static const tabs = ['Home', 'Clean', 'Library', 'Settings'];
  late final motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 430),
    value: 1,
  );
  late double from = widget.index.toDouble();
  late double to = from;
  // The leading pill travels in ~230 ms, overshoots slightly, then compresses.
  double center(double t) =>
      from +
      (to - from) *
          const Cubic(.25, .66, .37, 1.13).transform((t * 1.24).clamp(0, 1));
  @override
  void didUpdateWidget(SiftNav oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      from = center(motion.value);
      to = widget.index.toDouble();
      if (context.still) {
        motion.value = 1;
      } else {
        motion.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.ink;
    final height = math.max(
      56.0,
      40 + MediaQuery.textScalerOf(context).scale(12),
    );
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: Center(
        heightFactor: 1,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 440),
          height: height + 12,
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
          child: LayoutBuilder(
            builder: (context, box) {
              final slot = box.maxWidth / 4;
              return AnimatedBuilder(
                animation: motion,
                builder: (context, _) {
                  final t = motion.value;
                  final x = center(t);
                  final stretch = math.sin(math.pi * (t * 1.55).clamp(0, 1));
                  Widget pill(double at, double width, double h, Color color) =>
                      Positioned(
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
                  return Stack(
                    children: [
                      if (t < 1)
                        pill(
                          from +
                              (to - from) * Curves.easeInOutCubic.transform(t),
                          slot,
                          height * .96,
                          colors.muted.withValues(alpha: .14),
                        ),
                      pill(
                        x,
                        slot *
                            (.98 +
                                .34 * stretch -
                                .045 * math.sin(t * math.pi * 3)),
                        height * (1 - .16 * stretch),
                        colors.lime,
                      ),
                      for (int i = 0; i < 4; i++)
                        Positioned(
                          left: i * slot,
                          top: 0,
                          width: slot,
                          height: height,
                          child: Builder(
                            builder: (context) {
                              final proximity = (1 - (i - x).abs() * 1.65)
                                  .clamp(0.0, 1.0);
                              final color = Color.lerp(
                                colors.muted,
                                colors.contrast,
                                proximity,
                              )!;
                              final pop = i == widget.index
                                  ? math.sin(t * math.pi * 2) *
                                        math.sin(t * math.pi)
                                  : 0.0;
                              return Semantics(
                                button: true,
                                selected: i == widget.index,
                                label: tabs[i],
                                excludeSemantics: true,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => widget.select(i),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Transform.translate(
                                        offset: Offset(0, -6 * pop),
                                        child: Transform.scale(
                                          scale: 1 + .16 * pop,
                                          child: CustomPaint(
                                            size: const Size.square(21),
                                            painter: _TabGlyph(
                                              i,
                                              color,
                                              i == widget.index,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          tabs[i],
                                          style: style(11, 650, color),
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
  const _TabGlyph(this.index, this.color, this.selected);

  final int index;
  final Color color;
  final bool selected;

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
  static final _edges = Path()
    ..moveTo(2.5, 12)
    ..lineTo(12, 16.8)
    ..lineTo(21.5, 12)
    ..moveTo(2.5, 16.6)
    ..lineTo(12, 21.4)
    ..lineTo(21.5, 16.6);

  static final _filledTiles = _library(0);
  static final _outlinedTiles = _library(.8);

  static Path _library(double inset) {
    final path = Path();
    for (final rect in const [
      Rect.fromLTRB(1.8, 1.8, 10.9, 13.3),
      Rect.fromLTRB(13.1, 1.8, 22.2, 8.5),
      Rect.fromLTRB(1.8, 15.5, 10.9, 22.2),
      Rect.fromLTRB(13.1, 10.7, 22.2, 22.2),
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
    final paint = Paint()
      ..color = color
      ..style = selected ? PaintingStyle.fill : PaintingStyle.stroke
      ..strokeWidth = 2.1
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    switch (index) {
      case 0:
        canvas.drawPath(_home, paint);
      case 1:
        canvas.drawPath(_layer, paint);
        canvas.drawPath(
          _edges,
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = selected ? 2.6 : 2.1,
        );
      case 2:
        canvas.drawPath(selected ? _filledTiles : _outlinedTiles, paint);
      case 3:
        canvas.drawPath(_gear, paint..strokeWidth = 1.9);
    }
  }

  @override
  bool shouldRepaint(_TabGlyph old) =>
      old.index != index || old.color != color || old.selected != selected;
}
