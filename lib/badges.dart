import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'store.dart';

// One achievement for each milestone. The names and artwork are kept in the
// same order as [milestones].
class Achievement {
  const Achievement(this.place, this.size, this.name, this.play);
  final int place, size;
  final String name;
  // How long its unlock takes, in milliseconds.
  final int play;
  String get requirement => 'Delete ${milestoneLabel(size)} of files';
}

const achievements = [
  Achievement(0, 100000000, 'First Sweep', 800),
  Achievement(1, 500000000, 'Space Maker', 1050),
  Achievement(2, 1000000000, 'Gallery Guardian', 1150),
  Achievement(3, 2000000000, 'Space Sculptor', 1200),
  Achievement(4, 5000000000, 'Master Sifter', 1300),
  Achievement(5, 10000000000, 'Sift Legend', 1500),
];
Achievement achievement(int size) =>
    achievements.firstWhere((a) => a.size == size);

// A medal at rest, or part of the way through its unlock.
class Medal extends StatelessWidget {
  const Medal(
    this.award, {
    super.key,
    required this.earned,
    this.size = 104,
    this.play,
    this.tilt,
  });
  final Achievement award;
  final bool earned;
  final double size;
  final ValueListenable<double>? play;
  // How far it is turned towards each side, from -1 to 1.
  final ValueListenable<Offset>? tilt;
  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.square(size),
      painter: MedalPainter(
        award.place,
        earned: earned,
        dark: Theme.of(context).brightness == Brightness.dark,
        play: play,
        tilt: tilt,
      ),
    ),
  );
}

// Draws in a box from -50 to 50, whatever the size on screen.
class MedalPainter extends CustomPainter {
  MedalPainter(
    this.place, {
    required this.earned,
    required this.dark,
    this.play,
    this.tilt,
  }) : super(repaint: Listenable.merge([play, tilt]));
  final int place;
  final bool earned, dark;
  final ValueListenable<double>? play;
  final ValueListenable<Offset>? tilt;

  @override
  void paint(Canvas canvas, Size size) {
    final t = earned ? play?.value ?? 1.0 : 1.0;
    if (t <= 0) return;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.shortestSide / 100);
    final forge = _Forge(canvas, t, earned, dark, tilt?.value ?? Offset.zero);
    switch (place) {
      case 0:
        _sweep(forge);
      case 1:
        _maker(forge);
      case 2:
        _guardian(forge);
      case 3:
        _sculptor(forge);
      case 4:
        _master(forge);
      default:
        _legend(forge);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(MedalPainter old) =>
      old.place != place ||
      old.earned != earned ||
      old.dark != dark ||
      old.play != play ||
      old.tilt != tilt;
}

// The tools every medal is made with. Light falls from the upper left, and
// moves across the metal as the medal is tilted.
class _Forge {
  _Forge(this.canvas, this.t, this.earned, this.dark, this.tilt);
  final Canvas canvas;
  final double t;
  final bool earned, dark;
  final Offset tilt;

  double part(double from, double to, [Curve curve = Curves.easeOutCubic]) =>
      curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

  // Overshoots once and comes to rest.
  double spring(double from, double to) {
    final p = ((t - from) / (to - from)).clamp(0.0, 1.0);
    return p == 1 ? 1 : 1 - math.exp(-5.2 * p) * math.cos(9.4 * p);
  }

  // A locked medal keeps its relief in one quiet material.
  Color tone(Color c) {
    if (earned) return c;
    final light = c.computeLuminance();
    return Color.lerp(
      dark ? const Color(0xff1c1c1c) : const Color(0xffa9aea2),
      dark ? const Color(0xff505050) : const Color(0xffe6e9e1),
      math.sqrt(light),
    )!.withValues(alpha: c.a);
  }

  Shader line(Rect area, List<Color> colors, [List<double>? stops]) {
    final lean = Alignment(-.75 + tilt.dx * .8, -1 + tilt.dy * .5);
    return LinearGradient(
      begin: lean,
      end: Alignment(-lean.x, -lean.y),
      colors: [for (final c in colors) tone(c)],
      stops: stops,
    ).createShader(area);
  }

  void fill(Path path, List<Color> colors, [List<double>? stops]) => canvas
      .drawPath(path, Paint()..shader = line(path.getBounds(), colors, stops));

