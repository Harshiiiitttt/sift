import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_drawing/path_drawing.dart';
import 'design.dart';
import 'gallery.dart';
import 'media.dart';
import 'store.dart';
import 'totals.dart';

// SVG path data in a 48 × 48 viewBox, parsed once. The lid rotates about
// its left hinge and the check reveals along the length of the stroke.
class ActionGlyph extends CustomPainter {
  const ActionGlyph(this.color, {this.lid = 0, this.check = 0});
  final Color color;
  final double lid, check;
  static final _can = parseSvgPathData(
    'M9 16 L12 39 Q12.5 43 17 43 H31 Q35.5 43 36 39 L39 16 M20 21 L21 35 M28 21 L27 35',
  );
  static final _lid = parseSvgPathData(
    'M5 11 H43 M17 11 V8 Q17 5 20 5 H28 Q31 5 31 8 V11',
  );
  static final _tick = parseSvgPathData(
    'M6 25 L18 37 L42 11',
  ).computeMetrics().first;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48, size.height / 48);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 3.6;
    if (check > 0) {
      pen.strokeWidth = 5;
      canvas.drawPath(
        _tick.extractPath(0, _tick.length * check.clamp(0, 1)),
        pen,
      );
    } else {
      canvas.drawPath(_can, pen);
      canvas.translate(7, 11 - 3 * lid);
      canvas.rotate(-.53 * lid);
      canvas.translate(-7, -11);
      canvas.drawPath(_lid, pen);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ActionGlyph old) =>
      old.color != color || old.lid != lid || old.check != check;
}

// Storage used before and after a cleanup, on one bar.
class BeforeAfter extends StatelessWidget {
  const BeforeAfter(this.before, this.after, {super.key});
  final int before, after;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    // Add decimals when a small saving would round to the same figure.
    int digits = 1;
    while (digits < 3 && bytes(before, digits) == bytes(after, digits)) {
      digits++;
    }
    Widget label(String name, Widget value) => Flexible(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$name  ', style: style(12, 480, c.muted)),
            value,
          ],
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            label('Before', Text(bytes(before, digits), style: style(12, 620))),
            label(
              'After',
              TweenAnimationBuilder<double>(
                tween: Tween(begin: before + .0, end: after + .0),
                duration: context.time(Motion.storage),
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => Text(
                  bytes(v.round(), digits),
                  semanticsLabel: bytes(after, digits),
                  style: style(12, 620, c.leafText).copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ExcludeSemantics(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 1, end: before <= 0 ? 1 : after / before),
            duration: context.time(Motion.progress),
            curve: Curves.easeOutCubic,
            builder: (_, v, _) => ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: ColoredBox(
                color: c.coral,
                child: SizedBox(
                  height: 7,
                  width: double.infinity,
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    // Keep even a small saving visible.
                    widthFactor: v == 1 ? 1 : v.clamp(0.0, .985),
                    child: ColoredBox(color: c.lime),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class DeletionStatus extends StatefulWidget {
  const DeletionStatus(
    this.items,
    this.confirmed,
    this.done,
    this.delta,
    this.dismiss, {
    super.key,
    this.before = 0,
    this.milestone = 0,
  });
  final List<Media> items;
  final MediaTotals confirmed;
  final bool done;
  final int? delta;
  // Gallery size before this deletion, and a milestone it passed, if any.
  final int before, milestone;
  final VoidCallback dismiss;
  @override
  State<DeletionStatus> createState() => _DeletionStatusState();
}

class _DeletionStatusState extends State<DeletionStatus>
    with TickerProviderStateMixin {
  late final sample = List.generate(
    math.min(widget.items.length, 10),
    (i) => MediaTile(
      widget.items[i *
          widget.items.length ~/
          math.min(widget.items.length, 10)],
      radius: 7,
      duration: false,
    ),
  );
  late final flight = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 720 + sample.length * 145),
  );
  late final finish = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 570),
  );
  bool get success =>
      widget.done && widget.confirmed.count == widget.items.length;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.still) {
      flight.value = 1;
      if (widget.done) finish.value = 1;
    } else if (widget.done && finish.isDismissed) {
      finish.forward();
    } else if (flight.isDismissed) {
      flight.forward();
    }
  }

  @override
  void didUpdateWidget(DeletionStatus old) {
    super.didUpdateWidget(old);
    if (widget.done && !old.done) {
      flight.stop();
      if (context.still) {
        finish.value = 1;
      } else {
        finish.forward();
      }
    }
  }

