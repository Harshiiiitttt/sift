import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'design.dart';
import 'gallery.dart';
import 'media.dart';

// The front thumbnail turns over to reveal the Sift mark at the trigger.
class SiftRefresh extends StatefulWidget {
  const SiftRefresh({
    super.key,
    required this.onRefresh,
    required this.builder,
    this.haptics = true,
    this.photos = const [],
  });
  final Future<void> Function() onRefresh;
  // The scroll view must use these physics, which hand over the pull.
  final Widget Function(BuildContext context, ScrollPhysics physics) builder;
  final bool haptics;
  final List<Media> photos;

  // How far the page has to move, and where it waits during the refresh.
  static const trigger = 62.0, hold = 56.0;
  @override
  State<SiftRefresh> createState() => _SiftRefreshState();
}

enum _Phase { idle, pulling, refreshing }

class _SiftRefreshState extends State<SiftRefresh>
    with TickerProviderStateMixin {
  static const _reach = 120.0;
  // How far the page is drawn down, in logical pixels.
  late final pull = AnimationController.unbounded(vsync: this, value: 0);
  late final spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  );
  late final physics = _PullPhysics(this);
  _Phase phase = _Phase.idle;
  // Finger travel behind the pull, before resistance.
  double travel = 0;
  bool armed = false;

  @override
  void dispose() {
    pull.dispose();
    spin.dispose();
    super.dispose();
  }

  // Takes what it needs of a drag and returns the rest to the scroll view.
  double take(ScrollMetrics at, double offset) {
    if (phase == _Phase.refreshing) return offset;
    if (phase == _Phase.idle) {
      if (offset <= 0 || at.pixels > at.minScrollExtent + .5) return offset;
      phase = _Phase.pulling;
      armed = false;
      // Catch a page that is still settling where it is.
      final from = pull.value.clamp(0.0, _reach * .98);
      pull.stop();
      travel = -_reach * math.log(1 - from / _reach);
    }
    final next = travel + offset;
    travel = math.max(0, next);
    pull.value = _reach * (1 - math.exp(-travel / _reach));
    final ready = pull.value >= SiftRefresh.trigger;
    if (ready && !armed && widget.haptics) HapticFeedback.selectionClick();
    armed = ready;
    if (next > 0) return 0;
    phase = _Phase.idle;
    return next;
  }

  void release(PointerEvent event) {
    if (phase != _Phase.pulling) return;
    if (armed && event is! PointerCancelEvent) {
      refresh();
    } else {
      phase = _Phase.idle;
      settle(0);
    }
  }

  void settle(double to) {
    if (context.still) {
      pull.value = to;
      return;
    }
    pull.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 300, damping: 28),
        pull.value,
        to,
        0,
        tolerance: const Tolerance(distance: .2, velocity: 2),
        snapToEnd: true,
      ),
    );
  }

  Future<void> refresh() async {
    setState(() => phase = _Phase.refreshing);
    final still = context.still;
    settle(SiftRefresh.hold);
    bool done = false;
    final work = Future.sync(
      widget.onRefresh,
    ).catchError((_) {}).whenComplete(() => done = true);
    try {
      if (still) {
        await work;
      } else {
        // Return to the logo before folding the stack away.
        do {
          await spin.forward(from: 0).orCancel;
        } while (!done);
      }
    } on TickerCanceled {
      return;
    }
    if (!mounted) return;
    setState(() => phase = _Phase.idle);
    armed = false;
    settle(0);
  }

  @override
  Widget build(BuildContext context) {
    final previews = [
      for (final photo in widget.photos.take(3))
        MediaTile(photo, duration: false, radius: 5),
    ];
    final busy = phase == _Phase.refreshing;
    return Listener(
      onPointerUp: release,
      onPointerCancel: release,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Align(
            alignment: Alignment.topCenter,
            child: Semantics(
              liveRegion: busy,
              label: busy ? 'Refreshing' : null,
              child: AnimatedBuilder(
                animation: Listenable.merge([pull, spin]),
                builder: (context, _) {
                  final drawn = pull.value;
                  if (drawn <= 0) return const SizedBox.shrink();
                  final t = (drawn / SiftRefresh.trigger).clamp(0.0, 1.0);
                  final still = context.still;
                  final spread = still || busy ? 1.0 : t;
                  final turns = still
                      ? 1.0
                      : busy
                      ? 1 + 2 * Curves.easeInOut.transform(spin.value)
                      : t;
                  return SizedBox(
                    height: drawn,
                    child: Center(
                      child: ExcludeSemantics(
                        child: OverflowBox(
                          maxWidth: 76,
                          maxHeight: 46,
                          child: Opacity(
                            opacity: t,
                            child: _PhotoStack(
                              previews: previews,
                              spread: spread,
                              angle: math.pi * turns,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          AnimatedBuilder(
            animation: pull,
            child: widget.builder(context, physics),
            builder: (_, child) => Transform.translate(
              offset: Offset(0, math.max(0, pull.value)),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoStack extends StatelessWidget {
  const _PhotoStack({
    required this.previews,
    required this.spread,
    required this.angle,
  });
  final List<Widget> previews;
  final double spread, angle;

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final back = math.cos(angle) < 0;
    Widget card(int index, {bool logo = false}) => Container(
      width: 31,
      height: 36,
      padding: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        color: logo ? c.lime : c.line,
        borderRadius: BorderRadius.circular(6),
      ),
      child: logo
          ? Center(
              child: CustomPaint(
                key: const ValueKey('refresh-mark'),
                size: const Size.square(20),
                painter: MarkPainter(c.contrast),
              ),
            )
          : index < previews.length
          ? previews[index]
          : Icon(Icons.landscape_outlined, color: c.muted, size: 18),
    );
    return Stack(
      alignment: Alignment.center,
      children: [
        for (final side in [-1, 1])
          Transform.translate(
            offset: Offset(side * 15 * spread, 2),
            child: Transform.rotate(
              angle: side * .28 * spread,
              child: Transform.scale(scale: .88, child: card(side < 0 ? 1 : 2)),
            ),
          ),
        Transform(
          key: const ValueKey('refresh-front'),
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, .004)
            ..rotateY(back ? angle - math.pi : angle),
          child: card(0, logo: back),
        ),
      ],
    );
  }
}

class _PullPhysics extends AlwaysScrollableScrollPhysics {
  const _PullPhysics(this.host, {super.parent});
  final _SiftRefreshState host;
  @override
  _PullPhysics applyTo(ScrollPhysics? ancestor) =>
      _PullPhysics(host, parent: buildParent(ancestor));
  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    final rest = host.take(position, offset);
    return rest == 0 ? 0 : super.applyPhysicsToUserOffset(position, rest);
  }
}