  void flat(Path path, Color color) =>
      canvas.drawPath(path, Paint()..color = tone(color));

  // Brushed round the middle, as on a turned disc.
  void spun(Path path, List<Color> colors, [double turn = 0]) =>
      canvas.drawPath(
        path,
        Paint()
          ..shader = SweepGradient(
            colors: [for (final c in colors) tone(c)],
            transform: GradientRotation(turn + tilt.dx * 1.3 - tilt.dy * .7),
          ).createShader(const Rect.fromLTRB(-50, -50, 50, 50)),
      );

  void edge(Path path, Color light, Color shade, double width) =>
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeJoin = StrokeJoin.round
          ..shader = line(path.getBounds(), [light, shade]),
      );

  void wire(Path path, Color color, double width) => canvas.drawPath(
    path,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = tone(color),
  );

  void shadow(Path path, [double strength = 1]) {
    if (!earned) return;
    canvas.drawPath(
      path.shift(const Offset(0, 2.4)),
      Paint()
        ..color = Colors.black.withValues(alpha: (dark ? .5 : .2) * strength)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.6),
    );
  }

  // Sift's own mark, [wide] units across and standing [deep] off the surface.
  void mark(
    double wide,
    List<Color> face, {
    required Color light,
    required Color shade,
    double deep = .7,
    Offset at = Offset.zero,
  }) {
    final path = siftMark.transform(
      (Matrix4.translationValues(at.dx, at.dy, 0)
            ..scaleByDouble(wide / 100, wide / 100, 1, 1)
            ..translateByDouble(-50, -50, 0, 1))
          .storage,
    );
    flat(path.shift(Offset(deep, deep * 1.3)), shade);
    flat(path.shift(Offset(-deep * .6, -deep * .8)), light);
    fill(path, face);
  }

  // One band of light that crosses [path], and is gone at either end.
  void glint(Path path, double p, [double strength = .75]) {
    if (!earned || p <= 0 || p >= 1) return;
    final x = -75 + 150 * p;
    canvas
      ..save()
      ..clipPath(path)
      ..transform((Matrix4.identity()..setEntry(0, 1, -.38)).storage);
    canvas.drawRect(
      Rect.fromLTRB(x - 15, -60, x + 15, 60),
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          Offset(x - 15, 0),
          Offset(x + 15, 0),
          [
            const Color(0x00ffffff),
            Colors.white.withValues(alpha: strength * .75),
            const Color(0x00ffffff),
          ],
          const [0, .55, 1],
        ),
    );
    canvas.restore();
  }

  // A few slivers thrown clear of the rim, gone before they fall.
  void burst(double p, int count, List<Color> colors, double from, double by) {
    if (!earned || p <= 0 || p >= 1) return;
    final out = Curves.easeOutCubic.transform(p);
    for (int i = 0; i < count; i++) {
      final way = 2 * math.pi * (i + .5 * (i % 2)) / count - math.pi / 2;
      final near = from + by * out * (i.isEven ? 1 : .72);
      final long = (i.isEven ? 4.6 : 2.6) * (1 - p);
      canvas.drawLine(
        Offset.fromDirection(way, near),
        Offset.fromDirection(way, near + long),
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = i.isEven ? 1.5 : 1.1
          ..color = colors[i % colors.length].withValues(
            alpha: (2.2 * (1 - p)).clamp(0.0, 1.0),
          ),
      );
    }
  }

  void within(VoidCallback draw, {double scale = 1, double turn = 0}) {
    canvas
      ..save()
      ..rotate(turn)
      ..scale(scale);
    draw();
    canvas.restore();
  }

  void faded(double alpha, VoidCallback draw) {
    if (alpha <= 0) return;
    if (alpha >= 1) return draw();
    canvas.saveLayer(
      const Rect.fromLTRB(-70, -70, 70, 70),
      Paint()..color = Colors.white.withValues(alpha: alpha),
    );
    draw();
    canvas.restore();
  }
}

