import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'design.dart';
import 'gallery.dart';
import 'store.dart';

// What a filter is about. Kinds of media add up, and different subjects narrow
// each other down. An item has one review state, so only one can be asked for.
enum Subject { kind, favourite, review }

enum LibraryFilter {
  photos('Photos', Subject.kind),
  videos('Videos', Subject.kind),
  screenshots('Screenshots', Subject.kind),
  stars('Favourites', Subject.favourite),
  unreviewed('Unreviewed', Subject.review),
  reviewed('Reviewed', Subject.review),
  pending('Pending', Subject.review);

  const LibraryFilter(this.label, this.subject);
  final String label;
  final Subject subject;

  bool fits(Sift s, Media m) => switch (this) {
    photos => !m.video,
    videos => m.video,
    screenshots => m.screenshot,
    stars => s.favourites.contains(m.key),
    unreviewed => !s.states.containsKey(m.key),
    reviewed => s.states.containsKey(m.key),
    pending => s.states[m.key] == Decision.trash,
  };
}

// The filters in use, in the order they were chosen.
class LibraryFilters {
  final _on = <LibraryFilter>{};
  List<LibraryFilter> get on => _on.toList(growable: false);
  bool get isEmpty => _on.isEmpty;
  bool has(LibraryFilter f) => _on.contains(f);

  void toggle(LibraryFilter f) {
    if (_on.remove(f)) return;
    if (f.subject == Subject.review) {
      _on.removeWhere((e) => e.subject == Subject.review);
    }
    _on.add(f);
  }

  void clear() => _on.clear();

  bool Function(Media m) test(Sift s) {
    final subjects = [
      for (final subject in Subject.values)
        [
          for (final f in _on)
            if (f.subject == subject) f,
        ],
    ].where((group) => group.isNotEmpty).toList();
    return (m) => subjects.every((group) => group.any((f) => f.fits(s, m)));
  }
}

