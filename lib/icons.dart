import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:path_drawing/path_drawing.dart';

// Sift's own icons, weighted to sit well at the sizes the swipe screen uses.
// Path data is in a 24 × 24 box and parsed once.
enum Glyph {
  undo('M4.6 11.4a7.5 7.5 0 1 1 2.15 5.85 M4.2 6.8v4.8h4.8', 2.15),
  trash(
    'M9.5 3.6c0-.88.72-1.6 1.6-1.6h1.8c.88 0 1.6.72 1.6 1.6v1.1h4.1c.66 0 1.2.54 1.2 1.2s-.54 1.2-1.2 1.2H5.4c-.66 0-1.2-.54-1.2-1.2s.54-1.2 1.2-1.2h4.1V3.6Z '
    'M6.4 8.7h11.2l-.72 10.62A2.9 2.9 0 0 1 14 22H10a2.9 2.9 0 0 1-2.88-2.68L6.4 8.7Z '
    'M10.75 12a.9.9 0 0 0-.9.9v4.6a.9.9 0 0 0 1.8 0v-4.6a.9.9 0 0 0-.9-.9Z '
    'M14.15 12.9a.9.9 0 1 0-1.8 0v4.6a.9.9 0 0 0 1.8 0v-4.6Z',
  ),
  keep('M5.2 12.6L9.8 17.2L18.8 7.6', 2.9),
  heart(
    'M12 20.1c-.3 0-.6-.1-.85-.28C6.9 16.7 3.6 13.7 3.6 9.65A4.75 4.75 0 0 1 8.35 4.9c1.48 0 2.86.72 3.65 1.86.79-1.14 2.17-1.86 3.65-1.86a4.75 4.75 0 0 1 4.75 4.75c0 4.05-3.3 7.05-7.55 10.17-.25.18-.55.28-.85.28Z',
    2.15,
  ),
  focus(
    'M4 9V6.5A2.5 2.5 0 0 1 6.5 4H9 M15 4h2.5A2.5 2.5 0 0 1 20 6.5V9 M20 15v2.5a2.5 2.5 0 0 1-2.5 2.5H15 M9 20H6.5A2.5 2.5 0 0 1 4 17.5V15',
    1.95,
  ),
  unfocus(
    'M9 4v2.5A2.5 2.5 0 0 1 6.5 9H4 M20 9h-2.5A2.5 2.5 0 0 1 15 6.5V4 M15 20v-2.5a2.5 2.5 0 0 1 2.5-2.5H20 M4 15h2.5A2.5 2.5 0 0 1 9 17.5V20',
    1.95,
  ),
  // Tiles of different heights, as in the tab bar.
  bento(
    'M4.3 1.8h4.1a2.5 2.5 0 0 1 2.5 2.5v6.5a2.5 2.5 0 0 1-2.5 2.5h-4.1a2.5 2.5 0 0 1-2.5-2.5v-6.5a2.5 2.5 0 0 1 2.5-2.5Z M15.6 1.8h4.1a2.5 2.5 0 0 1 2.5 2.5v1.7a2.5 2.5 0 0 1-2.5 2.5h-4.1a2.5 2.5 0 0 1-2.5-2.5v-1.7a2.5 2.5 0 0 1 2.5-2.5Z M4.3 15.5h4.1a2.5 2.5 0 0 1 2.5 2.5v1.7a2.5 2.5 0 0 1-2.5 2.5h-4.1a2.5 2.5 0 0 1-2.5-2.5v-1.7a2.5 2.5 0 0 1 2.5-2.5Z M15.6 10.7h4.1a2.5 2.5 0 0 1 2.5 2.5v6.5a2.5 2.5 0 0 1-2.5 2.5h-4.1a2.5 2.5 0 0 1-2.5-2.5v-6.5a2.5 2.5 0 0 1 2.5-2.5Z',
  ),
  back('M14.5 18l-6-6 6-6', 2.2),
  grow(
    'M14 10l6-6 M15 4h5v5 M10 14l-6 6 M9 20H4v-5 M14 14l6 6 M20 15v5h-5 M10 10L4 4 M4 9V4h5',
    2.1,
  ),
  tiles(
    'M5.6 4h3a1.6 1.6 0 0 1 1.6 1.6v3a1.6 1.6 0 0 1-1.6 1.6h-3a1.6 1.6 0 0 1-1.6-1.6v-3a1.6 1.6 0 0 1 1.6-1.6Z M15.4 4h3a1.6 1.6 0 0 1 1.6 1.6v3a1.6 1.6 0 0 1-1.6 1.6h-3a1.6 1.6 0 0 1-1.6-1.6v-3a1.6 1.6 0 0 1 1.6-1.6Z M5.6 13.8h3a1.6 1.6 0 0 1 1.6 1.6v3a1.6 1.6 0 0 1-1.6 1.6h-3a1.6 1.6 0 0 1-1.6-1.6v-3a1.6 1.6 0 0 1 1.6-1.6Z M15.4 13.8h3a1.6 1.6 0 0 1 1.6 1.6v3a1.6 1.6 0 0 1-1.6 1.6h-3a1.6 1.6 0 0 1-1.6-1.6v-3a1.6 1.6 0 0 1 1.6-1.6Z',
    2,
  ),
  slide('M6.5 7l5 5-5 5 M12.5 7l5 5-5 5', 1.9),
  medal(
    'M12 2.6a6.2 6.2 0 1 1 0 12.4a6.2 6.2 0 1 1 0-12.4Z M12 6.6a2.2 2.2 0 1 1 0 4.4a2.2 2.2 0 1 1 0-4.4Z M8.2 14l-1.4 7.4L12 18.6l5.2 2.8L15.8 14',
    2,
  );