// The two interlocking halves of the logo, in a box of 100.
final siftMark = () {
  final half = Path()
    ..addRRect(RRect.fromLTRBR(35, 6, 99, 34, const Radius.circular(14)))
    ..addPath(
      Path()
        ..moveTo(24, 23)
        ..quadraticBezierTo(23, 32, 33, 41)
        ..lineTo(45, 53)
        ..lineTo(24, 53)
        ..cubicTo(4, 53, 5, 30, 24, 23)
        ..close(),
      Offset.zero,
    );
  final turned = Matrix4.translationValues(100, 100, 0)..rotateZ(math.pi);
  return Path()
    ..addPath(half, Offset.zero)
    ..addPath(half, Offset.zero, matrix4: turned.storage);
}();

Path _polygon(List<Offset> points) => Path()..addPolygon(points, true);
Path _round(double r) =>
    Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: r));
Path _hole(Path outer, Path inner) => Path()
  ..fillType = PathFillType.evenOdd
  ..addPath(outer, Offset.zero)
  ..addPath(inner, Offset.zero);

// 1. First Sweep: a smooth lime enamel pebble on a small hanging loop.
Path _pebble(double r) {
  final path = Path();
  for (int i = 0; i < 96; i++) {
    final a = 2 * math.pi * i / 96;
    double side(double v) => v.sign * math.pow(v.abs(), 2 / 3.3).toDouble();
    final x = r * side(math.cos(a)), y = r * side(math.sin(a)) + 3;
    i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
  }
  return path..close();
}

final _pebbles = [_pebble(39), _pebble(34.6), _pebble(30.6)];
final _loop = _hole(_round(8.4), _round(4.6)).shift(const Offset(0, -39.5));

void _sweep(_Forge f) {
  final pop = f.spring(0, 1);
  f.faded(f.part(0, .16), () {
    f.within(scale: .35 + .65 * pop, turn: -.35 * (1 - pop), () {
      final [rim, well, line] = _pebbles;
      f
        ..shadow(rim)
        ..fill(_loop, const [
          Color(0xffeaffd8),
          Color(0xff7fb95c),
          Color(0xff4c7f33),
        ])
        ..fill(rim, const [
          Color(0xfff2ffe6),
          Color(0xff9cd578),
          Color(0xff4f8536),
        ])
        ..fill(well, const [
          Color(0xffb4e892),
          Color(0xffc5f4a5),
          Color(0xffdcfcc4),
        ])
        ..edge(well, const Color(0xff69a34a), const Color(0xfff4ffe9), 1.1)
        ..wire(line, const Color(0x3d3f6f2a), .7);
      f.canvas
        ..save()
        ..clipPath(well);
      // Enamel is glassy, so it carries one soft reflection.
      f.flat(
        Path()
          ..moveTo(-40, -40)
          ..lineTo(40, -40)
          ..lineTo(40, -17)
          ..quadraticBezierTo(2, -20, -40, 6)
          ..close(),
        Colors.white.withValues(alpha: f.earned ? .22 : .06),
      );
      f.canvas.restore();
      f.mark(
        37,
        const [Color(0xff4d8232), Color(0xff2e5320)],
        light: const Color(0xffeeffdf),
        shade: const Color(0xff24411a),
        at: const Offset(0, 3),
      );
    });
  });
}

// 2. Space Maker: a silver disc held inside a separate reeded ring.
final _reeded = () {
  final path = Path();
  const teeth = 56;
  for (int i = 0; i < teeth * 4; i++) {
    final a = 2 * math.pi * i / (teeth * 4);
    final r = i % 4 < 2 ? 46.0 : 44.2;
    final p = Offset.fromDirection(a, r);
    i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
  }
  return _hole(path..close(), _round(38.6));
}();
const _silver = [
  Color(0xfffafbfc),
  Color(0xffa3a9b0),
  Color(0xffe9ecef),
  Color(0xff83898f),
  Color(0xfff4f6f7),
  Color(0xff9aa0a7),
  Color(0xffdfe3e6),
  Color(0xff8d9399),
  Color(0xfffafbfc),
];