// A filter that fills with colour when chosen, and shows a cross to let it go.
// All of it is one target, so the cross is as easy to hit as the word.
class LibraryChip extends StatelessWidget {
  const LibraryChip(
    this.label, {
    super.key,
    required this.selected,
    required this.onTap,
    this.removable = true,
  });
  final String label;
  final bool selected, removable;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      hint: selected && removable ? 'Removes this filter' : null,
      onTap: onTap,
      excludeSemantics: true,
      child: Press(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          // Drawn 34 high inside a 44 high target.
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: selected ? 1 : 0),
              duration: context.time(Motion.chip),
              curve: Curves.easeOutCubic,
              builder: (context, t, _) {
                final ink = Color.lerp(c.muted, c.contrast, t)!;
                // The cross follows once the colour is there, and leaves first.
                final cross = removable
                    ? Curves.easeOutCubic.transform(
                        ((t - .25) / .75).clamp(0.0, 1.0),
                      )
                    : 0.0;
                return CustomPaint(
                  painter: _ChipFill(c.well, c.lime, t),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 34),
                    child: Padding(
                      padding: EdgeInsets.only(left: 14, right: 14 - 4 * cross),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(label, maxLines: 1, style: style(14, 600, ink)),
                          if (cross > 0)
                            ClipRect(
                              child: Align(
                                alignment: Alignment.centerRight,
                                widthFactor: cross,
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 5),
                                  child: Transform.scale(
                                    scale: .4 + .6 * cross,
                                    child: Icon(
                                      LucideIcons.x,
                                      size: 14,
                                      color: ink.withValues(alpha: cross),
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
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _ChipFill extends CustomPainter {
  const _ChipFill(this.rest, this.chosen, this.t);
  final Color rest, chosen;
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    void pill(Rect rect, Color color) => canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(size.height / 2)),
      Paint()..color = color,
    );
    final all = Offset.zero & size;
    pill(all, rest);
    if (t == 0) return;
    // Grows out from the middle of the chip.
    pill(
      Rect.fromCenter(
        center: all.center,
        width: size.width * (.55 + .45 * t),
        height: size.height * (.6 + .4 * t),
      ),
      chosen.withValues(alpha: chosen.a * t),
    );
  }

  @override
  bool shouldRepaint(_ChipFill old) =>
      old.t != t || old.rest != rest || old.chosen != chosen;
}

// Children in a row that glide to their new places when their order changes.
// A child growing or shrinking simply pushes the rest along with it.
class GlidingRow extends StatefulWidget {
  const GlidingRow({super.key, required this.children, this.gap = 8});
  // Each needs a key of its own.
  final List<Widget> children;
  final double gap;
  @override
  State<GlidingRow> createState() => _GlidingRowState();
}

class _GlidingRowState extends State<GlidingRow>
    with SingleTickerProviderStateMixin {
  late final glide = AnimationController(vsync: this, value: 1);

  @override
  void dispose() {
    glide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    glide.duration = context.time(Motion.reorder);
    return _Gliding(
      glide: glide,
      gap: widget.gap,
      still: context.still,
      children: widget.children,
    );
  }
}

class _Gliding extends MultiChildRenderObjectWidget {
  const _Gliding({
    required this.glide,
    required this.gap,
    required this.still,
    required super.children,
  });
  final AnimationController glide;
  final double gap;
  final bool still;
  @override
  RenderGliding createRenderObject(BuildContext context) =>
      RenderGliding(glide, gap, still);
  @override
  void updateRenderObject(BuildContext context, RenderGliding box) => box
    ..gap = gap
    ..still = still;
}

class _GlideData extends ContainerBoxParentData<RenderBox> {
  // Its place in the row the last time round, and how far it still has to go.
  int? index;
  double behind = 0;
}

class RenderGliding extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _GlideData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _GlideData> {
  RenderGliding(this.glide, this._gap, this.still);
  final AnimationController glide;
  bool still;
  double _gap;
  set gap(double value) {
    if (_gap == value) return;
    _gap = value;
    markNeedsLayout();
  }

  // Set by a layout that moved something, until the animation has restarted.
  bool _waiting = false;
  double get _left =>
      _waiting ? 1 : 1 - Curves.easeOutCubic.transform(glide.value);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    glide.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    glide.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _GlideData) child.parentData = _GlideData();
  }

  Offset _at(_GlideData data) => data.offset.translate(data.behind * _left, 0);

  @override
  void performLayout() {
    double x = 0, tall = 0;
    final children = getChildrenAsList();
    final before = [
      for (final child in children) _at(child.parentData! as _GlideData).dx,
    ];
    bool moved = false;
    for (final (i, child) in children.indexed) {
      child.layout(const BoxConstraints(), parentUsesSize: true);
      final data = child.parentData! as _GlideData;
      if (data.index != null && data.index != i) moved = true;
      data.offset = Offset(x, 0);
      // An empty child takes no gap either.
      x += child.size.width == 0 ? 0 : child.size.width + _gap;
      if (child.size.height > tall) tall = child.size.height;
    }
    for (final (i, child) in children.indexed) {
      final data = child.parentData! as _GlideData;
      if (moved) {
        data.behind = data.index == null || still
            ? 0
            : before[i] - data.offset.dx;
      }
      data
        ..index = i
        ..offset = Offset(data.offset.dx, (tall - child.size.height) / 2);
    }
    size = constraints.constrain(Size(x > 0 ? x - _gap : 0, tall));
    if (moved && !still) {
      _waiting = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _waiting = false;
        if (attached) glide.forward(from: 0);
      });
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    RenderBox? child = firstChild;
    while (child != null) {
      final data = child.parentData! as _GlideData;
      context.paintChild(child, offset + _at(data));
      child = data.nextSibling;
    }
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final at = _at(child.parentData! as _GlideData);
    transform.translateByDouble(at.dx, at.dy, 0, 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    RenderBox? child = lastChild;
    while (child != null) {
      final data = child.parentData! as _GlideData;
      final hit = result.addWithPaintOffset(
        offset: _at(data),
        position: position,
        hitTest: (result, at) => child!.hitTest(result, position: at),
      );
      if (hit) return true;
      child = data.previousSibling;
    }
    return false;
  }
}
