import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'design.dart';
import 'gallery.dart';
import 'store.dart';

// Badges for space freed. One that is new pops in with a glow and a little
// confetti, the first time it is seen and never again.
class BadgeShelf extends StatefulWidget {
  const BadgeShelf(this.s, {super.key});
  final Sift s;
  @override
  State<BadgeShelf> createState() => _BadgeShelfState();
}

class _BadgeShelfState extends State<BadgeShelf>
    with SingleTickerProviderStateMixin {
  // In milliseconds. The page arrives, then each new badge in turn.
  static const _length = 2100, _wait = 320, _apart = 150;
  late final party = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _length),
  );
  // The badges being celebrated now.
  List<int> fresh = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    celebrate();
  }

  @override
  void didUpdateWidget(BadgeShelf old) {
    super.didUpdateWidget(old);
    celebrate();
  }

  void celebrate() {
    final earned = widget.s.newBadges;
    if (earned.isEmpty || party.isAnimating || !TickerMode.of(context)) return;
    if (earned.every(fresh.contains)) return;
    fresh = earned;
    final still = context.still;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (still) {
        party.value = 1;
      } else {
        party.forward(from: 0);
        if (widget.s.flag('haptic', true)) HapticFeedback.lightImpact();
      }
      // Saved as it starts, so leaving early does not bring it back.
      widget.s.celebrated(earned).ignore();
    });
  }

  @override
  void dispose() {
    party.dispose();
    super.dispose();
  }

  double _part(int from, int length) =>
      ((party.value * _length - from) / length).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final freed = widget.s.recovered;
    final next = badges.where((b) => b > freed).firstOrNull;
    return Panel(
      radius: 26,
      padding: const EdgeInsets.fromLTRB(12, 18, 12, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, size) in badges.indexed)
            Expanded(child: _badge(c, i, size, freed, next == size)),
        ],
      ),
    );
  }

  Widget _badge(InkSet c, int i, int size, int freed, bool next) {
    final earned = freed >= size;
    final name = milestoneLabel(size);
    final note = earned
        ? 'Earned'
        : next
        ? '${bytes(size - freed)} to go'
        : 'Locked';
    final order = fresh.indexOf(size);
    final celebrating = order >= 0;
    return Semantics(
      label: '$name freed badge, $note',
      excludeSemantics: true,
      child: Column(
        children: [
          SizedBox(
            height: 84,
            child: AnimatedBuilder(
              animation: party,
              builder: (context, _) {
                final moving = celebrating && party.value < 1;
                final from = _wait + _apart * order;
                final pop = moving ? _part(from, 520) : 1.0;
                final burst = moving ? _part(from + 180, 1200) : 1.0;
                final spring = Curves.easeOutBack.transform(pop);
                return CustomPaint(
                  painter: moving
                      ? _Glow(_part(from + 60, 1300), c.lime)
                      : null,
                  foregroundPainter: moving && burst > 0
                      ? _Confetti(burst, i, [c.lime, c.gold, c.coral, c.sand])
                      : null,
                  child: Center(
                    child: Opacity(
                      opacity: (pop * 3).clamp(0.0, 1.0),
                      child: Transform.rotate(
                        angle: -.5 * (1 - spring),
                        child: Transform.scale(
                          scale: .3 + .7 * spring,
                          child: _Medal(
                            size,
                            points: 8 + 4 * i,
                            earned: earned,
                            progress: next ? freed / size : 0,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Text(
            name,
            maxLines: 1,
            style: style(14, 650, earned ? c.text : c.muted).tabular,
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              note,
              maxLines: 1,
              style: style(12, 480, earned ? c.leafText : c.muted).tabular,
            ),
          ),
        ],
      ),
    );
  }
}

class _Medal extends StatelessWidget {
  const _Medal(
    this.size, {
    required this.points,
    required this.earned,
    required this.progress,
  });
  final int size, points;
  final bool earned;
  final double progress;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    return CustomPaint(
      painter: _Seal(
        points,
        fill: earned ? c.lime : c.soft,
        edge: earned ? c.contrast.withValues(alpha: .28) : c.track,
        accent: earned ? null : c.lime,
        progress: progress,
      ),
      child: SizedBox.square(
        dimension: 76,
        child: Center(
          child: earned
              ? CustomPaint(
                  size: const Size.square(28),
                  painter: MarkPainter(c.contrast),
                )
              : Icon(LucideIcons.lock, size: 18, color: c.muted),
        ),
      ),
    );
  }
}

// A round seal with a scalloped edge. More scallops for more space.
class _Seal extends CustomPainter {
  const _Seal(
    this.points, {
    required this.fill,
    required this.edge,
    required this.accent,
    required this.progress,
  });
  final int points;
  final Color fill, edge;
  final Color? accent;
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final outer = size.shortestSide / 2;
    final path = Path();
    const steps = 144;
    for (int i = 0; i <= steps; i++) {
      final angle = 2 * math.pi * i / steps - math.pi / 2;
      final radius = outer * (.945 + .055 * math.cos(points * angle));
      final p = middle + Offset.fromDirection(angle, radius);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path..close(), Paint()..color = fill);
    final ring = Rect.fromCircle(center: middle, radius: outer * .76);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2;
    canvas.drawOval(ring, pen..color = edge);
    if (accent != null && progress > 0) {
      canvas.drawArc(
        ring,
        -math.pi / 2,
        2 * math.pi * progress.clamp(0.0, 1.0),
        false,
        pen..color = accent!,
      );
    }
  }

  @override
  bool shouldRepaint(_Seal old) =>
      old.points != points ||
      old.fill != fill ||
      old.edge != edge ||
      old.accent != accent ||
      old.progress != progress;
}

class _Glow extends CustomPainter {
  const _Glow(this.t, this.color);
  final double t;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final light = math.sin(math.pi * t);
    if (light <= 0) return;
    final area = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: 48 + 26 * Curves.easeOutCubic.transform(t),
    );
    canvas.drawOval(
      area,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: .42 * light),
            color.withValues(alpha: 0),
          ],
          stops: const [.35, 1],
        ).createShader(area),
    );
  }

  @override
  bool shouldRepaint(_Glow old) => old.t != t || old.color != color;
}

// Eighteen scraps thrown up from behind the badge, which fall as they fade.
class _Confetti extends CustomPainter {
  const _Confetti(this.t, this.seed, this.colors);
  final double t;
  final int seed;
  final List<Color> colors;
  @override
  void paint(Canvas canvas, Size size) {
    if (t >= 1) return;
    final chance = math.Random(seed + 7);
    final middle = size.center(Offset.zero);
    final out = Curves.easeOutCubic.transform(t);
    final pen = Paint();
    for (int i = 0; i < 18; i++) {
      final angle =
          -math.pi / 2 +
          (i / 17 - .5) * 1.7 * math.pi +
          chance.nextDouble() * .3;
      final reach = 48 + 34 * chance.nextDouble();
      final spin = (chance.nextDouble() - .5) * 9;
      final at =
          middle +
          Offset.fromDirection(angle, 22 + reach * out) +
          Offset(0, 46 * t * t);
      pen.color = colors[i % colors.length].withValues(
        alpha: (3 * (1 - t)).clamp(0.0, 1.0),
      );
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(angle + spin * t);
      if (i % 3 == 0) {
        canvas.drawCircle(Offset.zero, 2.4, pen);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: 7, height: 3.4),
            const Radius.circular(1.2),
          ),
          pen,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Confetti old) => old.t != t;
}