void _maker(_Forge f) {
  final turned = f.part(0, .7, Curves.easeOutCubic);
  final spin = -2.6 * (1 - turned);
  final light = f.part(.6, 1, Curves.easeInOut);
  final disc = _round(33.6);
  f.faded(f.part(0, .2), () {
    f.within(scale: .55 + .45 * f.spring(0, .75), () {
      f
        ..shadow(_round(45))
        ..within(turn: spin, () {
          f.spun(_reeded, _silver, .5);
          // Four pins hold the disc in its ring.
          for (int i = 0; i < 4; i++) {
            f.within(turn: math.pi / 4 + i * math.pi / 2, () {
              f.fill(
                Path()..addRRect(
                  RRect.fromLTRBR(31, -3.4, 40, 3.4, const Radius.circular(1)),
                ),
                const [Color(0xffe6e9ec), Color(0xff858b92)],
              );
            });
          }
        })
        ..edge(_round(38.6), const Color(0xff70767c), Colors.white, .9)
        ..edge(_round(44), Colors.white, const Color(0xff757b81), .8)
        ..spun(disc, _silver.reversed.toList(), spin * -.35)
        ..edge(disc, Colors.white, const Color(0xff676d73), 1.3);
      // Engraved scale, cut dark on one side and bright on the other.
      f.within(turn: spin * .4, () {
        for (int i = 0; i < 60; i++) {
          final a = 2 * math.pi * i / 60;
          final long = i % 5 == 0;
          final from = Offset.fromDirection(a, long ? 26.2 : 28);
          final to = Offset.fromDirection(a, 30.4);
          for (final (c, by) in const [
            (Color(0xb3ffffff), Offset(.4, .4)),
            (Color(0xff5f656b), Offset.zero),
          ]) {
            f.canvas.drawLine(
              from + by,
              to + by,
              Paint()
                ..color = f.tone(c)
                ..strokeWidth = long ? .9 : .55,
            );
          }
        }
      });
      f
        ..wire(_round(24), const Color(0x99565c62), .55)
        ..mark(
          29,
          const [Color(0xff4d5359), Color(0xff7b8187)],
          light: const Color(0xff363b40),
          shade: Colors.white,
          deep: .5,
        )
        ..glint(_hole(_round(46), Path()), light);
    });
  });
}

// 3. Gallery Guardian: a champagne gold shield with laurel round the mark.
Path _shield(double s) =>
    (Path()
          ..moveTo(0, -45)
          ..cubicTo(8, -37.5, 20, -34.5, 33, -35.5)
          ..quadraticBezierTo(38.5, -36, 39, -30.5)
          ..cubicTo(41, -3, 35, 27, 0, 46)
          ..cubicTo(-35, 27, -41, -3, -39, -30.5)
          ..quadraticBezierTo(-38.5, -36, -33, -35.5)
          ..cubicTo(-20, -34.5, -8, -37.5, 0, -45)
          ..close())
        .transform(
          (Matrix4.translationValues(
            0,
            -2 * (1 - s),
            0,
          )..scaleByDouble(s, s, 1, 1)).storage,
        );
final _shields = [
  for (final s in const [1.0, .9, .84, .8]) _shield(s),
];
final _leaf = Path()
  ..moveTo(0, 0)
  ..quadraticBezierTo(3.6, -4.6, 9.4, 0)
  ..quadraticBezierTo(3.6, 3.6, 0, 0)
  ..close();

