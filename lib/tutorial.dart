import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'design.dart';
import 'store.dart';

// The practice photos, and what each one teaches.
enum Lesson {
  keep('coast', Decision.keep, 'to keep'),
  delete('city', Decision.trash, 'to mark for deletion'),
  favourite('bridge', Decision.star, 'to favourite');

  const Lesson(this.photo, this.decision, this.result);
  final String photo, result;
  final Decision decision;
  AssetImage get image => AssetImage('assets/$photo.jpg');

  // Which way to swipe, as a unit offset.
  Offset way(bool reverse) => switch (decision) {
    Decision.star => const Offset(0, -1),
    Decision.keep => Offset(reverse ? -1 : 1, 0),
    Decision.trash => Offset(reverse ? 1 : -1, 0),
  };
  Color tint(InkSet c) => switch (decision) {
    Decision.keep => c.lime,
    Decision.trash => c.dangerText,
    Decision.star => c.gold,
  };
}

// The mark, how far along the photos are, and the way out.
class TutorialHeader extends StatelessWidget {
  const TutorialHeader(this.done, this.skip, {super.key});
  // Photos already swiped.
  final int done;
  final VoidCallback skip;
  static const _tile = Size(26, 32), _step = 38.0, _ring = 3.0;

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final count = Lesson.values.length;
    final at = math.min(done, count - 1);
    final time = context.time(const Duration(milliseconds: 320));
    return SizedBox(
      height: 48,
      child: Stack(
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.only(left: 22),
              child: Mark(size: 32),
            ),
          ),
          Center(
            child: Semantics(
              label: 'Tutorial step ${at + 1} of $count',
              child: SizedBox(
                width: _step * (count - 1) + _tile.width + 2 * _ring,
                height: _tile.height + 2 * _ring,
                child: Stack(
                  children: [
                    for (final (i, lesson) in Lesson.values.indexed)
                      Positioned(
                        left: _ring + _step * i,
                        top: _ring,
                        width: _tile.width,
                        height: _tile.height,
                        child: _Thumb(lesson, done: i < done, ahead: i > at),
                      ),
                    AnimatedPositioned(
                      duration: time,
                      curve: Curves.easeOutCubic,
                      left: _step * at,
                      top: 0,
                      width: _tile.width + 2 * _ring,
                      height: _tile.height + 2 * _ring,
                      child: AnimatedContainer(
                        key: const ValueKey('step'),
                        duration: time,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Lesson.values[at].tint(c),
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: TextButton(
                onPressed: skip,
                style: TextButton.styleFrom(
                  foregroundColor: c.text,
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  textStyle: style(16, 550),
                ),
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.4,
                  child: const Text('Skip', maxLines: 1),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb(this.lesson, {required this.done, required this.ahead});
  final Lesson lesson;
  final bool done, ahead;
  @override
  Widget build(BuildContext context) {
    final time = context.time(Motion.sheet);
    return AnimatedOpacity(
      opacity: ahead ? .45 : 1,
      duration: time,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image(
              image: lesson.image,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
            ),
            AnimatedOpacity(
              opacity: done ? 1 : 0,
              duration: time,
              child: ColoredBox(
                color: Colors.black.withValues(alpha: .5),
                child: Icon(
                  LucideIcons.check,
                  size: 15,
                  color: context.ink.pick,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// What to do and what it means, with an arrow pointing the way.
class TutorialCue extends StatelessWidget {
  const TutorialCue(this.lesson, {super.key, this.reverse = false});
  final Lesson lesson;
  final bool reverse;

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final compact = MediaQuery.sizeOf(context).height < 700;
    final way = lesson.way(reverse);
    final tint = lesson.tint(c);
    final (word, icon) = way.dy < 0
        ? ('up', LucideIcons.arrowUp)
        : way.dx < 0
        ? ('left', LucideIcons.arrowLeft)
        : ('right', LucideIcons.arrowRight);
    Widget line(String text, TextStyle look, double delay) => _Turn(
      text,
      delay: delay,
      // Gives way on narrow screens and for large text, rather than clip.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(text, maxLines: 1, softWrap: false, style: look),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: compact ? 1.15 : 1.3,
        child: Semantics(
          container: true,
          liveRegion: true,
          label: 'Swipe $word ${lesson.result}',
          excludeSemantics: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    line(
                      'Swipe $word',
                      style(
                        compact ? 36 : 50,
                        720,
                        c.text,
                      ).copyWith(height: 1.2),
                      0,
                    ),
                    line(
                      lesson.result,
                      style(
                        compact ? 20 : 28,
                        500,
                        tint,
                      ).copyWith(height: 1.26),
                      .18,
                    ),
                  ],
                ),
              ),
              space,
              _Turn(
                lesson.name,
                delay: .18,
                child: Icon(icon, size: compact ? 34 : 42, color: tint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Changes its child behind a mask: the last one leaves upwards as the next
// rises into place.
class _Turn extends StatelessWidget {
  const _Turn(this.id, {required this.delay, required this.child});
  final String id;
  final double delay;
  final Widget child;
  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedSwitcher(
      duration: context.time(const Duration(milliseconds: 380)),
      switchInCurve: Interval(delay, 1, curve: Curves.easeOutCubic),
      switchOutCurve: Interval(.35, 1 - delay * .5, curve: Curves.easeOutCubic),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.centerLeft,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) => AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (_, child) => FractionalTranslation(
          translation: Offset(
            0,
            (animation.status == AnimationStatus.reverse ? -.7 : .7) *
                (1 - animation.value),
          ),
          child: Opacity(opacity: animation.value, child: child),
        ),
      ),
      child: KeyedSubtree(key: ValueKey(id), child: child),
    ),
  );
}

// A fingertip and the way it should go, over the lower part of a photo. It
// shows the movement once, then rests, and gives way as soon as the photo is
// dragged.
class GestureGuide extends StatefulWidget {
  const GestureGuide(this.way, this.dragged, {super.key});
  final Offset way;
  // How far the photo has been dragged towards a decision, from 0 to 1.
  final ValueNotifier<double> dragged;
  @override
  State<GestureGuide> createState() => _GestureGuideState();
}

class _GestureGuideState extends State<GestureGuide>
    with TickerProviderStateMixin {
  late final show = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 90),
  );
  late final stroke = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  );
  bool hidden = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.still) stroke.value = 1;
    follow();
  }

  @override
  void initState() {
    super.initState();
    widget.dragged.addListener(follow);
  }

  void follow() {
    final hide = widget.dragged.value > .015;
    if (hide == hidden) return;
    hidden = hide;
    if (context.still) {
      show.value = hide ? 0 : 1;
    } else if (hide) {
      show.reverse();
    } else {
      show.forward();
      stroke.forward(from: 0);
    }
  }

  @override
  void dispose() {
    widget.dragged.removeListener(follow);
    show.dispose();
    stroke.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: FadeTransition(
        opacity: show,
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _GuidePainter(widget.way, stroke),
          ),
        ),
      ),
    ),
  );
}

class _GuidePainter extends CustomPainter {
  _GuidePainter(this.way, this.stroke) : super(repaint: stroke);
  final Offset way;
  final Animation<double> stroke;

  double part(double begin, double end, Curve curve) =>
      curve.transform(((stroke.value - begin) / (end - begin)).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    final length = math.min(size.width * .34, size.height * .4);
    final middle = way.dy != 0
        ? Offset(size.width / 2, size.height * .72)
        : Offset(size.width / 2, size.height * .87);
    final start = middle - way * (length / 2),
        end = middle + way * (length / 2);
    // The line is drawn, the fingertip follows it, then waits at the start.
    final drawn = part(.12, .4, Curves.easeOutCubic);
    final gone = part(.45, .8, Curves.easeInOutCubic);
    final back = part(.9, 1, Curves.easeOut);
    final leaving = part(.78, .88, Curves.easeIn);
    final tip = Offset.lerp(start, end, drawn)!;
    void lines(double extra, Color color) {
      final pen = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6 + extra
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final side = Offset(-way.dy, way.dx);
      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..lineTo(tip.dx, tip.dy);
      for (final s in const [1.0, -1.0]) {
        final barb = tip - way * 10 * drawn + side * 9 * s * drawn;
        path
          ..moveTo(barb.dx, barb.dy)
          ..lineTo(tip.dx, tip.dy);
      }
      canvas.drawPath(path, pen);
    }

    // A faint edge keeps it readable over bright photos.
    lines(2.4, Colors.black.withValues(alpha: .16));
    lines(0, Colors.white);
    void dot(Offset at, double shown) {
      if (shown <= 0) return;
      canvas
        ..drawCircle(
          at,
          14,
          Paint()..color = Colors.white.withValues(alpha: .38 * shown),
        )
        ..drawCircle(
          at,
          8,
          Paint()..color = Colors.white.withValues(alpha: shown),
        );
    }

    dot(Offset.lerp(start, end, gone)!, 1 - leaving);
    dot(start, back);
  }

  @override
  bool shouldRepaint(_GuidePainter old) => old.way != way;
}