  @override
  void dispose() {
    flight.dispose();
    finish.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.confirmed;
    final still = context.still;
    final delta = widget.delta;
    return Center(
      child: SingleChildScrollView(
        padding: gutter,
        child: Column(
          children: [
            SizedBox(
              height: 220,
              child: AnimatedBuilder(
                animation: Listenable.merge([flight, finish]),
                builder: (context, _) {
                  final f = finish.value;
                  final t =
                      flight.value +
                      (1 - flight.value) *
                          (success ? (f * 3).clamp(0, 1) : 0.0);
                  final morph = success
                      ? ((f - .36) / .64).clamp(0.0, 1.0)
                      : 0.0;
                  final impact = still
                      ? 0.0
                      : math.sin(t * sample.length * math.pi * 2) *
                            math.sin(t * math.pi);
                  final color = Color.lerp(
                    context.ink.coral,
                    context.ink.lime,
                    morph,
                  )!;
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      if (!still && t < 1 && (!widget.done || success))
                        for (int i = 0; i < sample.length; i++) flying(i, t),
                      Transform.translate(
                        offset: Offset(impact * 2, 48 + impact * 4),
                        child: Transform.rotate(
                          angle: .045 * impact,
                          child: Transform.scale(
                            scale:
                                1 +
                                .06 * impact +
                                .14 * math.sin(morph * math.pi),
                            child: Container(
                              padding: const EdgeInsets.all(19),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: context.ink.surface,
                                boxShadow: [
                                  if (morph > 0)
                                    BoxShadow(
                                      color: color.withValues(
                                        alpha: .24 * morph,
                                      ),
                                      blurRadius: 28,
                                    ),
                                ],
                              ),
                              child: CustomPaint(
                                size: const Size.square(62),
                                painter: ActionGlyph(
                                  color,
                                  lid: still
                                      ? 0
                                      : (t * 5).clamp(0, 1) *
                                            (1 - (f * 3).clamp(0, 1)),
                                  check: morph,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            if (!widget.done) const LinearProgressIndicator(),
            gap,
            Semantics(
              liveRegion: true,
              child: Text(
                !widget.done
                    ? 'Waiting for gallery confirmation…'
                    : success
                    ? 'Deletion confirmed'
                    : result.count == 0
                    ? 'No deletions confirmed'
                    : '${result.count} of ${widget.items.length} deleted',
                textAlign: TextAlign.center,
                style: style(24, 710),
              ),
            ),
            if (widget.done && result.count > 0) ...[
              gap,

              SizedBox(
                width: double.infinity,
                child: Panel(
                  radius: 24,
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    children: [
                      Text(
                        result.weight,
                        style: style(38, 760, context.ink.lime),
                      ),
                      Text(
                        '${result.types} deleted',
                        textAlign: TextAlign.center,
                      ),
                      if (widget.before > 0 && result.size > 0) ...[
                        gap,
                        BeforeAfter(
                          widget.before,
                          math.max(0, widget.before - result.size),
                        ),
                      ],
                      if (widget.milestone > 0) ...[
                        gap,
                        TweenAnimationBuilder<double>(
                          tween: Tween(begin: .85, end: 1),
                          duration: context.time(Motion.badge),
                          curve: Curves.easeOutBack,
                          builder: (_, v, child) =>
                              Transform.scale(scale: v, child: child),
                          child: Pill(
                            'Milestone reached · ${milestoneLabel(widget.milestone)} freed',
                            lime: true,
                            icon: LucideIcons.award,
                          ),
                        ),
                      ],
                      if (delta != null) ...[
                        gap,
                        Pill(
                          'Device free space · ${delta < 0 ? "−" : "+"}${bytes(delta.abs())}',
                          lime: true,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              gap,
              Text(
                'System trash and other activity can affect available space.',
                style: style(14, 460, context.ink.muted),
                textAlign: TextAlign.center,
              ),
            ],
            if (widget.done && !success) ...[
              gap,
              const Text(
                'Check the remaining items before trying again.',
                textAlign: TextAlign.center,
              ),
            ],
            gap,
            if (widget.done)
              MainButton(success ? 'Done' : 'Back to review', widget.dismiss),
          ],
        ),
      ),
    );
  }

  Widget flying(int i, double t) {
    final p = ((t * (720 + sample.length * 145) - i * 145) / 720).clamp(
      0.0,
      1.0,
    );
    if (p >= 1 || p == 0) return const SizedBox.shrink();
    final q = Curves.easeInCubic.transform(p);
    return Transform.translate(
      offset: Offset(((i * 71) % 203 - 100) * (1 - q), -71 + 119 * q),
      child: Transform.rotate(
        angle: (i.isEven ? 1 : -1) * (.08 + .35 * p),
        child: Transform.scale(
          scale: 1 - q,
          child: SizedBox.square(dimension: 53, child: sample[i]),
        ),
      ),
    );
  }
}
