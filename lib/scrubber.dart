import 'dart:async';
import 'package:flutter/material.dart';
import 'design.dart';

// While the handle is moving, rows fly past too fast to see. This keeps their
// photos from loading until it slows down.
class ScrubPhysics extends ScrollPhysics {
  const ScrubPhysics(this.moving, {this.held, super.parent});
  // Time since the handle last moved.
  final Stopwatch moving;
  // Whether another gesture, such as a pinch, has the grid.
  final ValueGetter<bool>? held;
  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) =>
      held?.call() ?? false
      ? 0
      : super.applyPhysicsToUserOffset(position, offset);
  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) => held?.call() ?? false
      ? null
      : super.createBallisticSimulation(position, velocity);
  @override
  ScrubPhysics applyTo(ScrollPhysics? ancestor) =>
      ScrubPhysics(moving, held: held, parent: buildParent(ancestor));
  @override
  bool recommendDeferredLoading(
    double velocity,
    ScrollMetrics metrics,
    BuildContext context,
  ) =>
      moving.isRunning && moving.elapsedMilliseconds < 110 ||
      super.recommendDeferredLoading(velocity, metrics, context);
}

// A slim handle at the right edge that appears while scrolling. Dragging it
// moves through the whole grid and names the place reached.
class DateScrubber extends StatefulWidget {
  const DateScrubber({
    super.key,
    required this.controller,
    required this.moving,
    required this.label,
    required this.child,
    this.enabled = true,
    this.bottom = 0,
  });
  final ScrollController controller;
  final Stopwatch moving;
  final String Function(double offset, double width) label;
  final bool enabled;
  // Space at the end of the track left for the navigation bar.
  final double bottom;
  final Widget child;
  @override
  State<DateScrubber> createState() => _DateScrubberState();
}

class _DateScrubberState extends State<DateScrubber> {
  static const size = 52.0;
  bool visible = false, dragging = false;
  double grip = 0;
  Timer? idle;

  @override
  void dispose() {
    idle?.cancel();
    super.dispose();
  }

  void show() {
    idle?.cancel();
    if (!visible) setState(() => visible = true);
    if (!dragging) idle = Timer(const Duration(milliseconds: 1200), hide);
  }

  void hide() {
    if (mounted) setState(() => visible = false);
  }

  void end() {
    setState(() => dragging = false);
    show();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final track = box.maxHeight - widget.bottom - size - 8;
        void drag(double y) {
          widget.moving
            ..reset()
            ..start();
          final p = widget.controller.position;
          widget.controller.jumpTo(
            ((y - grip) / track).clamp(0.0, 1.0) * p.maxScrollExtent,
          );
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            NotificationListener<ScrollUpdateNotification>(
              onNotification: (_) {
                if (widget.enabled) show();
                return false;
              },
              child: widget.child,
            ),
            if (widget.enabled && track > size)
              // Only the position follows the scroll. The handle is built once.
              AnimatedBuilder(
                animation: widget.controller,
                child: RepaintBoundary(child: handle(context, box, drag)),
                builder: (context, child) {
                  final p = widget.controller.hasClients
                      ? widget.controller.position
                      : null;
                  final max = p != null && p.hasContentDimensions
                      ? p.maxScrollExtent
                      : 0.0;
                  if (max <= 0) return const SizedBox.shrink();
                  return Stack(
                    children: [
                      Positioned(
                        top: (p!.pixels / max).clamp(0.0, 1.0) * track + 4,
                        right: 0,
                        height: size,
                        child: child!,
                      ),
                    ],
                  );
                },
              ),
          ],
        );
      },
    );
  }

  String place(double width) {
    final p = widget.controller.hasClients ? widget.controller.position : null;
    if (p == null || !p.hasContentDimensions) return '';
    return widget.label(p.pixels.clamp(0.0, p.maxScrollExtent), width);
  }

  Widget handle(
    BuildContext context,
    BoxConstraints box,
    void Function(double y) drag,
  ) {
    final c = context.ink;
    return IgnorePointer(
      ignoring: !visible,
      child: ExcludeSemantics(
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: context.time(Motion.filter),
          child: Row(
            children: [
              IgnorePointer(
                child: AnimatedOpacity(
                  opacity: dragging ? 1 : 0,
                  duration: context.time(Motion.filter),
                  child: AnimatedScale(
                    scale: dragging ? 1 : .8,
                    alignment: Alignment.centerRight,
                    duration: context.time(Motion.badge),
                    curve: Curves.easeOutBack,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        shape: StadiumBorder(side: BorderSide(color: c.line)),
                        color: c.surface,
                        shadows: const [
                          BoxShadow(
                            color: Color(0x33000000),
                            blurRadius: 14,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: ListenableBuilder(
                          listenable: dragging
                              ? widget.controller
                              : const AlwaysStoppedAnimation(0),
                          builder: (_, _) => Text(
                            place(box.maxWidth),
                            style: style(13, 600, c.text).tabular,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              GestureDetector(
                key: const ValueKey('scrubber'),
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: (d) {
                  grip = d.localPosition.dy + 4;
                  setState(() => dragging = true);
                  show();
                },
                onVerticalDragUpdate: (d) {
                  final area = this.context.findRenderObject()! as RenderBox;
                  drag(area.globalToLocal(d.globalPosition).dy);
                },
                onVerticalDragEnd: (_) => end(),
                onVerticalDragCancel: () {
                  if (dragging) end();
                },
                child: SizedBox(
                  width: 44,
                  height: size,
                  child: Align(
                    alignment: const Alignment(.8, 0),
                    child: AnimatedContainer(
                      duration: context.time(Motion.badge),
                      width: dragging ? 8 : 6,
                      height: 44,
                      decoration: BoxDecoration(
                        color: c.lime,
                        borderRadius: BorderRadius.circular(4),
                        // Keeps the thumb visible over any photo.
                        border: Border.all(
                          color: c.bg,
                          strokeAlign: BorderSide.strokeAlignOutside,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
