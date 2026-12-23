import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'design.dart';
import 'store.dart';

Decision? direction(
  Offset distance,
  Offset velocity,
  double width,
  bool reverse,
) {
  final fling =
      velocity.distance > 800 &&
      distance.distance > 16 &&
      velocity.dx * distance.dx + velocity.dy * distance.dy > 0;
  final projected = distance + (fling ? velocity * .13 : Offset.zero);
  if (projected.dy.abs() > projected.dx.abs()) {
    return projected.dy < -width * .28 ? Decision.star : null;
  }
  if (projected.dx.abs() < width * .28) return null;
  return (projected.dx > 0) != reverse ? Decision.keep : Decision.trash;
}

class Deck extends StatefulWidget {
  const Deck({
    super.key,
    required this.cards,
    required this.commit,
    required this.caption,
    this.open,
    this.undo,
    this.reverse = false,
    this.haptics = true,
  });
  final List<Widget> cards;
  final Future<void> Function(Decision decision) commit;
  final Future<void> Function()? undo;
  final VoidCallback? open;
  final String caption;
  final bool reverse, haptics;
  @override
  State<Deck> createState() => _DeckState();
}

class _DeckState extends State<Deck> with SingleTickerProviderStateMixin {
  late final AnimationController motion;
  late Widget controls;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    controls = _controls();
  }

  @override
  void didUpdateWidget(Deck oldWidget) {
    super.didUpdateWidget(oldWidget);
    controls = _controls();
  }

  @override
  void initState() {
    super.initState();
    motion = AnimationController.unbounded(vsync: this);
  }

  Offset offset = Offset.zero;
  bool committing = false;
  bool rebounding = false;
  Offset pull = Offset.zero;
  Offset reboundStart = Offset.zero;
  double fill = 0, flight = 0;
  double stackAdvance = 0;
  double releaseLift = 0;
  final favouritePull = ValueNotifier<double>(0);
  bool dragging = false;
  bool favouriteThreshold = false;
  Key? dragKey;
  double width = 300;
  Decision get left => widget.reverse ? Decision.keep : Decision.trash;
  Decision get right => widget.reverse ? Decision.trash : Decision.keep;
  Color tint(Decision d) => switch (d) {
    Decision.keep => context.ink.lime,
    Decision.trash => context.ink.coral,
    Decision.star => context.ink.gold,
  };
  IconData icon(Decision d) => switch (d) {
    Decision.keep => LucideIcons.check,
    Decision.trash => LucideIcons.trash2,
    Decision.star => LucideIcons.heart,
  };
  String label(Decision d) => switch (d) {
    Decision.keep => 'Keep',
    Decision.trash => 'Mark for deletion',
    Decision.star => 'Favourite',
  };
  @override
  void dispose() {
    favouritePull.dispose();
    motion.dispose();
    super.dispose();
  }

  Future<void> move(
    Offset end, {
    bool spring = false,
    Offset velocity = Offset.zero,
  }) async {
    final start = offset;
    final delta = end - start;
    if (context.still || delta == Offset.zero) {
      setState(() => offset = end);
      return;
    }
    final elastic = spring && rebounding;
    void tick() {
      final t = elastic ? motion.value : motion.value.clamp(0.0, 1.0);
      setState(() => offset = start + delta * t);
      if (elastic) favouritePull.value = start.dy < 0 ? upwardPull(offset) : 0;
    }

    motion.value = 0;
    motion.addListener(tick);
    try {
      if (spring) {
        // Project pixels/second onto the normalized path from start to end.
        final speed =
            (velocity.dx * delta.dx + velocity.dy * delta.dy) /
            delta.distanceSquared;
        await motion
            .animateWith(
              SpringSimulation(
                elastic
                    ? const SpringDescription(
                        mass: 1,
                        stiffness: 420,
                        damping: 17,
                      )
                    : const SpringDescription(
                        mass: 1,
                        stiffness: 330,
                        damping: 26,
                      ),
                0,
                1,
                speed.clamp(-18.0, 18.0),
              ),
            )
            .orCancel;
        if (mounted) setState(() => offset = end);
      } else {
        await motion
            .animateTo(
              1,
              duration: Duration(
                milliseconds: (285 - velocity.distance / 16).round().clamp(
                  155,
                  285,
                ),
              ),
              curve: const Cubic(.34, .05, .54, .98),
            )
            .orCancel;
      }
    } finally {
      motion.removeListener(tick);
    }
  }

  double upwardPull(Offset drag) =>
      drag.dy < -drag.dx.abs() ? (-drag.dy / (width * .28)).clamp(0.0, 1.0) : 0;

  Offset resisted(Offset raw) {
    final distance = math.max(raw.dx.abs(), raw.dy.abs());
    // Blend in downward resistance across diagonals without a sudden jump.
    final free =
        width * .28 * (raw.dy > raw.dx.abs() ? raw.dx.abs() / raw.dy : 1.0);
    if (distance <= free || context.still) return raw;
    final excess = distance - free;
    return raw * ((free + excess / (1 + excess / (width * .65))) / distance);
  }

  Future<void> rebound(Offset velocity) async {
    reboundStart = offset;
    rebounding = true;
    setState(() => favouriteThreshold = false);
    try {
      await move(Offset.zero, spring: true, velocity: velocity);
      if (!mounted) return;
      favouritePull.value = 0;
      setState(() => rebounding = false);
    } on TickerCanceled {
      // A new drag owns the live position.
    }
  }

  void grab() {
    if (committing || widget.cards.isEmpty) return;
    if (rebounding) {
      motion.stop();
      rebounding = false;
    }
    pull = offset;
    dragKey = widget.cards.first.key;
    favouriteThreshold = false;
    dragging = true;
  }

  Future<void> saveFavourite() async {
    if (context.still) return;
    final start = offset;
    final travel = MediaQuery.sizeOf(context).height * .65;
    releaseLift = (start.distance / width * 3).clamp(0.0, 1.0);
    final startProgress = (start.distance / (width * .92)).clamp(0.0, 1.0);
    void tick() {
      final ms = motion.value * 370;
      setState(() {
        fill = Curves.easeOutCubic.transform((ms / 150).clamp(0.0, 1.0));
        final liftTime = ((ms - 150) / 220).clamp(0.0, 1.0);
        flight = Curves.easeInCubic.transform(liftTime);
        stackAdvance =
            startProgress +
            (1 - startProgress) * Curves.easeOutBack.transform(liftTime);
        offset = start.translate(0, -travel * flight);
      });
      favouritePull.value = 1 - flight;
    }

    motion.value = 0;
    motion.addListener(tick);
    try {
      await motion
          .animateTo(1, duration: const Duration(milliseconds: 370))
          .orCancel;
    } finally {
      motion.removeListener(tick);
    }
  }

  Future<void> complete(Decision? d, [Offset velocity = Offset.zero]) async {
    if (committing || rebounding || widget.cards.isEmpty) return;
    final card = widget.cards.first.key;
    if (dragging && dragKey != card) d = null;
    dragging = false;
    if (d == null) {
      await rebound(velocity);
      return;
    }
    committing = true;
    try {
      if (widget.haptics && (d != Decision.star || !favouriteThreshold)) {
        HapticFeedback.lightImpact();
      }
      favouriteThreshold = false;
      if (d == Decision.star) {
        await saveFavourite();
      } else {
        favouritePull.value = 0;
        final screen = MediaQuery.sizeOf(context);
        await move(
          Offset(
            (d == left ? -1 : 1) * (screen.width + width) / 1.45,
            offset.dy * .75 - 36,
          ),
          velocity: velocity,
        );
      }
      if (mounted && widget.cards.firstOrNull?.key == card) {
        await widget.commit(d);
      }
    } on TickerCanceled {
      return;
    } catch (_) {
      if (mounted) {
        say(context, 'Could not save. Try again.');
        fill = flight = stackAdvance = 0;
        await move(Offset.zero, spring: true);
      }
    } finally {
      if (mounted) {
        favouritePull.value = 0;
        setState(() {
          fill = flight = stackAdvance = 0;
          offset = Offset.zero;
          committing = false;
        });
      }
    }
  }

  Future<void> undo() async {
    if (committing || rebounding || dragging || widget.undo == null) return;
    committing = true;
    try {
      await widget.undo!();
      if (!mounted) return;
      if (widget.haptics) HapticFeedback.selectionClick();
      offset = Offset(-width * .65, 0);
      await move(Offset.zero, spring: true);
    } on TickerCanceled {
      return;
    } catch (_) {
      if (mounted) say(context, 'Could not undo this action.');
    } finally {
      if (mounted) setState(() => committing = false);
    }
  }

  Widget action(Decision? d, [double heart = 0]) {
    final color = d == null ? context.ink.text : tint(d);
    final secondary = d == null || d == Decision.star;
    final size = secondary ? 50.0 : 60.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 62,
          child: Center(
            child: Transform.scale(
              scale: context.still ? 1 : 1 + .14 * heart,
              child: IconButton(
                tooltip: d == null ? 'Undo' : label(d),
                onPressed: d == null
                    ? (widget.undo == null ? null : undo)
                    : () {
                        if (!dragging) complete(d);
                      },
                style: IconButton.styleFrom(
                  backgroundColor: switch (d) {
                    null => context.ink.surface,
                    Decision.keep => context.ink.leaf,
                    Decision.trash => context.ink.blush,
                    Decision.star => color.withValues(alpha: .12),
                  },
                  foregroundColor: color,
                  minimumSize: Size.square(size),
                  side: BorderSide(
                    color: d == null
                        ? context.ink.line
                        : color.withValues(alpha: secondary ? 0.4 : .9),
                    width: secondary ? 1 : 1.6,
                  ),
                ),
                icon: d == Decision.star
                    ? Stack(
                        alignment: Alignment.center,
                        children: [
                          Icon(
                            LucideIcons.heart,
                            size: 22,
                            color: color.withValues(alpha: 1 - heart),
                          ),
                          Icon(
                            Icons.favorite,
                            size: 23,
                            color: color.withValues(alpha: heart),
                          ),
                        ],
                      )
                    : Icon(
                        d == null ? LucideIcons.undo2 : icon(d),
                        size: secondary ? 22 : 27,
                      ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 5),
        ExcludeSemantics(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              d == null
                  ? 'Undo'
                  : d == Decision.trash
                  ? 'Delete'
                  : label(d),
              style: style(13, 500, context.ink.muted),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final hint = fill > 0
        ? Decision.star
        : offset.distance < 12 || rebounding
        ? null
        : direction(offset * 12, Offset.zero, width, widget.reverse);
    final progress = fill > 0
        ? stackAdvance
        : (offset.distance / (width * .92)).clamp(0.0, 1.0);
    final caption = SizedBox(
      height: 34,
      child: Center(
        child: AnimatedSwitcher(
          duration: Duration(milliseconds: context.still ? 0 : 120),
          child: hint == null
              ? Text(
                  widget.caption,
                  key: const ValueKey('caption'),
                  style: style(
                    14,
                    520,
                    widget.open == null ? context.ink.lime : context.ink.muted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              : Row(
                  key: ValueKey(hint),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon(hint), size: 18, color: tint(hint)),
                    space,
                    Text(
                      label(hint),
                      style: style(
                        16,
                        680,
                        hint == Decision.trash
                            ? context.ink.dangerText
                            : tint(hint),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
    return Column(
      children: [
        if (widget.open == null) caption,
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              width = math.min(
                430,
                math.min(box.maxWidth * .785, box.maxHeight * .66),
              );
              final h = math.min(width * 1.41, box.maxHeight * .89);
              return Center(
                child: Semantics(
                  label:
                      'Swipe left to ${label(left).toLowerCase()}, right to ${label(right).toLowerCase()}, up to favourite.',
                  button: widget.open != null,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: committing ? null : widget.open,
                    onPanDown: (_) {
                      if (rebounding) grab();
                    },
                    onPanStart: (_) => grab(),
                    onPanUpdate: (e) {
                      if (!dragging || committing) return;
                      pull += e.delta;
                      setState(() => offset = resisted(pull));
                      favouritePull.value = upwardPull(pull);
                      final reached =
                          direction(
                            offset,
                            Offset.zero,
                            width,
                            widget.reverse,
                          ) ==
                          Decision.star;
                      if (reached && !favouriteThreshold && widget.haptics) {
                        HapticFeedback.selectionClick();
                      }
                      favouriteThreshold = reached;
                    },
                    onPanCancel: () {
                      if (dragging) complete(null);
                    },
                    onPanEnd: (e) {
                      if (dragging) {
                        final v = e.velocity.pixelsPerSecond;
                        complete(direction(pull, v, width, widget.reverse), v);
                      }
                    },
                    child: SizedBox(
                      width: width,
                      height: h,
                      child: Stack(
                        clipBehavior: Clip.none,
                        fit: StackFit.expand,
                        children: [
                          for (int i = widget.cards.length - 1; i >= 0; i--)
                            _card(i, progress, hint),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        if (widget.open != null) caption,
        controls,
        gap,
      ],
    );
  }

  Widget _controls() => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 390),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        Expanded(child: action(null)),
        Expanded(child: action(left)),
        Expanded(
          child: ValueListenableBuilder<double>(
            valueListenable: favouritePull,
            builder: (_, value, _) => action(Decision.star, value),
          ),
        ),
        Expanded(child: action(right)),
      ],
    ),
  );

  Widget _card(int i, double progress, Decision? hint) {
    final depth = i == 0 ? 0.0 : i - progress;
    final drag = i == 0 ? offset : Offset.zero;
    final ratio = (drag.dx / width).clamp(-1.0, 1.0);
    final lift = (drag.distance / width * 3).clamp(0.0, 1.0);
    final motionScale = context.still ? 0.0 : 1.0;
    final saving = i == 0 && fill > 0;
    final scale = saving
        ? 1 + .045 * releaseLift * (1 - fill) + .04 * fill - .18 * flight
        : 1 - depth * .017 + lift * .045 * motionScale;
    final axis = rebounding ? reboundStart : drag;
    final horizontal = axis.dx.abs() >= axis.dy.abs();
    final reversed = axis.dx * drag.dx + axis.dy * drag.dy < 0;
    final strain = (drag.distance / (width * .28)).clamp(0.0, 1.0);
    final stretch = (dragging || rebounding || saving)
        ? motionScale * strain * (reversed ? -.035 : .035) * (1 - fill)
        : 0.0;
    final gold = context.ink.gold;
    final anticipation = favouritePull.value;
    final border = saving
        ? 1.0
        : hint == Decision.star || rebounding
        ? anticipation
        : lift;
    final matrix = Matrix4.identity()
      ..setEntry(3, 2, .00135 * motionScale)
      ..rotateZ(depth * .078 + ratio * .14 * motionScale)
      ..rotateY(-ratio * .36 * motionScale)
      ..scaleByDouble(
        scale * (1 + (horizontal ? stretch : -stretch * .6)),
        scale * (1 + (horizontal ? -stretch * .6 : stretch)),
        1,
        1,
      );
    return Transform.translate(
      key: ValueKey(widget.cards[i].key ?? i),
      offset: drag,
      child: Opacity(
        opacity: saving ? 1 - flight : 1,
        child: Transform(
          alignment: Alignment.center,
          transform: matrix,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(32),
              boxShadow: [
                BoxShadow(
                  color: context.ink.scrim.withValues(alpha: .19),
                  offset: Offset(0, 8 + 9 * lift),
                  blurRadius: 18 + lift * 12,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(child: widget.cards[i]),
                  if (i > 0)
                    ColoredBox(
                      color: context.ink.scrim.withValues(
                        alpha: math.max(0.0, depth) * .15,
                      ),
                    ),
                  if (saving) ...[
                    CustomPaint(painter: _GoldWash(fill, gold)),
                    Center(
                      child: Transform.scale(
                        scale: .72 + .28 * fill,
                        child: Icon(
                          Icons.favorite,
                          size: width * .27,
                          color: gold.withValues(alpha: fill),
                        ),
                      ),
                    ),
                  ],
                  if (i == 0 && (hint != null || anticipation > 0))
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(32),
                        border: Border.all(
                          width: 3,
                          color: tint(
                            hint ?? Decision.star,
                          ).withValues(alpha: border),
                        ),
                      ),
                    ),

                  if (i == 0 && !context.still && !saving)
                    Positioned(
                      top: 18,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: AnimatedSwitcher(
                          duration: context.motion,
                          reverseDuration: const Duration(milliseconds: 110),
                          transitionBuilder: _badgeTransition,
                          child: favouriteThreshold
                              ? CircleAvatar(
                                  radius: 22,
                                  backgroundColor: context.ink.scrim,
                                  child: Icon(
                                    Icons.favorite,
                                    color: gold,
                                    size: 27,
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _badgeTransition(Widget child, Animation<double> animation) =>
      AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (_, badge) {
          final t = animation.value;
          final leaving = animation.status == AnimationStatus.reverse;
          return Opacity(
            opacity: t,
            child: Transform.scale(
              scale: leaving ? .7 + .3 * t : 1 + .25 * math.sin(math.pi * t),
              child: badge,
            ),
          );
        },
      );
}

class _GoldWash extends CustomPainter {
  const _GoldWash(this.progress, this.gold);
  final double progress;
  final Color gold;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final inset = size.shortestSide * .5 * progress;
    final wash = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(bounds);
    if (progress < 1) {
      wash.addRRect(
        RRect.fromRectAndRadius(
          bounds.deflate(inset),
          const Radius.circular(32),
        ),
      );
    }
    canvas.drawPath(wash, Paint()..color = gold.withValues(alpha: .30));
  }

  @override
  bool shouldRepaint(_GoldWash old) =>
      old.progress != progress || old.gold != gold;
}
