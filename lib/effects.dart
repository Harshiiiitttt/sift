import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'design.dart';
import 'gallery.dart';
import 'store.dart';
import 'totals.dart';

// What a deletion actually removed, shown once the gallery has answered.
class DeletionStatus extends StatefulWidget {
  const DeletionStatus(
    this.items,
    this.confirmed,
    this.delta,
    this.dismiss, {
    super.key,
    this.before = 0,
    this.total = 0,
    this.milestone = 0,
    this.remaining = false,
    this.haptics = false,
  });
  final List<Media> items;
  final MediaTotals confirmed;
  // Change in the device's free space, when it could be read.
  final int? delta;
  // Gallery size before this deletion, everything freed so far with it, and a
  // milestone it passed, if any.
  final int before, total, milestone;
  // Whether anything is still waiting in the queue.
  final bool remaining, haptics;
  final VoidCallback dismiss;
  @override
  State<DeletionStatus> createState() => _DeletionStatusState();
}

class _DeletionStatusState extends State<DeletionStatus>
    with SingleTickerProviderStateMixin {
  // One timeline, in milliseconds. The ring draws and fills, three bars become
  // a check, the figure rolls in, the bar gives up its space, then the ledger.
  static const _length = 1700;
  static const _roll = 320, _stagger = 55, _turn = 780;
  late final story = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _length),
  );
  late final bar = _part(760, 1320, Curves.easeInOutCubic);
  late final freed = _part(1120, 1380);
  late final button = _part(1420, _length);
  bool settled = false;

  Animation<double> _part(
    int from,
    int to, [
    Curve curve = Curves.easeOutCubic,
  ]) => story.drive(
    CurveTween(curve: Interval(from / _length, to / _length, curve: curve)),
  );

  @override
  void initState() {
    super.initState();
    story.addListener(settle);
  }

  // A light tap as the figure comes to rest.
  void settle() {
    if (settled || story.value * _length < _roll + _turn + 2 * _stagger) return;
    settled = true;
    if (widget.haptics && widget.confirmed.count > 0) {
      HapticFeedback.lightImpact();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.still) {
      story.value = 1;
    } else if (story.isDismissed) {
      story.forward();
    }
  }

  @override
  void dispose() {
    story.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final result = widget.confirmed;
    final asked = widget.items.length;
    final none = result.count == 0;
    final partial = !none && result.count < asked;
    final missing = asked - result.count;
    final after = math.max(0, widget.before - result.size);
    final delta = widget.delta;
    // One decimal, or two when a small saving would otherwise not show.
    final digits = bytes(widget.before) == bytes(after) ? 2 : 1;
    final body = style(14, 450, c.muted).copyWith(height: 1.45).tabular;
    final figure = style(
      52,
      650,
      c.text,
    ).copyWith(letterSpacing: -.045 * 52, height: 1.12).tabular;
    final next = milestones.where((m) => m > widget.total).firstOrNull;
    final rows = [
      if (none || partial) ('Items removed', '${result.count} / $asked', null),
      if (widget.before > 0 && result.size > 0)
        (
          'Gallery size',
          '${bytes(widget.before, digits)} → ${bytes(after, digits)}',
          null,
        ),
      if (delta != null && delta > 0)
        ('Free space change', '+${bytes(delta)}', null),
      if (widget.milestone > 0)
        ('Milestone', '${milestoneLabel(widget.milestone)} freed', null),
      if (widget.total > 0)
        (
          'Total freed',
          bytes(widget.total),
          next == null ? null : 'Next: ${milestoneLabel(next)}',
        ),
    ];
    final content = Column(
      children: [
        const SizedBox(height: 40),
        if (none)
          Container(
            width: 72,
            height: 72,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: c.blush),
            child: Icon(LucideIcons.circleAlert, size: 28, color: c.dangerText),
          )
        else
          CustomPaint(
            size: const Size.square(96),
            painter: _Aperture(story, _length, c.lime),
          ),
        const SizedBox(height: 12),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            none
                ? 'Nothing removed'
                : partial
                ? 'Partially removed'
                : 'Removed',
            textAlign: TextAlign.center,
            style: style(none ? 24 : 18, 650, c.text),
          ),
        ),
        const SizedBox(height: 8),
        if (none)
          Text(
            'The gallery did not confirm any deletions. Everything you selected is still in your queue.',
            textAlign: TextAlign.center,
            style: body,
          )
        else ...[
          FittedBox(
            fit: BoxFit.scaleDown,
            child: result.size == 0
                ? Text(result.weight, style: figure)
                : _Odometer(
                    '${bytes(result.size)}${result.unknown > 0 ? "+" : ""}',
                    story,
                    label: result.weight,
                    style: figure,
                    at: (int drum) {
                      final from = _roll + _stagger * drum;
                      return ((story.value * _length - from) / _turn).clamp(
                        0.0,
                        1.0,
                      );
                    },
                  ),
          ),
          const SizedBox(height: 6),
          Text(
            '${result.types} removed from gallery',
            textAlign: TextAlign.center,
            style: body,
          ),
          if (partial)
            Text(
              '${tally(missing, 'item')} ${missing == 1 ? "was" : "were"} not removed and ${missing == 1 ? "stays" : "stay"} in your queue.',
              textAlign: TextAlign.center,
              style: body,
            ),
          if (delta != null && delta < result.size)
            Text(
              'Items in the system trash can still take up space.',
              textAlign: TextAlign.center,
              style: body,
            ),
        ],
        const SizedBox(height: 24),
        if (widget.before > 0 && result.size > 0) ...[
          Align(
            alignment: Alignment.centerRight,
            child: FadeTransition(
              opacity: freed,
              child: Text(
                '−${bytes(result.size)} freed',
                style: style(13, 620, c.leafText).tabular,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Semantics(
            label:
                'Gallery size from ${bytes(widget.before, digits)} to ${bytes(after, digits)}',
            child: CustomPaint(
              size: const Size(double.infinity, 16),
              painter: _Reclaim(bar, after / widget.before, c),
            ),
          ),
          const SizedBox(height: 20),
        ],
        for (final (i, (name, value, note)) in rows.indexed)
          _Arriving(
            _part(1160 + 70 * i, math.min(_length, 1420 + 70 * i)),
            child: MergeSemantics(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: c.line),
                    bottom: i == rows.length - 1
                        ? BorderSide(color: c.line)
                        : BorderSide.none,
                  ),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      Text(name, style: style(15, 500, c.muted)),
                      space,
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              value,
                              textAlign: TextAlign.end,
                              style: style(15, 550, c.text).tabular,
                            ),
                            if (note != null)
                              Text(
                                note,
                                textAlign: TextAlign.end,
                                style: style(12, 450, c.muted).tabular,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 24),
        const Spacer(),
        AnimatedBuilder(
          animation: button,
          builder: (_, child) =>
              IgnorePointer(ignoring: button.value == 0, child: child),
          child: _Arriving(
            button,
            child: MainButton(
              widget.remaining ? 'Back to queue' : 'Done',
              widget.dismiss,
              height: 52,
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
    // Fills the screen, and scrolls only when large text needs more room.
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: gutter,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: IntrinsicHeight(child: content),
        ),
      ),
    );
  }
}

