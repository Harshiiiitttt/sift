import 'dart:async';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'design.dart';

// A slim handle at the right edge that appears while scrolling. Dragging it
// moves through the whole grid and names the place reached.
class DateScrubber extends StatefulWidget {
  const DateScrubber({
    super.key,
    required this.controller,
    required this.label,
    required this.child,
    this.enabled = true,
    this.bottom = 0,
  });
  final ScrollController controller;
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
    final c = context.ink;
    return LayoutBuilder(
      builder: (context, box) {
        final track = box.maxHeight - widget.bottom - size - 8;
        void drag(double y) {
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
              AnimatedBuilder(
                animation: widget.controller,
                builder: (context, _) {
                  final p = widget.controller.hasClients
                      ? widget.controller.position
                      : null;
                  final max = p != null && p.hasContentDimensions
                      ? p.maxScrollExtent
                      : 0.0;
                  if (max <= 0) return const SizedBox.shrink();
                  final top = (p!.pixels / max).clamp(0.0, 1.0) * track + 4;
                  return Stack(
                    children: [
                      Positioned(
                        top: top,
                        right: 0,
                        height: size,
                        child: IgnorePointer(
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
                                            shape: StadiumBorder(
                                              side: BorderSide(color: c.line),
                                            ),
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
                                              horizontal: 15,
                                              vertical: 10,
                                            ),
                                            child: Text(
                                              widget.label(
                                                p.pixels.clamp(0.0, max),
                                                box.maxWidth,
                                              ),
                                              style: style(14, 650, c.text),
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
                                      final area =
                                          this.context.findRenderObject()!
                                              as RenderBox;
                                      drag(
                                        area.globalToLocal(d.globalPosition).dy,
                                      );
                                    },
                                    onVerticalDragEnd: (_) => end(),
                                    onVerticalDragCancel: () {
                                      if (dragging) end();
                                    },
                                    child: SizedBox(
                                      width: 38,
                                      height: size,
                                      child: Center(
                                        child: AnimatedContainer(
                                          duration: context.time(Motion.badge),
                                          width: dragging ? 26 : 20,
                                          height: 42,
                                          decoration: BoxDecoration(
                                            color: dragging ? c.lime : c.scrim,
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                          ),
                                          child: Icon(
                                            LucideIcons.chevronsUpDown,
                                            size: 15,
                                            color: dragging
                                                ? c.contrast
                                                : c.onMedia.text,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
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
}
