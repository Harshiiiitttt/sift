import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'design.dart';
import 'icons.dart';
import 'store.dart';

Decision? direction(
  Offset distance,
  Offset velocity,
  double width,
  bool reverse, [
  double ratio = .28,
]) {
  final fling =
      velocity.distance > 800 * ratio / .28 &&
      distance.distance > 16 &&
      velocity.dx * distance.dx + velocity.dy * distance.dy > 0;
  final projected = distance + (fling ? velocity * .13 : Offset.zero);
  if (projected.dy.abs() > projected.dx.abs()) {
    return projected.dy < -width * ratio ? Decision.star : null;
  }
  if (projected.dx.abs() < width * ratio) return null;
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
    this.ratio = .28,
    this.focus = false,
    this.favourited = false,
    this.detail = '',
    this.toggleFocus,
    this.last = false,
    this.progress,
    this.spread = 0,
    this.suggested,
    this.arrival,
    this.lifted = false,
  });
  final List<Widget> cards;
  final Future<void> Function(Decision decision) commit;
  // Returns the decision it took back, or null when nothing changed.
  final Future<Decision?> Function()? undo;
  final VoidCallback? open;
  final String caption;
  // Follows the caption more quietly, below the card.
  final String detail;
  final VoidCallback? toggleFocus;
  // Nothing comes after the front card, so a check waits behind it.
  final bool last;
  final bool reverse, haptics;
  // Share of the card's width that commits a swipe.
  final double ratio;
  // Leaves only the photo, Delete and Keep.
  final bool focus;
  // The front item is already a favourite.
  final bool favourited;
  // Receives the distance to a commit, from 0 to 1, as the card moves.
  final ValueNotifier<double>? progress;
  // Fans the cards behind further out, from 0 to 1.
  final double spread;
  // Rings the button that does the same as the swipe being taught.
  final Decision? suggested;
  // Runs to 1 as the front photo flies in. The cards behind close up under it,
  // and the controls follow.
  final Animation<double>? arrival;
  // The front photo is in the air and carries its own edge.
  final bool lifted;
  @override
  State<Deck> createState() => _DeckState();
}