  const Glyph(this.data, [this.stroke]);
  final String data;
  // Null for a solid shape.
  final double? stroke;
  static final _paths = <Glyph, Path>{};
  Path get path =>
      _paths[this] ??= parseSvgPathData(data)..fillType = PathFillType.evenOdd;
}

class SiftIcon extends StatelessWidget {
  const SiftIcon(
    this.glyph, {
    super.key,
    this.size,
    this.color,
    this.fill = 0,
    this.lead = 0,
  });
  final Glyph glyph;
  final double? size;
  final Color? color;
  // How much of an outline is filled in.
  final double fill;
  // How far the second chevron of [Glyph.slide] has run ahead, from 0 to 1.
  final double lead;
  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    return CustomPaint(
      size: Size.square(size ?? theme.size ?? 24),
      painter: _GlyphPainter(glyph, color ?? theme.color!, fill, lead),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.glyph, this.color, this.fill, this.lead);
  static final _chevron = parseSvgPathData('M6.5 7l5 5-5 5');
  final Glyph glyph;
  final Color color;
  final double fill, lead;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    if (glyph == Glyph.slide && lead != 0) {
      final pen = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = glyph.stroke!
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      for (final (x, alpha) in [
        (-.7 * lead, 1 - .5 * lead.clamp(0.0, 1.0)),
        (6 + 1.6 * lead, 1.0),
      ]) {
        canvas.drawPath(
          _chevron.shift(Offset(x, 0)),
          pen..color = color.withValues(alpha: color.a * alpha),
        );
      }
      return;
    }
    final solid = glyph.stroke == null ? 1.0 : fill;
    if (solid > 0) {
      canvas.drawPath(
        glyph.path,
        Paint()..color = color.withValues(alpha: color.a * solid),
      );
    }
    if (glyph.stroke case final width?) {
      canvas.drawPath(
        glyph.path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph ||
      old.color != color ||
      old.fill != fill ||
      old.lead != lead;
}

// Statistics, as three outlined columns. They stand as tall as the Delete icon
// and their walls are as heavy as the gear's. [play] sends a ripple through the
// columns, and rests at 0 or 1.
class BarsIcon extends CustomPainter {
  const BarsIcon(this.color, [this.play = 1]);
  final Color color;
  final double play;
  static const stroke = 2.0;
  // Outer width, the space between, and how tall each column is.
  static const _wide = 5.6, _apart = 1.8, _foot = 22.0;
  static const _tall = [14.4, 20.0, 9.2];
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    const left = (24 - 3 * _wide - 2 * _apart) / 2;
    for (int i = 0; i < 3; i++) {
      final t = ((play - .13 * i) / .74).clamp(0.0, 1.0);
      // Gives, then rises a little past its height before it rests.
      final wave = t == 0 || t == 1
          ? 0.0
          : -math.sin(2 * math.pi * t) * (1 - t) * .62;
      final tall = (_tall[i] * (1 + wave)).clamp(_wide, 21.6);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            left + i * (_wide + _apart),
            _foot - tall,
            left + i * (_wide + _apart) + _wide,
            _foot,
          ).deflate(stroke / 2),
          const Radius.circular(1.5),
        ),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(BarsIcon old) => old.color != color || old.play != play;
}