void _guardian(_Forge f) {
  final rise = f.spring(0, .62);
  const gold = [Color(0xfffff7df), Color(0xffdcb871), Color(0xff8a642b)];
  f.burst(
    f.part(.42, .98, Curves.linear),
    14,
    const [Color(0xffe6c47c), Color(0xfffff0c9)],
    40,
    13,
  );
  f.faded(f.part(0, .16), () {
    f.within(scale: .4 + .6 * rise, () {
      final [outer, groove, inner, field] = _shields;
      f
        ..shadow(outer)
        ..fill(outer, gold, const [0, .45, 1])
        ..edge(outer, const Color(0xfffffcf0), const Color(0xff6d4c1d), 1.1)
        // The rim falls into a groove and rises again before the field.
        ..fill(groove, gold.reversed.toList(), const [0, .55, 1])
        ..fill(inner, gold, const [0, .5, 1])
        ..fill(
          field,
          const [Color(0xff8d6529), Color(0xffc1934a), Color(0xff9a6f30)],
          const [0, .55, 1],
        )
        ..edge(field, const Color(0xff5f4316), const Color(0xfffff3cf), 1);
      // Beading along the groove.
      for (final metric in _shields[1].computeMetrics()) {
        const beads = 44;
        for (int i = 0; i < beads; i++) {
          final at = metric
              .getTangentForOffset(metric.length * i / beads)!
              .position;
          f.canvas.drawCircle(
            at * 1.045,
            .85,
            Paint()..color = f.tone(const Color(0xfffff3d0)),
          );
        }
      }
      // Each branch opens leaf by leaf from its stem.
      for (final side in const [1.0, -1.0]) {
        f.canvas
          ..save()
          ..scale(side, 1);
        for (int i = 0; i < 7; i++) {
          final open = f.part(.2 + .045 * i, .42 + .045 * i);
          if (open == 0) continue;
          final a = 1.27 - i * .33;
          final at = Offset(math.cos(a) * 23.6, math.sin(a) * 23.6 - 3);
          for (final lean in const [-.62, .5]) {
            f.canvas
              ..save()
              ..translate(at.dx, at.dy)
              ..rotate(a - math.pi / 2 + lean)
              ..scale(open * (1 - .04 * i) * 1.12);
            f
              ..flat(_leaf.shift(const Offset(.5, .8)), const Color(0xff5c4015))
              ..fill(_leaf, const [Color(0xfffffaea), Color(0xffe2bb74)]);
            f.canvas.restore();
          }
        }
        f.canvas.restore();
      }
      f
        ..mark(
          25,
          const [Color(0xfffffdf4), Color(0xfff0cf90)],
          light: const Color(0xfffffefa),
          shade: const Color(0xff55390f),
          deep: .8,
          at: const Offset(0, -4.5),
        )
        ..glint(outer, f.part(.5, 1, Curves.easeInOut), .85);
    });
  });
}

// 4. Space Sculptor: an emerald-cut stone, built from its own facets.
List<Offset> _cut(double w, double h, double c) => [
  Offset(-w + c, -h),
  Offset(w - c, -h),
  Offset(w, -h + c),
  Offset(w, h - c),
  Offset(w - c, h),
  Offset(-w + c, h),
  Offset(-w, h - c),
  Offset(-w, -h + c),
];
final _cuts = [
  _cut(37, 47, 15),
  _cut(32.5, 42.5, 12.8),
  _cut(25.5, 35.5, 9.6),
  _cut(19.5, 29.5, 7),
];

void _sculptor(_Forge f) {
  const deep = Color(0xff053b2a), mid = Color(0xff0f8a60);
  const pale = Color(0xffa5f3cf);
  final table = f.part(.4, .74, Curves.easeOutBack);
  final whole = _polygon(_cuts.first);
  f.faded(f.part(.62, .8), () => f.shadow(whole));
  for (int i = 0; i < 8; i++) {
    final from = .045 * i;
    final home = f.part(from, from + .46, Curves.easeOutCubic);
    if (home == 0) continue;
    Offset at(int ring, int corner) => _cuts[ring][corner % 8];
    final middle = (at(0, i) + at(0, i + 1)) / 2;
    final way = middle / middle.distance;
    // How squarely this side faces the light.
    final sun = Offset(-.55 + f.tilt.dx, -.83 + f.tilt.dy);
    final facing = ((way.dx * sun.dx + way.dy * sun.dy) / sun.distance + 1) / 2;
    f.canvas.save();
    final out = way * 26 * (1 - home);
    f.canvas
      ..translate(out.dx + middle.dx, out.dy + middle.dy)
      ..rotate((i.isEven ? .7 : -.7) * (1 - home))
      ..translate(-middle.dx, -middle.dy);
    final alpha = (home * 2.4).clamp(0.0, 1.0);
    for (int ring = 0; ring < 3; ring++) {
      final lit = ring.isEven ? facing : 1 - facing * .82;
      final colour = Color.lerp(
        Color.lerp(deep, mid, (lit * 1.7).clamp(0, 1))!,
        pale,
        ((lit - .62) * 1.7).clamp(0, 1),
      )!;
      final facet = _polygon([
        at(ring, i),
        at(ring, i + 1),
        at(ring + 1, i + 1),
        at(ring + 1, i),
      ]);
      // The girdle is thin enough for light to pass through.
      f
        ..flat(facet, colour.withValues(alpha: alpha * (ring == 0 ? .82 : 1)))
        ..wire(
          facet,
          Color.lerp(colour, pale, .45)!.withValues(alpha: alpha * .6),
          .5,
        );
    }
    f.canvas.restore();
  }
  if (table > 0) {
    final top = _polygon(_cuts.last);
    f.within(scale: table, () {
      f
        ..fill(
          top,
          const [Color(0xff18a673), Color(0xff0a5c41), Color(0xff06402d)],
          const [0, .5, 1],
        )
        ..edge(top, const Color(0xffc9ffe5), const Color(0xff0c6a4a), .9);
      // Light returned from the back of the stone.
      f.canvas
        ..save()
        ..clipPath(top);
      f
        ..flat(
          _polygon(const [
            Offset(-19.5, -8),
            Offset(6, -29.5),
            Offset(13, -29.5),
            Offset(-19.5, 2),
          ]),
          Colors.white.withValues(alpha: f.earned ? .2 : .06),
        )
        ..flat(
          _polygon(const [
            Offset(19.5, 9),
            Offset(-4, 29.5),
            Offset(-1, 29.5),
            Offset(19.5, 13),
          ]),
          Colors.white.withValues(alpha: f.earned ? .13 : .05),
        );
      f.canvas.restore();
    });
  }
  final set = f.spring(.56, .96);
  if (f.t > .56) {
    f.within(scale: .5 + .5 * set, () {
      f.mark(
        27,
        const [Color(0xfffffdf4), Color(0xffd9cfae), Color(0xfffaf5e2)],
        light: Colors.white,
        shade: const Color(0xff032a1e),
        deep: .8,
        at: f.tilt * 1.2,
      );
    });
  }
  f.glint(whole, f.part(.68, 1, Curves.easeInOut), .55);
}