class _DeckState extends State<Deck> with TickerProviderStateMixin {
  late final AnimationController motion;
  // Cards behind stop short while the front one leaves, then spring the rest of
  // the way. This is the distance left, in cards. It dips below zero as the new
  // front card overshoots.
  late final AnimationController lag;
  static const _held = .62;
  static const _corner = Radius.circular(22);
  void settleStack() {
    if (context.still) return;
    // Start from where the cards are, even if an earlier spring is running.
    lag.value += 1 - _held;
    lag.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 270, damping: 10.5),
        lag.value,
        0,
        0,
        tolerance: const Tolerance(distance: .002, velocity: .02),
        snapToEnd: true,
      ),
    );
  }

  late Widget controls;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    controls = _controls();
  }

  @override
  void didUpdateWidget(Deck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.arrival != widget.arrival) {
      oldWidget.arrival?.removeListener(arriving);
      widget.arrival?.addListener(arriving);
    }
    controls = _controls();
  }

  @override
  void initState() {
    super.initState();
    motion = AnimationController.unbounded(vsync: this);
    lag = AnimationController.unbounded(vsync: this, value: 0)
      ..addListener(() => setState(() {}));
    widget.arrival?.addListener(arriving);
  }

  void arriving() => setState(() {});
  double get spread =>
      widget.spread +
      1 -
      const Interval(
        .3,
        1,
        curve: Curves.easeOutCubic,
      ).transform((widget.arrival?.value ?? 1).clamp(0.0, 1.0));

  Offset _offset = Offset.zero;
  Offset get offset => _offset;
  set offset(Offset value) {
    _offset = value;
    final distance = math.max(value.dx.abs(), -value.dy);
    final share = (distance / (width * widget.ratio)).clamp(0.0, 1.0);
    // Once released to commit, the bar must not step back.
    widget.progress?.value = committing && !returning
        ? math.max(share, widget.progress!.value)
        : share;
    dim.value = dragging || rebounding ? share : 0;
  }

  final dim = ValueNotifier<double>(0);
  bool returning = false;
  bool committing = false;
  bool rebounding = false;
  Offset pull = Offset.zero;
  Offset reboundStart = Offset.zero;
  double fill = 0, flight = 0;
  double stackAdvance = 0;
  double releaseLift = 0;
  // Where a favourite being undone started, above the deck.
  double? dropStart;
  // The last card once it has gone, so it cannot reappear while the page
  // around the deck changes.
  Key? gone;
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
    widget.arrival?.removeListener(arriving);
    lag.dispose();
    dim.dispose();
    favouritePull.dispose();
    motion.dispose();
    super.dispose();
  }

  Future<void> move(
    Offset end, {
    bool spring = false,
    Offset velocity = Offset.zero,
    Duration? duration,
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
              duration:
                  duration ??
                  Duration(
                    milliseconds: (285 - velocity.distance / 16).round().clamp(
                      155,
                      285,
                    ),
                  ),
              curve: duration == null
                  ? const Cubic(.34, .05, .54, .98)
                  : Curves.easeOutCubic,
            )
            .orCancel;
      }
    } finally {
      motion.removeListener(tick);
    }
  }

  double upwardPull(Offset drag) => drag.dy < -drag.dx.abs()
      ? (-drag.dy / (width * widget.ratio)).clamp(0.0, 1.0)
      : 0;

  Offset resisted(Offset raw) {
    final distance = math.max(raw.dx.abs(), raw.dy.abs());
    // Blend in downward resistance across diagonals without a sudden jump.
    final free =
        width *
        widget.ratio *
        (raw.dy > raw.dx.abs() ? raw.dx.abs() / raw.dy : 1.0);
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
            (1 - startProgress) * Curves.easeOutCubic.transform(liftTime);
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
    if (card == gone) return;
    if (dragging && dragKey != card) d = null;
    dragging = false;
    if (d == null) {
      await rebound(velocity);
      return;
    }
    committing = true;
    bool saved = false;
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
        saved = true;
        if (widget.last) gone = card;
      }
    } on TickerCanceled {
      return;
    } catch (_) {
      if (mounted) {
        say(context, 'Could not save. Try again.');
        fill = flight = stackAdvance = 0;
        returning = true;
        await move(Offset.zero, spring: true);
      }
    } finally {
      if (mounted) {
        favouritePull.value = 0;
        setState(() {
          fill = flight = stackAdvance = 0;
          committing = returning = false;
          offset = Offset.zero;
        });
        if (saved) settleStack();
      }
    }
  }

  Future<void> undo() async {
    if (committing || rebounding || dragging || widget.undo == null) return;
    committing = true;
    try {
      final undone = await widget.undo!();
      if (!mounted || undone == null) return;
      if (widget.haptics) HapticFeedback.selectionClick();
      returning = true;
      gone = null;
      // Come back from wherever the card was sent.
      if (undone == Decision.star) {
        dropStart = -MediaQuery.sizeOf(context).height * .45;
        offset = Offset(0, dropStart!);
      } else {
        // Just past the edge it left by. Its tilt follows the distance.
        final edge = (MediaQuery.sizeOf(context).width + width) / 2;
        offset = Offset((undone == left ? -1 : 1) * edge, -24);
      }
      await move(Offset.zero, duration: Motion.undo);
    } on TickerCanceled {
      return;
    } catch (_) {
      if (mounted) say(context, 'Could not undo this action.');
    } finally {
      if (mounted) {
        setState(() {
          committing = returning = false;
          dropStart = null;
        });
      }
    }
  }

  // Icons alone, named for screen readers and on long press. The heart fills as
  // the card is pulled up, and stays filled on an item already favourited.
  Widget action(Decision? d, {double pull = 0, double size = _large}) {
    final c = context.ink;
    final small = d == null || d == Decision.star;
    final heart = widget.favourited ? 1.0 : pull;
    final (fill, ink) = switch (d) {
      Decision.keep => (c.lime, c.contrast),
      Decision.trash => (c.blush, c.dangerText),
      Decision.star => (
        Color.alphaBlend(c.gold.withValues(alpha: .16 * heart), c.well),
        Color.lerp(c.text, c.gold, heart)!,
      ),
      null => (c.well, c.text),
    };
    final onTap = d == null
        ? (widget.undo == null ? null : undo)
        : () {
            if (!dragging) complete(d);
          };
    final button = Transform.scale(
      scale: context.still ? 1 : 1 + .14 * pull,
      child: Press(
        enabled: onTap != null,
        child: IconButton(
          tooltip: d == null ? 'Undo' : label(d),
          onPressed: onTap,
          style: IconButton.styleFrom(
            // Follows focus mode frame by frame, so it must not ease again.
            animationDuration: Duration.zero,
            backgroundColor: fill,
            disabledBackgroundColor: fill,
            foregroundColor: ink,
            disabledForegroundColor: ink.withValues(alpha: .35),
            fixedSize: Size.square(small ? _small : size),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: switch (d) {
            null => const SiftIcon(Glyph.undo, size: 21),
            Decision.trash => SiftIcon(Glyph.trash, size: 23 * size / _large),
            Decision.keep => SiftIcon(Glyph.keep, size: 24 * size / _large),
            Decision.star => SiftIcon(Glyph.heart, size: 21, fill: heart),
          },
        ),
      ),
    );
    if (d == null || widget.suggested == null) return button;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: d == widget.suggested ? 1 : 0),
      duration: context.time(Motion.sheet),
      curve: Curves.easeOutCubic,
      child: button,
      builder: (_, v, child) => CustomPaint(
        painter: _Suggestion(
          v,
          d == Decision.trash ? c.dangerText : tint(d),
          small ? _small : size,
        ),
        child: child,
      ),
    );
  }

  static const _small = 48.0, _large = 58.0, _gap = 16.0;
  // Delete and Keep in focus mode, where they are the only two.
  static const _focused = 70.0;

  @override
  Widget build(BuildContext context) {
    final hint = fill > 0
        ? Decision.star
        : offset.distance < 12 || rebounding || returning
        ? null
        : direction(
            offset * 12,
            Offset.zero,
            width,
            widget.reverse,
            widget.ratio,
          );
    final progress = fill > 0
        ? stackAdvance
        : (offset.distance / (width * .92)).clamp(0.0, 1.0);
    final risen = context.still ? progress : math.min(progress, _held);
    final below = widget.open != null;
    final line = math.max(
      below ? 44.0 : 28.0,
      MediaQuery.textScalerOf(context).scale(14) * 1.4,
    );
    final c = context.ink;
    final cleared = gone != null && widget.cards.firstOrNull?.key == gone;
    final words = AnimatedSwitcher(
      duration: context.time(const Duration(milliseconds: 120)),
      layoutBuilder: (current, previous) => Stack(
        alignment: below ? Alignment.centerLeft : Alignment.center,
        children: [...previous, ?current],
      ),
      child: cleared
          ? const SizedBox.shrink()
          : hint == null
          ? Text.rich(
              TextSpan(
                text: widget.caption,
                children: [
                  TextSpan(text: widget.detail, style: style(14, 450, c.muted)),
                ],
              ),
              key: const ValueKey('caption'),
              style: style(
                14,
                below ? 600 : 520,
                below ? c.text : c.lime,
              ).tabular,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            )
          : Row(
              key: ValueKey(hint),
              mainAxisSize: MainAxisSize.min,
              children: [
                SiftIcon(
                  switch (hint) {
                    Decision.keep => Glyph.keep,
                    Decision.trash => Glyph.trash,
                    Decision.star => Glyph.heart,
                  },
                  size: 18,
                  color: tint(hint),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label(hint),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style(
                      15,
                      650,
                      hint == Decision.trash ? c.dangerText : tint(hint),
                    ),
                  ),
                ),
              ],
            ),
    );
    final caption = SizedBox(
      height: line,
      child: Center(child: words),
    );
    // Folds away in focus mode, whose way out is beside the buttons.
    final details = SizedBox(
      height: line,
      child: Padding(
        padding: const EdgeInsets.only(left: 18, right: 8),
        child: Row(
          children: [
            Expanded(child: words),
            if (widget.toggleFocus != null)
              IconButton(
                tooltip: 'Focus mode',
                onPressed: widget.toggleFocus,
                style: IconButton.styleFrom(
                  foregroundColor: c.muted,
                  fixedSize: const Size.square(44),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const SiftIcon(Glyph.focus, size: 18),
              ),
          ],
        ),
      ),
    );
    return Column(
      children: [
        if (widget.open == null && widget.caption.isNotEmpty) caption,
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => TweenAnimationBuilder<double>(
              tween: Tween(end: widget.focus ? 1 : 0),
              duration: context.time(Motion.filter),
              curve: Curves.easeOutCubic,
              builder: (context, zoom, _) {
                // The caption sits right under the card, so leave it room.
                final under = below ? (line + 8) * (1 - zoom) : 0.0;
                final room = box.maxHeight - under;
                // Leaves the fanned cards room to show at both sides.
                width = math.min(
                  435 + 55 * zoom,
                  math.min(
                    (box.maxWidth - 28 + 12 * zoom) * .94,
                    room * (.75 + .05 * zoom),
                  ),
                );
                // Focus mode gives the photo the caption's room too, so it
                // grows taller as well as wider.
                final h = math.min(
                  width * (1.65 + .3 * zoom),
                  room * (.92 + .06 * zoom),
                );
                final card = Semantics(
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
                            widget.ratio,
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
                          direction(
                            pull,
                            v,
                            width,
                            widget.reverse,
                            widget.ratio,
                          ),
                          v,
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
                          if (widget.last && !context.still)
                            _Finished(cleared ? 1 : progress, c),
                          if (!cleared)
                            for (int i = widget.cards.length - 1; i >= 0; i--)
                              _card(i, risen, hint),
                        ],
                      ),
                    ),
                  ),
                );
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      card,
                      if (under > 0)
                        ClipRect(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            heightFactor: 1 - zoom,
                            child: Opacity(
                              opacity: 1 - zoom,
                              child: Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Entrance(
                                  widget.arrival,
                                  begin: .5,
                                  end: .95,
                                  child: details,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        SizedBox(height: below ? 8 : 12),
        ValueListenableBuilder<double>(
          valueListenable: dim,
          child: Entrance(widget.arrival, begin: .58, dy: 18, child: controls),
          builder: (context, value, child) => AnimatedOpacity(
            opacity: 1 - .65 * value,
            duration: context.time(Motion.press),
            child: child,
          ),
        ),
        const SizedBox(height: 10),
      ],
    );
  }

  Widget _controls() => TweenAnimationBuilder<double>(
    tween: Tween(end: widget.focus ? 0 : 1),
    duration: context.time(Motion.filter),
    curve: Curves.easeOutCubic,
    // Focus mode closes the row up around Delete and Keep.
    builder: (context, share, _) {
      final size = _focused + (_large - _focused) * share;
      return SizedBox(
        height: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _extra(share, Alignment.centerLeft, action(null)),
                action(left, size: size),
                SizedBox(width: _gap + 8 * (1 - share)),
                action(right, size: size),
                _extra(
                  share,
                  Alignment.centerRight,
                  ValueListenableBuilder<double>(
                    valueListenable: favouritePull,
                    builder: (_, value, _) =>
                        action(Decision.star, pull: value),
                  ),
                ),
              ],
            ),
            if (widget.focus && widget.toggleFocus != null)
              Positioned(
                right: 8,
                top: (size - 44) / 2,
                child: Opacity(
                  opacity: 1 - share,
                  child: IconButton(
                    tooltip: 'Exit focus mode',
                    onPressed: widget.toggleFocus,
                    style: IconButton.styleFrom(
                      foregroundColor: context.ink.lime,
                      fixedSize: const Size.square(44),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const SiftIcon(Glyph.unfocus, size: 18),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget _extra(double share, Alignment side, Widget child) => SizedBox(
    width: (_small + _gap) * share,
    child: IgnorePointer(
      ignoring: widget.focus,
      child: ExcludeSemantics(
        excluding: widget.focus,
        child: Opacity(
          opacity: share,
          child: OverflowBox(
            minWidth: _small,
            maxWidth: _small,
            alignment: side,
            child: child,
          ),
        ),
      ),
    ),
  );

  // Cards behind lean to opposite sides: one step left, then two to the right.
  // Interpolating by depth keeps each card in place as it moves up the stack.
  static double _fan(double depth) => depth < 0
      ? -depth * 3
      : depth <= 1
      ? -depth
      : math.min(1, -1 + (depth - 1) * 2);

  Widget _card(int i, double progress, Decision? hint) {
    final depth = i == 0 ? lag.value : i - progress + lag.value;
    // How far past its place the new front card has sprung.
    final spring = math.max(0.0, -depth);
    final drag = i == 0 ? offset : Offset.zero;
    final ratio = (drag.dx / width).clamp(-1.0, 1.0);
    final lift = (drag.distance / width * 3).clamp(0.0, 1.0);
    final motionScale = context.still ? 0.0 : 1.0;
    final bare = i == 0 && widget.lifted;
    final saving = i == 0 && fill > 0;
    // From 1 above the deck to 0 in place, while a favourite is undone.
    final dropping = i == 0 && dropStart != null
        ? (offset.dy / dropStart!).clamp(0.0, 1.0)
        : 0.0;
    final scale = saving
        ? 1 + .045 * releaseLift * (1 - fill) + .04 * fill - .18 * flight
        : dropping > 0
        ? 1 - .12 * dropping
        : 1 -
              depth * .017 -
              depth.clamp(0.0, 1.0) * .05 * spread +
              spring * .16 +
              lift * .045 * motionScale;
    final axis = rebounding ? reboundStart : drag;
    final horizontal = axis.dx.abs() >= axis.dy.abs();
    final reversed = axis.dx * drag.dx + axis.dy * drag.dy < 0;
    final strain = (drag.distance / (width * widget.ratio)).clamp(0.0, 1.0);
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
    final tilt = 3.2 + 1.8 * spread;
    final matrix = Matrix4.identity()
      ..setEntry(3, 2, .00135 * motionScale)
      ..rotateZ(_fan(depth) * tilt * math.pi / 180 + ratio * .14 * motionScale)
      ..rotateY(-ratio * .36 * motionScale)
      ..scaleByDouble(
        scale * (1 + (horizontal ? stretch : -stretch * .6)),
        scale * (1 + (horizontal ? -stretch * .6 : stretch)),
        1,
        1,
      );
    return Transform.translate(
      key: ValueKey(widget.cards[i].key ?? i),
      offset: drag.translate(_fan(depth) * (10 + 12 * spread), -60 * spring),
      child: Opacity(
        opacity: saving ? 1 - flight : 1 - dropping,
        child: Transform(
          alignment: Alignment.center,
          transform: matrix,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.all(_corner),
              // Dark surfaces are separated by the hairline below instead.
              boxShadow: context.ink == InkSet.dark || bare
                  ? null
                  : [
                      BoxShadow(
                        color: context.ink.scrim.withValues(alpha: .1),
                        offset: Offset(0, 6 + 8 * lift),
                        blurRadius: 20 + lift * 12,
                      ),
                    ],
            ),
            child: ClipRRect(
              borderRadius: const BorderRadius.all(_corner),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(child: widget.cards[i]),
                  if (context.ink == InkSet.dark && !bare)
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: const BorderRadius.all(_corner),
                          border: Border.all(color: context.ink.line),
                        ),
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
                        borderRadius: const BorderRadius.all(_corner),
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
                          duration: context.time(Motion.badge),
                          reverseDuration: context.time(Motion.press),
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

// A thin ring just outside a button, which itself stays as it always is.
class _Suggestion extends CustomPainter {
  const _Suggestion(this.shown, this.color, this.size);
  final double shown, size;
  final Color color;
  @override
  void paint(Canvas canvas, Size box) {
    if (shown == 0) return;
    canvas.drawCircle(
      box.center(Offset.zero),
      size / 2 + 1.5 + 2.5 * shown,
      Paint()
        ..color = color.withValues(alpha: .6 * shown)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_Suggestion old) =>
      old.shown != shown || old.color != color || old.size != size;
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
        RRect.fromRectAndRadius(bounds.deflate(inset), _DeckState._corner),
      );
    }
    canvas.drawPath(wash, Paint()..color = gold.withValues(alpha: .30));
  }

  @override
  bool shouldRepaint(_GoldWash old) =>
      old.progress != progress || old.gold != gold;
}

// Drawn behind the last card, stroke by stroke as the card moves off it.
class _Finished extends StatelessWidget {
  const _Finished(this.progress, this.ink);
  final double progress;
  final InkSet ink;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Center(
      child: Opacity(
        opacity: (progress * 2).clamp(0.0, 1.0),
        child: Transform.scale(
          scale: .86 + .14 * progress,
          child: Container(
            width: 88,
            height: 88,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: ink.leaf),
            child: CustomPaint(
              size: const Size.square(44),
              painter: _Stroke(
                Curves.easeOutCubic.transform(
                  ((progress - .15) / .85).clamp(0.0, 1.0),
                ),
                ink.lime,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Stroke extends CustomPainter {
  const _Stroke(this.progress, this.color);
  final double progress;
  final Color color;
  static final _line = Glyph.keep.path.computeMetrics().first;
  @override
  void paint(Canvas canvas, Size size) {
    if (progress == 0) return;
    canvas.scale(size.width / 24);
    canvas.drawPath(
      _line.extractPath(0, _line.length * progress),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_Stroke old) =>
      old.progress != progress || old.color != color;
}
