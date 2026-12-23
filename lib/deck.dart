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
  bool busy = false;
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
    motion.dispose();
    super.dispose();
  }

  Future<void> move(Offset end, {bool spring = false, double speed = 0}) async {
    final start = offset;
    void tick() {
      setState(
        () => offset = Offset.lerp(start, end, motion.value.clamp(0.0, 1.0))!,
      );
    }

    motion.value = 0;
    motion.addListener(tick);
    try {
      if (context.still) {
        motion.value = 1;
      } else if (spring) {
        await motion
            .animateWith(
              SpringSimulation(
                const SpringDescription(mass: 1, stiffness: 330, damping: 26),
                0,
                1,
                0,
              ),
            )
            .orCancel;
      } else {
        await motion
            .animateTo(
              1,
              duration: Duration(
                milliseconds: (285 - speed / 16).round().clamp(155, 285),
              ),
              curve: const Cubic(.34, .05, .54, .98),
            )
            .orCancel;
      }
    } finally {
      motion.removeListener(tick);
    }
  }

  Future<void> complete(Decision? d, [double speed = 0]) async {
    if (busy || widget.cards.isEmpty) return;
    final card = widget.cards.first.key;
    if (dragging && dragKey != card) d = null;
    busy = true;
    dragging = false;
    try {
      if (d == null) {
        await move(Offset.zero, spring: true);
        return;
      }
      if (widget.haptics && (d != Decision.star || !favouriteThreshold)) {
        HapticFeedback.lightImpact();
      }
      final screen = MediaQuery.sizeOf(context);
      final target = d == Decision.star
          ? Offset(offset.dx, -screen.height)
          : Offset(
              (d == left ? -1 : 1) * (screen.width + width) / 1.45,
              offset.dy * .75 - 36,
            );
      await move(target, speed: speed);
      if (mounted && widget.cards.firstOrNull?.key == card) {
        await widget.commit(d);
      }
    } on TickerCanceled {
      return;
    } catch (_) {
      if (mounted) {
        say(context, 'Could not save. Try again.');
        await move(Offset.zero, spring: true);
      }
    } finally {
      if (mounted) {
        setState(() {
          offset = Offset.zero;
          busy = false;
        });
      }
    }
  }

  Future<void> undo() async {
    if (busy || dragging || widget.undo == null) return;
    busy = true;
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
      if (mounted) setState(() => busy = false);
    }
  }

  Widget action(Decision? d) {
    final color = d == null ? context.ink.text : tint(d);
    final secondary = d == null || d == Decision.star;
    final size = secondary ? 50.0 : 60.0;
    return IconButton(
      tooltip: d == null ? 'Undo' : label(d),
      onPressed: d == null
          ? (widget.undo == null ? null : undo)
          : () {
              if (!dragging) complete(d);
            },
      style: IconButton.styleFrom(
        backgroundColor: secondary
            ? context.ink.surface
            : color.withValues(alpha: .13),
        foregroundColor: color,
        minimumSize: Size.square(size),
        side: BorderSide(
          color: secondary ? context.ink.line : color.withValues(alpha: .35),
        ),
      ),
      icon: Icon(
        d == null ? LucideIcons.undo2 : icon(d),
        size: secondary ? 22 : 27,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hint = offset.distance < 12
        ? null
        : direction(offset * 12, Offset.zero, width, widget.reverse);
    final progress = (offset.distance / (width * .92)).clamp(0.0, 1.0);
    return Column(
      children: [
        SizedBox(
          height: 34,
          child: Center(
            child: AnimatedSwitcher(
              duration: Duration(milliseconds: context.still ? 0 : 120),
              child: hint == null
                  ? Text(
                      widget.caption,
                      key: const ValueKey('caption'),
                      style: style(14, 520, context.ink.muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    )
                  : Row(
                      key: ValueKey(hint),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon(hint), size: 18, color: tint(hint)),
                        space,
                        Text(label(hint), style: style(16, 680, tint(hint))),
                      ],
                    ),
            ),
          ),
        ),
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
                    onTap: busy ? null : widget.open,
                    onPanStart: (_) {
                      if (!busy) {
                        dragKey = widget.cards.first.key;
                        favouriteThreshold = false;
                        dragging = true;
                      }
                    },
                    onPanUpdate: (e) {
                      if (!dragging || busy) return;
                      setState(() => offset += e.delta);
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
                        complete(
                          direction(offset, v, width, widget.reverse),
                          v.distance,
                        );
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
        action(null),
        action(left),
        action(Decision.star),
        action(right),
      ],
    ),
  );

  Widget _card(int i, double progress, Decision? hint) {
    final depth = math.max(0.0, i - progress);
    final drag = i == 0 ? offset : Offset.zero;
    final ratio = (drag.dx / width).clamp(-1.0, 1.0);
    final lift = (drag.distance / width * 3).clamp(0.0, 1.0);
    final motionScale = context.still ? 0.0 : 1.0;
    final scale = 1 - depth * .017 + lift * .045 * motionScale;
    final matrix = Matrix4.identity()
      ..setEntry(3, 2, .00135 * motionScale)
      ..rotateZ(depth * .078 + ratio * .14 * motionScale)
      ..rotateY(-ratio * .36 * motionScale)
      ..scaleByDouble(scale, scale, 1, 1);
    return Transform.translate(
      key: ValueKey(widget.cards[i].key ?? i),
      offset: drag,
      child: Transform(
        alignment: Alignment.center,
        transform: matrix,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(32),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .19),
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
                    color: Colors.black.withValues(alpha: depth * .15),
                  ),
                if (i == 0 && hint != null)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                        width: 3,
                        color: tint(hint).withValues(alpha: lift),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