// 5. Master Sifter: two crossed platinum squares round a floating sapphire.
List<Offset> _star(double far, double near, [int points = 8]) => [
  for (int i = 0; i < points * 2; i++)
    Offset.fromDirection(
      math.pi * i / points - math.pi / 2,
      i.isEven ? far : near,
    ),
];
final _starOuter = _star(48, 37.4), _starInner = _star(35.4, 27.6);

void _master(_Forge f) {
  final lock = f.part(0, .66, Curves.easeOutCubic);
  // Turns past its place by a hair, then locks.
  final snap = f.part(.6, .78, Curves.linear);
  final turn =
      -math.pi * .75 * (1 - lock) + .05 * math.sin(math.pi * snap) * (1 - snap);
  final frame = _polygon(_starOuter), opening = _polygon(_starInner);
  f.faded(f.part(0, .18), () {
    f.within(scale: .72 + .28 * lock, turn: turn, () {
      f.shadow(_hole(frame, opening));
      for (int i = 0; i < 16; i++) {
        final a = _starOuter[i], b = _starOuter[(i + 1) % 16];
        final way = (a + b) / 2;
        final face = way.direction + turn + (i.isEven ? .5 : -.5);
        final lit = (math.cos(face + 2.1 - f.tilt.dx + f.tilt.dy * .6) + 1) / 2;
        final facet = _polygon([a, b, _starInner[(i + 1) % 16], _starInner[i]]);
        f
          ..flat(
            facet,
            Color.lerp(const Color(0xff6f7884), const Color(0xfffbfcff), lit)!,
          )
          ..wire(facet, const Color(0x80ffffff), .35);
      }
      f
        ..edge(frame, Colors.white, const Color(0xff59616c), .9)
        ..edge(opening, const Color(0xff4d5560), Colors.white, .9);
      // A sapphire set at each point.
      for (int i = 0; i < 8; i++) {
        final at = Offset.fromDirection(math.pi * i / 4 - math.pi / 2, 41);
        f.canvas.drawCircle(
          at,
          1.7,
          Paint()..color = f.tone(const Color(0xff2555c4)),
        );
        f.canvas.drawCircle(
          at + const Offset(-.45, -.5),
          .55,
          Paint()..color = f.tone(const Color(0xffcfe0ff)),
        );
      }
    });
  });
  final grown = f.spring(.22, .72);
  if (f.t > .22) {
    f.within(scale: .3 + .7 * grown, () {
      final rim = _star(26.4, 26.4, 4), crown = _star(17.5, 17.5, 4);
      f.fill(_polygon(_star(27.6, 27.6, 4)), const [
        Colors.white,
        Color(0xff7d8793),
        Color(0xffeef1f5),
      ]);
      for (int i = 0; i < 8; i++) {
        final way = (rim[i] + rim[(i + 1) % 8]).direction;
        final lit = (math.cos(way + 2.1 - f.tilt.dx + f.tilt.dy * .6) + 1) / 2;
        final facet = _polygon([
          rim[i],
          rim[(i + 1) % 8],
          crown[(i + 1) % 8],
          crown[i],
        ]);
        f
          ..flat(
            facet,
            Color.lerp(
              const Color(0xff0a1f5e),
              i.isEven ? const Color(0xff6ea0ff) : const Color(0xff3f74e6),
              lit,
            )!,
          )
          ..wire(facet, const Color(0x5cbfd4ff), .4);
      }
      final table = _polygon(crown);
      f
        ..fill(table, const [
          Color(0xff3c70e0),
          Color(0xff17399c),
          Color(0xff0c2366),
        ])
        ..edge(table, const Color(0xffbcd2ff), const Color(0xff1b3f9f), .6);
    });
  }
  // The emblem floats above the stone, so it moves further and casts a shadow.
  final land = f.part(.55, .86, Curves.easeOutCubic);
  if (land > 0) {
    final up = 1 + .5 * (1 - land);
    f.faded(land, () {
      f.within(scale: up, () {
        final at = f.tilt * 2.6;
        if (f.earned) {
          f.canvas.drawPath(
            siftMark.transform(
              (Matrix4.translationValues(1.2 - at.dx * .4, 2.6 - at.dy * .4, 0)
                    ..scaleByDouble(.23, .23, 1, 1)
                    ..translateByDouble(-50, -50, 0, 1))
                  .storage,
            ),
            Paint()
              ..color = const Color(0x99040d2c)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2),
          );
        }
        f.mark(
          23,
          const [Colors.white, Color(0xffc3cad4), Color(0xfff3f5f8)],
          light: Colors.white,
          shade: const Color(0xff6a7480),
          deep: .55,
          at: at,
        );
      });
    });
  }
  f.glint(_hole(frame, Path()), f.part(.7, 1, Curves.easeInOut), .7);
}

