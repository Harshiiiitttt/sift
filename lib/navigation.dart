import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'design.dart';

class SiftNav extends StatefulWidget {
  const SiftNav({super.key, required this.index, required this.select});
  final int index;
  final ValueChanged<int> select;
  @override
  State<SiftNav> createState() => _SiftNavState();
}

class _SiftNavState extends State<SiftNav> with SingleTickerProviderStateMixin {
  static const tabs = [
    (LucideIcons.house, 'Home'),
    (LucideIcons.layers, 'Clean'),
    (LucideIcons.images, 'Library'),
    (LucideIcons.settings, 'Settings'),
  ];
  late final motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 430),
    value: 1,
  );
  late double from = widget.index.toDouble();
  late double to = from;
  // The leading pill travels in ~230 ms, overshoots slightly, then compresses.
  double center(double t) =>
      from +
      (to - from) *
          const Cubic(.25, .66, .37, 1.13).transform((t * 1.24).clamp(0, 1));
  @override
  void didUpdateWidget(SiftNav oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      from = center(motion.value);
      to = widget.index.toDouble();
      if (context.still) {
        motion.value = 1;
      } else {
        motion.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.ink;
    final height = math.max(
      56.0,
      40 + MediaQuery.textScalerOf(context).scale(12),
    );
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: Center(
        heightFactor: 1,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 440),
          height: height + 12,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(80),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .15),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final slot = box.maxWidth / 4;
              return AnimatedBuilder(
                animation: motion,
                builder: (context, _) {
                  final t = motion.value;
                  final x = center(t);
                  final stretch = math.sin(math.pi * (t * 1.55).clamp(0, 1));
                  Widget pill(double at, double width, double h, Color color) =>
                      Positioned(
                        left: ((at + .5) * slot - width * .5).clamp(
                          0,
                          box.maxWidth - width,
                        ),
                        top: (height - h) / 2,
                        width: width,
                        height: h,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(height),
                          ),
                        ),
                      );
                  return Stack(
                    children: [
                      if (t < 1)
                        pill(
                          from +
                              (to - from) * Curves.easeInOutCubic.transform(t),
                          slot,
                          height * .96,
                          colors.muted.withValues(alpha: .14),
                        ),
                      pill(
                        x,
                        slot *
                            (.98 +
                                .34 * stretch -
                                .045 * math.sin(t * math.pi * 3)),
                        height * (1 - .16 * stretch),
                        colors.lime,
                      ),
                      for (int i = 0; i < 4; i++)
                        Positioned(
                          left: i * slot,
                          top: 0,
                          width: slot,
                          height: height,
                          child: Builder(
                            builder: (context) {
                              final proximity = (1 - (i - x).abs() * 1.65)
                                  .clamp(0.0, 1.0);
                              final color = Color.lerp(
                                colors.muted,
                                colors.contrast,
                                proximity,
                              )!;
                              final pop = i == widget.index
                                  ? math.sin(t * math.pi * 2) *
                                        math.sin(t * math.pi)
                                  : 0.0;
                              return Semantics(
                                button: true,
                                selected: i == widget.index,
                                label: tabs[i].$2,
                                excludeSemantics: true,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => widget.select(i),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Transform.translate(
                                        offset: Offset(0, -6 * pop),
                                        child: Transform.scale(
                                          scale: 1 + .16 * pop,
                                          child: Icon(
                                            tabs[i].$1,
                                            color: color,
                                            size: 21,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          tabs[i].$2,
                                          style: style(11, 650, color),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