// Fades in from a little below.
class _Arriving extends StatelessWidget {
  const _Arriving(this.animation, {required this.child});
  final Animation<double> animation;
  final Widget child;
  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: animation,
    child: AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (_, child) => Transform.translate(
        offset: Offset(0, 8 * (1 - animation.value)),
        child: child,
      ),
    ),
  );
}

// A counter whose digits roll up on drums, the largest first. Once it rests it
// is ordinary text.
class _Odometer extends StatelessWidget {
  const _Odometer(
    this.text,
    this.story, {
    required this.label,
    required this.style,
    required this.at,
  });
  final String text, label;
  final Animation<double> story;
  final TextStyle style;
  // How far a drum has turned, from 0 to 1.
  final double Function(int drum) at;

  static bool _digit(String s) =>
      s.compareTo('0') >= 0 && s.compareTo('9') <= 0;

  @override
  Widget build(BuildContext context) {
    final characters = text.split('');
    final drums = characters.where(_digit).length;
    final painter = TextPainter(
      text: TextSpan(
        text: '0',
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final cell = painter.size;
    painter.dispose();
    Widget face(int n) => Text('${n % 10}', style: style);
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: story,
        builder: (_, _) {
          if (at(drums - 1) >= 1) return Text(text, style: style);
          int drum = 0;
          return ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (area) => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0, .2, .8, 1],
              colors: [
                Colors.white.withValues(alpha: 0),
                Colors.white,
                Colors.white,
                Colors.white.withValues(alpha: 0),
              ],
            ).createShader(area),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final s in characters)
                  if (!_digit(s))
                    Text(s, style: style)
                  else
                    () {
                      // Every drum makes a full turn, so zeros roll too.
                      final turned =
                          (10 + int.parse(s)) *
                          Curves.easeOutCubic.transform(at(drum++));
                      final n = turned.floor();
                      return ClipRect(
                        child: SizedBox.fromSize(
                          size: cell,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                top: -cell.height * (turned - n),
                                child: face(n),
                              ),
                              Positioned(
                                top: cell.height * (1 - turned + n),
                                child: face(n + 1),
                              ),
                            ],
                          ),
                        ),
                      );
                    }(),
              ],
            ),
          );
        },
      ),
    );
  }
}

// A ring draws itself and fills inwards, six ticks open around it like a
// shutter, and the three bars of Sift's mark come together into a check.
class _Aperture extends CustomPainter {
  _Aperture(this.story, this.length, this.color) : super(repaint: story);
  final Animation<double> story;
  final int length;
  final Color color;