// 6. Sift Legend: an obsidian crest with titanium-edged wings.
const _titanium = [
  Color(0xffe9e4f5),
  Color(0xff9d8fd0),
  Color(0xff6fa9d6),
  Color(0xff86d6c4),
  Color(0xffe6d9a8),
  Color(0xffd59bb6),
  Color(0xffe9e4f5),
];
// Blades on the right, from the top one down. Each is swept out and up.
final _blades = [
  for (final (tipX, tipY, rootTop, rootLow) in const [
    (42.0, -47.0, -31.0, -7.0),
    (49.0, -29.0, -21.0, 5.0),
    (48.0, -9.0, -9.0, 17.0),
    (41.0, 11.0, 4.0, 29.0),
  ])
    Path()
      ..moveTo(13, rootTop)
      ..quadraticBezierTo(tipX * .66, rootTop - 1, tipX, tipY)
      ..quadraticBezierTo(tipX * 1.03, tipY + 19, tipX * .56, rootLow - 1)
      ..lineTo(13, rootLow)
      ..close(),
];
List<Offset> _hex(double w, double h, double c) => [
  Offset(0, -h),
  Offset(w, -h + c),
  Offset(w, h - c),
  Offset(0, h),
  Offset(-w, h - c),
  Offset(-w, -h + c),
];
final _crest = _polygon(_hex(25, 45, 17));
final _crestIn = _polygon(_hex(22, 41.4, 15.4));
final _crestLine = _polygon(_hex(17.6, 34.4, 12.6));

