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
    this.milestone = 0,
    this.remaining = false,
    this.haptics = false,
  });
  final List<Media> items;
  final MediaTotals confirmed;
  // Change in the device's free space, when it could be read.
  final int? delta;
  // Gallery size before this deletion, and a milestone it passed, if any.
  final int before, milestone;
  // Whether anything is still waiting in the queue.
  final bool remaining, haptics;
  final VoidCallback dismiss;
  @override
  State<DeletionStatus> createState() => _DeletionStatusState();
}

class _DeletionStatusState extends State<DeletionStatus>
    with SingleTickerProviderStateMixin {
  // One timeline, in milliseconds. It starts as the page fades in.
  static const _length = 1040;
  late final story = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _length),
  );
  late final check = _part(120, 380);
  late final roll = _part(180, 800);
  late final bar = _part(240, 720, Curves.easeInOutCubic);
  late final button = _part(780, _length);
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

  // A light tap as the figures come to rest.
  void settle() {
    if (settled || roll.value < 1) return;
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
    final size = Text(
      result.weight,
      style: style(46, 600, c.text).copyWith(letterSpacing: -.045 * 46),
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 56),
        Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: (none ? c.coral : c.lime).withValues(alpha: .14),
          ),
          child: none
              ? Icon(LucideIcons.circleAlert, size: 22, color: c.dangerText)
              : CustomPaint(
                  size: const Size.square(20),
                  painter: _Tick(check, c.lime),
                ),
        ),
        const SizedBox(height: 16),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            none
                ? 'Nothing removed'
                : partial
                ? 'Partially removed'
                : 'Removed',
            style: style(24, 650, c.text),
          ),
        ),
        if (none) ...[
          const SizedBox(height: 8),
          Text(
            'The gallery did not confirm any deletions. Everything you selected is still in your queue.',
            style: body,
          ),
        ] else ...[
          const SizedBox(height: 16),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: result.size == 0
                ? size
                : AnimatedBuilder(
                    animation: roll,
                    builder: (_, _) => Text(
                      '${bytes((result.size * roll.value).round())}${result.unknown > 0 ? "+" : ""}',
                      semanticsLabel: result.weight,
                      style: size.style!.copyWith(height: 1.12).tabular,
                    ),
                  ),
          ),
          const SizedBox(height: 8),
          Text('${result.types} removed from gallery', style: body),
          if (partial)
            Text(
              '${tally(missing, 'item')} ${missing == 1 ? "was" : "were"} not removed and ${missing == 1 ? "stays" : "stay"} in your queue.',
              style: body,
            ),
          if (delta != null && delta < result.size)
            Text(
              'Items in the system trash can still take up space.',
              style: body,
            ),
        ],
        const SizedBox(height: 28),
        if (widget.before > 0 && result.size > 0) ...[
          MergeSemantics(
            child: Row(
              children: [
                Text('Gallery size', style: style(13, 500, c.muted)),
                space,
                Expanded(
                  child: Text(
                    '${bytes(widget.before, digits)} → ${bytes(after, digits)}',
                    textAlign: TextAlign.end,
                    style: style(13, 500, c.muted).tabular,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          CustomPaint(
            size: const Size(double.infinity, 5),
            painter: _Shrink(bar, after / widget.before, c),
          ),
          const SizedBox(height: 24),
        ],
        const Divider(),
        for (final (name, value) in [
          (
            result.videos == 0 && !none
                ? 'Photos removed'
                : result.photos == 0 && !none
                ? 'Videos removed'
                : 'Items removed',
            result.count == asked ? '$asked' : '${result.count} / $asked',
          ),
          if (delta != null && delta > 0)
            ('Free space change', '+${bytes(delta)}'),
          if (widget.milestone > 0)
            ('Milestone', '${milestoneLabel(widget.milestone)} freed'),
        ]) ...[
          MergeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 45),
              child: Row(
                children: [
                  Expanded(child: Text(name, style: style(15, 500, c.muted))),
                  space,
                  Text(value, style: style(15, 550, c.text).tabular),
                ],
              ),
            ),
          ),
          const Divider(),
        ],
        const SizedBox(height: 24),
        const Spacer(),
        AnimatedBuilder(
          animation: button,
          builder: (_, child) => IgnorePointer(
            ignoring: button.value == 0,
            child: Opacity(
              opacity: button.value,
              child: Transform.translate(
                offset: Offset(0, 8 * (1 - button.value)),
                child: child,
              ),
            ),
          ),
          child: MainButton(
            widget.remaining ? 'Back to queue' : 'Done',
            widget.dismiss,
            height: 48,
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

// A check drawn along its own stroke.
class _Tick extends CustomPainter {
  _Tick(this.progress, this.color) : super(repaint: progress);
  final Animation<double> progress;
  final Color color;
  // In a 20 × 20 box.
  static final _path =
      (Path()
            ..moveTo(4, 10.6)
            ..lineTo(8.2, 14.8)
            ..lineTo(16, 5.8))
          .computeMetrics()
          .first;
  @override
  void paint(Canvas canvas, Size size) {
    if (progress.value == 0) return;
    canvas.scale(size.width / 20);
    canvas.drawPath(
      _path.extractPath(0, _path.length * progress.value),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_Tick old) =>
      old.color != color || old.progress != progress;
}

// The gallery before a deletion, with the freed part drawing back to nothing.
class _Shrink extends CustomPainter {
  _Shrink(this.progress, this.left, this.ink) : super(repaint: progress);
  final Animation<double> progress;
  final double left;
  final InkSet ink;
  @override
  void paint(Canvas canvas, Size size) {
    void bar(double width, Color color) {
      if (width <= 0) return;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, width, size.height),
          Radius.circular(size.height),
        ),
        Paint()..color = color,
      );
    }

    // Keep even a small saving visible.
    final kept = math.min(left, .98);
    bar(size.width, ink.line);
    if (progress.value < 1) {
      bar(size.width * (kept + (1 - kept) * (1 - progress.value)), ink.coral);
    }
    bar(size.width * kept, ink.lime);
  }

  @override
  bool shouldRepaint(_Shrink old) =>
      old.left != left || old.ink != ink || old.progress != progress;
}