  // Each bar's place in the closed mark, and its part of the check.
  static const _bars = [
    (Offset(-8, -7), Offset(8, -7)),
    (Offset(-8, 0), Offset(8, 0)),
    (Offset(-8, 7), Offset(8, 7)),
  ];
  static const _check = [
    (Offset(-13, 1), Offset(-4.5, 9.5)),
    (Offset(-4.5, 9.5), Offset(4.75, .25)),
    (Offset(4.75, .25), Offset(14, -9)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final ms = story.value * length;
    double part(double from, double to, [Curve curve = Curves.easeOutCubic]) =>
        curve.transform(((ms - from) / (to - from)).clamp(0.0, 1.0));
    canvas.translate(size.width / 2, size.height / 2);
    const radius = 36.0;
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final filled = part(280, 640, Curves.easeInOutCubic);
    if (filled > 0) {
      canvas.drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addOval(Rect.fromCircle(center: Offset.zero, radius: radius))
          ..addOval(
            Rect.fromCircle(center: Offset.zero, radius: radius * (1 - filled)),
          ),
        Paint()..color = color.withValues(alpha: .14),
      );
    }
    final drawn = part(0, 460, Curves.easeInOutCubic);
    if (drawn > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: radius),
        -math.pi / 2,
        2 * math.pi * drawn,
        false,
        pen
          ..color = color
          ..strokeWidth = 2,
      );
    }
    final out = part(560, 900);
    if (out > 0 && out < 1) {
      pen
        ..color = color.withValues(alpha: .7 * (1 - out))
        ..strokeWidth = 1;
      for (int i = 0; i < 6; i++) {
        final way = Offset.fromDirection(math.pi / 3 * i - math.pi / 2);
        canvas.drawLine(
          way * (radius + 3 + 5 * out),
          way * (radius + 7 + 5 * out),
          pen,
        );
      }
    }

    // One small overshoot as the check lands.
    final landing = part(860, 1160, Curves.linear);
    canvas.scale(1 + .09 * math.sin(math.pi * landing) * (1 - landing));
    final met = part(200, 520);
    if (met == 0) return;
    pen
      ..color = color.withValues(alpha: met)
      ..strokeWidth = 4;
    for (int i = 0; i < 3; i++) {
      final become = part(
        500 + 80.0 * i,
        720 + 90.0 * i,
        Curves.easeInOutCubic,
      );
      final apart = Offset(i.isEven ? -12 : 12, (i - 1) * 5) * (1 - met);
      canvas.drawLine(
        Offset.lerp(_bars[i].$1 + apart, _check[i].$1, become)!,
        Offset.lerp(_bars[i].$2 + apart, _check[i].$2, become)!,
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_Aperture old) => old.color != color || old.story != story;
}

// The gallery as a capsule. The deleted part is squeezed away, and the room it
// held stays as a hatched pocket.
class _Reclaim extends CustomPainter {
  _Reclaim(this.progress, this.left, this.ink) : super(repaint: progress);
  final Animation<double> progress;
  // Share of the gallery that is still there.
  final double left;
  final InkSet ink;
  @override
  void paint(Canvas canvas, Size size) {
    final tall = size.height;
    RRect capsule(double from, double to) => RRect.fromRectAndRadius(
      Rect.fromLTRB(from, 0, to, tall),
      Radius.circular(tall),
    );
    // Even a small saving, or a small remainder, is wide enough to see.
    final kept = left <= 0
        ? 0.0
        : (size.width * left).clamp(tall, size.width - tall * 1.5 - 3);
    if (kept > 0) {
      canvas.drawRRect(capsule(0, kept), Paint()..color = ink.lime);
    }
    final from = kept > 0 ? kept + 3 : 0.0;
    final edge = from + (size.width - from) * (1 - progress.value);
    if (edge < size.width) {
      final pocket = capsule(from, size.width).deflate(.5);
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(edge, 0, size.width, tall))
        ..save()
        ..clipRRect(pocket);
      final hatch = Paint()
        ..color = ink.lime.withValues(alpha: .2)
        ..strokeWidth = 1.5;
      for (double x = from - tall; x < size.width; x += 6) {
        canvas.drawLine(Offset(x, tall), Offset(x + tall, 0), hatch);
      }
      canvas.restore();
      final dash = Paint()
        ..color = ink.lime.withValues(alpha: .7)
        ..style = PaintingStyle.stroke;
      for (final line in (Path()..addRRect(pocket)).computeMetrics()) {
        for (double at = 0; at < line.length; at += 6) {
          canvas.drawPath(line.extractPath(at, at + 3), dash);
        }
      }
      canvas.restore();
    }
    if (edge > from) {
      canvas.drawRRect(capsule(from, edge), Paint()..color = ink.danger);
    }
  }

  @override
  bool shouldRepaint(_Reclaim old) =>
      old.left != left || old.ink != ink || old.progress != progress;
}