void _legend(_Forge f) {
  f.burst(
    f.part(.6, 1, Curves.linear),
    18,
    const [Color(0xffc5f4a5), Color(0xffe9e4f5), Color(0xff86d6c4)],
    45,
    14,
  );
  final rise = f.part(0, .34);
  f.faded(f.part(.05, .3), () => f.shadow(_crest));
  // The wings unfold from behind the core, the lowest pair first.
  for (int i = 3; i >= 0; i--) {
    final from = .2 + .075 * (3 - i);
    final open = f.part(from, from + .3, Curves.easeOutBack);
    final seen = f.part(from, from + .1);
    if (seen == 0) continue;
    for (final side in const [1.0, -1.0]) {
      f.canvas
        ..save()
        ..scale(side, 1)
        ..translate(12, 6)
        ..rotate((1 - open) * (1.05 + .1 * i))
        ..scale(.55 + .45 * open)
        ..translate(-12, -6);
      final blade = _blades[i];
      f
        ..shadow(blade, .55 * seen)
        ..fill(
          blade,
          [
            for (final c in const [
              Color(0xff474653),
              Color(0xff17171d),
              Color(0xff08080b),
            ])
              c.withValues(alpha: seen),
          ],
          const [0, .45, 1],
        );
      f.canvas.drawPath(
        blade,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.35
          ..strokeJoin = StrokeJoin.round
          ..shader = f.line(blade.getBounds(), [
            for (final c in side > 0 ? _titanium : _titanium.reversed)
              c.withValues(alpha: seen),
          ]),
      );
      // A lime inlay runs along the spine of each blade.
      final b = blade.getBounds();
      final glow = f.part(from + .22, from + .4);
      if (glow > 0) {
        final tip = Offset(b.right - 5, b.top + 9.5);
        final root = Offset(28, b.top + b.height * .62);
        f.canvas.drawLine(
          root,
          Offset.lerp(root, tip, glow)!,
          Paint()
            ..strokeWidth = 1
            ..strokeCap = StrokeCap.round
            ..color = f.tone(const Color(0xffc5f4a5)),
        );
      }
      f.canvas.restore();
    }
  }
  f.faded(f.part(0, .14), () {
    f.within(scale: .4 + .6 * rise, turn: .5 * (1 - rise), () {
      f
        ..spun(_crest, _titanium, -.8)
        ..edge(_crest, Colors.white, const Color(0xff4b4565), .7)
        ..fill(
          _crestIn,
          const [Color(0xff3b3a46), Color(0xff121217), Color(0xff050507)],
          const [0, .42, 1],
        );
      // Obsidian breaks into broad glassy planes.
      f.canvas
        ..save()
        ..clipPath(_crestIn);
      final slide = f.tilt.dx * 6;
      f
        ..flat(
          _polygon([
            Offset(-24 + slide, -30),
            Offset(3 + slide, -44),
            Offset(-6 + slide, 0),
            Offset(-24 + slide, 14),
          ]),
          Colors.white.withValues(alpha: f.earned ? .1 : .05),
        )
        ..flat(
          _polygon([
            Offset(24 + slide, 4),
            Offset(6 + slide, 18),
            Offset(0 + slide, 44),
            Offset(24 + slide, 30),
          ]),
          const Color(0xffa99be0).withValues(alpha: f.earned ? .12 : .05),
        );
      f.canvas.restore();
    });
  });
  // The lime line draws itself round the core.
  final drawn = f.part(.42, .72, Curves.easeInOutCubic);
  if (drawn > 0) {
    for (final m in _crestLine.computeMetrics()) {
      f.wire(
        drawn >= 1 ? _crestLine : m.extractPath(0, m.length * drawn),
        const Color(0xffc5f4a5),
        1.15,
      );
    }
  }
  final land = f.spring(.56, .9);
  if (f.t > .56) {
    f.within(scale: 1.6 - .6 * land, () {
      f.faded(f.part(.56, .66), () {
        f.mark(
          26,
          const [Color(0xfff0ffe3), Color(0xffc5f4a5), Color(0xff7fc057)],
          light: Colors.white,
          shade: const Color(0xff2b4a1b),
          deep: .95,
          at: f.tilt * 2.2,
        );
      });
    });
  }
  final stud = f.part(.66, .8, Curves.easeOutBack);
  for (final y in const [-24.5, 24.5]) {
    if (stud <= 0) break;
    f.fill(
      _polygon([
        Offset(0, y - 3.2 * stud),
        Offset(2.4 * stud, y),
        Offset(0, y + 3.2 * stud),
        Offset(-2.4 * stud, y),
      ]),
      const [Colors.white, Color(0xffa8dd84)],
    );
  }
  f.glint(
    _blades.fold(
      Path()..addPath(_crest, Offset.zero),
      (all, b) => all
        ..addPath(b, Offset.zero)
        ..addPath(
          b,
          Offset.zero,
          matrix4: Matrix4.diagonal3Values(-1, 1, 1).storage,
        ),
    ),
    f.part(.72, 1, Curves.easeInOut),
    .6,
  );
}
