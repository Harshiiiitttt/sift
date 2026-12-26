import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'badges.dart';
import 'design.dart';
import 'gallery.dart';
import 'media.dart';
import 'review.dart' show CheckPainter;
import 'store.dart';
import 'totals.dart';

// A photo on screen at the moment it was deleted, ready to leave.
class Flight {
  const Flight(this.item, this.from, {this.radius = 14, this.side = 320});
  final Media item;
  final Rect from;
  final double radius;
  // The size of preview it was shown with, which is already decoded.
  final int side;
}

// What a deletion actually removed, shown once the gallery has answered. The
// deleted photos gather into a circle, an iris closes over them, and the check
// is drawn on what it leaves.
class DeletionStatus extends StatefulWidget {
  const DeletionStatus(
    this.items,
    this.confirmed,
    this.delta,
    this.dismiss, {
    super.key,
    this.before = 0,
    this.total = 0,
    this.unlocked = const [],
    this.remaining = false,
    this.haptics = false,
    this.flights = const [],
    this.window = Rect.zero,
    this.behind,
    this.celebrate,
  });
  // Everything that was asked for, and the part of it that was removed.
  final List<Media> items;
  final MediaTotals confirmed;
  // Change in the device's free space, when it could be read.
  final int? delta;
  // Gallery size before this deletion, and everything deleted so far with it.
  final int before, total;
  // Achievements it earned, by size.
  final List<int> unlocked;
  // Whether anything is still waiting in the queue.
  final bool remaining, haptics;
  final List<Flight> flights;
  // The part of the screen the photos were showing through.
  final Rect window;
  // The page they were on. It fades as they leave.
  final Widget? behind;
  // Called once, when the check and the figures have come to rest.
  final VoidCallback? celebrate;
  final VoidCallback dismiss;
  @override
  State<DeletionStatus> createState() => _DeletionStatusState();
}

class _DeletionStatusState extends State<DeletionStatus>
    with SingleTickerProviderStateMixin {
  // One timeline, in milliseconds. From the photo to a settled check takes 78%
  // of the reference.
  static const _length = 2100;
  late final story = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _length),
  );
  late final chrome = _part(20, 175, Curves.easeOut);
  late final words = _part(1370, 1630);
  late final count = _part(1370, 2080, Curves.easeOutQuart);
  late final button = _part(1830, _length);
  final pictures = <Flight, ImageInfo>{};
  final streams = <(ImageStream, ImageStreamListener)>[];
  bool struck = false, done = false;

  Animation<double> _part(
    int from,
    int to, [
    Curve curve = Curves.easeOutCubic,
  ]) => story.drive(
    CurveTween(curve: Interval(from / _length, to / _length, curve: curve)),
  );

  @override
  void initState() {
    super.initState();
    story
      ..addListener(strike)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) rest();
      });
  }

  // A light tap as the check is finished.
  void strike() {
    if (struck || story.value * _length < 1040) return;
    struck = true;
    if (widget.haptics) HapticFeedback.lightImpact();
  }

  void rest() {
    if (done) return;
    done = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.celebrate?.call();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.still) {
      story.value = 1;
      rest();
    } else if (story.isDismissed) {
      _resolve();
      story.forward();
    }
  }

  // The previews are still in memory, so these answer at once.
  void _resolve() {
    for (final flight in widget.flights) {
      final stream = Thumbnail(
        flight.item,
        flight.side,
      ).resolve(createLocalImageConfiguration(context));
      final listener = ImageStreamListener((image, _) {
        pictures.remove(flight)?.dispose();
        pictures[flight] = image;
      }, onError: (_, _) {});
      stream.addListener(listener);
      streams.add((stream, listener));
    }
  }

  @override
  void dispose() {
    for (final (stream, listener) in streams) {
      stream.removeListener(listener);
    }
    for (final image in pictures.values) {
      image.dispose();
    }
    story.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    // Not a second Scaffold. The page behind has one, and a message would be
    // shown by both.
    color: context.ink.bg,
    child: LayoutBuilder(
      builder: (context, box) {
        final inset = MediaQuery.paddingOf(context).top;
        final area = box.biggest;
        // Below the status bar, and higher on a short screen.
        final top = math.max(20.0, area.height * .235 - inset - _Iris.radius);
        final seat = Offset(area.width / 2, inset + top + _Iris.radius);
        return Stack(
          children: [
            if (widget.behind case final behind?)
              AnimatedBuilder(
                animation: chrome,
                child: behind,
                builder: (_, child) => Offstage(
                  offstage: chrome.value == 1,
                  child: TickerMode(
                    enabled: chrome.value < 1,
                    child: IgnorePointer(
                      child: ExcludeSemantics(
                        child: Opacity(opacity: 1 - chrome.value, child: child),
                      ),
                    ),
                  ),
                ),
              ),
            AnimatedBuilder(
              animation: words,
              builder: (_, child) =>
                  IgnorePointer(ignoring: words.value == 0, child: child),
              child: SafeArea(child: _content(context, top)),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _Iris(
                      story,
                      _length,
                      widget.flights,
                      pictures,
                      widget.window,
                      seat,
                      context.ink,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _content(BuildContext context, double top) {
    final c = context.ink;
    final result = widget.confirmed;
    final missing = widget.items.length - result.count;
    final after = math.max(0, widget.before - result.size);
    final delta = widget.delta;
    // One decimal, or two when a small saving would otherwise not show.
    final digits = bytes(widget.before) == bytes(after) ? 2 : 1;
    final body = style(14.5, 460, c.muted).copyWith(height: 1.4).tabular;
    final figure = style(
      56,
      700,
      c.leafText,
    ).copyWith(letterSpacing: -.045 * 56, height: 1.1).tabular;
    final next = milestones.where((m) => m > widget.total).firstOrNull;
    final rows = [
      if (missing > 0)
        ('Items deleted', '${result.count} / ${widget.items.length}', null),
      if (widget.before > 0 && result.size > 0)
        (
          'Gallery size',
          '${bytes(widget.before, digits)} → ${bytes(after, digits)}',
          null,
        ),
      if (delta != null && delta > 0)
        ('Free space change', '+${bytes(delta)}', null),
      if (widget.unlocked.isNotEmpty)
        (
          widget.unlocked.length == 1 ? 'Achievement' : 'Achievements',
          widget.unlocked.map((m) => achievement(m).name).join(', '),
          null,
        ),
      if (widget.total > 0)
        (
          'Total deleted',
          bytes(widget.total),
          next == null
              ? null
              : 'Next: ${achievement(next).name} at ${milestoneLabel(next)}',
        ),
    ];
    final content = Column(
      children: [
        SizedBox(height: top),
        // Takes the check over once it rests, so it scrolls with the page.
        AnimatedBuilder(
          animation: story,
          builder: (_, _) => CustomPaint(
            size: const Size.square(_Iris.radius * 2),
            painter: story.isCompleted ? _Seal(c) : null,
          ),
        ),
        const SizedBox(height: 34),
        _Arriving(
          words,
          child: Column(
            children: [
              Semantics(
                header: true,
                liveRegion: true,
                child: Text(
                  '${result.types} deleted',
                  textAlign: TextAlign.center,
                  style: style(23, 680, c.text).tabular,
                ),
              ),
              const SizedBox(height: 20),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: result.size == 0
                    ? Text(result.weight, style: figure)
                    : AnimatedBuilder(
                        animation: count,
                        builder: (_, _) => Text(
                          '${bytes((result.size * count.value).round())}${result.unknown > 0 ? "+" : ""}',
                          semanticsLabel: result.weight,
                          style: figure,
                        ),
                      ),
              ),
              const SizedBox(height: 6),
              Text(
                'Size of deleted files',
                textAlign: TextAlign.center,
                style: style(15.5, 470, c.muted),
              ),
              const SizedBox(height: 28),
              if (missing > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '${tally(missing, 'item')} ${missing == 1 ? "was" : "were"} not deleted and ${missing == 1 ? "stays" : "stay"} in your queue.',
                    textAlign: TextAlign.center,
                    style: body,
                  ),
                ),
              if (delta == null || delta < result.size)
                Text(
                  'Your device may free up space later',
                  textAlign: TextAlign.center,
                  style: body,
                ),
              const SizedBox(height: 20),
            ],
          ),
        ),
        for (final (i, (name, value, note)) in rows.indexed)
          _Arriving(
            _part(1480 + 50 * i, 1740 + 50 * i),
            child: MergeSemantics(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: c.line)),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 46),
                  child: Row(
                    children: [
                      Text(name, style: style(14.5, 480, c.muted)),
                      space,
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                value,
                                textAlign: TextAlign.end,
                                style: style(14.5, 560, c.text).tabular,
                              ),
                              if (note != null)
                                Text(
                                  note,
                                  textAlign: TextAlign.end,
                                  style: style(12, 450, c.muted).tabular,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 20),
        const Spacer(),
        AnimatedBuilder(
          animation: button,
          builder: (_, child) =>
              IgnorePointer(ignoring: button.value == 0, child: child),
          child: _Arriving(
            button,
            child: MainButton(
              widget.remaining ? 'Back to queue' : 'Done',
              widget.dismiss,
              height: 56,
            ),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
    // Fills the screen, and scrolls only when large text needs more room.
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: gutter,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: IntrinsicHeight(child: content),
        ),
      ),
    );
  }
}

// Fades in from a little below.
class _Arriving extends StatelessWidget {
  const _Arriving(this.animation, {required this.child});
  final Animation<double> animation;
  final Widget child;
  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: animation,
    child: AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (_, child) => Transform.translate(
        offset: Offset(0, 10 * (1 - animation.value)),
        child: child,
      ),
    ),
  );
}

class _Seal extends CustomPainter {
  const _Seal(this.ink);
  final InkSet ink;
  @override
  void paint(Canvas canvas, Size size) =>
      _Iris.seal(canvas, size.center(Offset.zero), _Iris.radius, 1, ink);
  @override
  bool shouldRepaint(_Seal old) => old.ink != ink;
}

// Everything from the photos to the check, on one canvas.
class _Iris extends CustomPainter {
  _Iris(
    this.story,
    this.length,
    this.flights,
    this.pictures,
    this.window,
    this.seat,
    this.ink,
  ) : super(repaint: story);
  static const radius = 44.0, _blades = 8;
  final Animation<double> story;
  final int length;
  final List<Flight> flights;
  final Map<Flight, ImageInfo> pictures;
  final Rect window;
  // Where the check comes to rest.
  final Offset seat;
  final InkSet ink;

  static void seal(
    Canvas canvas,
    Offset at,
    double radius,
    double drawn,
    InkSet ink,
  ) {
    canvas.drawCircle(at, radius, Paint()..color = ink.lime);
    canvas
      ..save()
      ..translate(at.dx, at.dy);
    CheckPainter.check(canvas, radius, drawn, ink.contrast, .125);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (story.isCompleted) return;
    final ms = story.value * length;
    double part(double from, double to, [Curve curve = Curves.easeOutCubic]) =>
        curve.transform(((ms - from) / (to - from)).clamp(0.0, 1.0));

    final gather = Offset(size.width / 2, size.height * .42);
    final middle = Offset.lerp(
      gather,
      seat,
      part(1185, 1575, Curves.easeInOutCubic),
    )!;
    final closed = part(470, 800, Curves.easeInOutSine);
    double r = radius;
    if (closed < 1) {
      r = flights.isEmpty
          ? radius * part(330, 700, Curves.easeOutBack)
          : _photos(canvas, size, gather, ms, part);
    }
    if (flights.isEmpty) {
      if (r > 0 && ms < 820) {
        canvas.drawCircle(gather, r, Paint()..color = ink.lime);
      }
    } else if (closed > 0 && ms < 920) {
      _shut(canvas, gather, r, closed, part(800, 910));
    }
    if (ms < 820) return;
    // A single soft swell as the check lands.
    final swell = part(850, 1175, Curves.linear);
    seal(
      canvas,
      middle,
      radius * (1 + .1 * math.sin(math.pi * swell) * (1 - .35 * swell)),
      part(850, 1045, Curves.easeInOutCubic),
      ink,
    );
    if (ms < 920 && flights.isNotEmpty) {
      _seams(canvas, gather, radius, 0, 1, 1 - part(800, 910));
    }
  }

  // Draws every photo on its way, and returns how large the circle is that
  // they are turning into.
  double _photos(
    Canvas canvas,
    Size size,
    Offset gather,
    double ms,
    double Function(double, double, [Curve]) part,
  ) {
    final alone = flights.length == 1;
    final goal = alone
        ? radius * 2
        : 2 * radius * (1 + .72 * (1 - part(430, 810, Curves.easeInOutCubic)));
    double circle = radius;
    final open = part(0, 200, Curves.easeOut);
    canvas.save();
    // Photos cut off by the edge of the list come out from behind it.
    if (open < 1 && !window.isEmpty) {
      canvas.clipRect(Rect.lerp(window, Offset.zero & size, open)!);
    }
    for (final (i, flight) in flights.indexed) {
      final wait = alone ? 0.0 : 12.0 * i;
      final e = part(110 + wait, alone ? 800 : 480, Curves.easeInOutCubic);
      final from = flight.from;
      final wide = from.width + (goal - from.width) * e;
      // Square, and then round, well before it arrives.
      final square = Curves.easeOut.transform((e / .55).clamp(0.0, 1.0));
      final tall = wide * (1 + (from.height / from.width - 1) * (1 - square));
      final way = gather - from.center;
      final side = from.center.dx <= gather.dx ? 1.0 : -1.0;
      // A shallow arc, wider for those that come further.
      final bend = Offset(-way.dy, way.dx) * (alone ? 0 : .2 * side);
      final at =
          from.center + way * e + bend * (math.sin(math.pi * e) * (1 - .3 * e));
      final turn = alone
          ? 0.0
          : side * (.1 + .035 * (i % 3)) * math.sin(math.pi * e);
      final box = Rect.fromCenter(
        center: Offset.zero,
        width: wide,
        height: tall,
      );
      final corner = flight.radius + (wide / 2 - flight.radius) * square;
      circle = math.max(tall, wide) / 2;
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(turn)
        ..clipRRect(RRect.fromRectAndRadius(box, Radius.circular(corner)));
      final picture = pictures[flight]?.image;
      if (picture == null) {
        canvas.drawRect(box, Paint()..color = ink.line);
      } else {
        final whole = Size(picture.width.toDouble(), picture.height.toDouble());
        final fit = applyBoxFit(BoxFit.cover, whole, box.size);
        canvas.drawImageRect(
          picture,
          Alignment.center.inscribe(fit.source, Offset.zero & whole),
          box,
          Paint()..filterQuality = FilterQuality.medium,
        );
      }
      canvas.restore();
      final mark = 1 - part(20, 130);
      if (mark > 0) {
        final dot = at + Offset(wide / 2 - 18, -tall / 2 + 18);
        canvas.drawCircle(
          dot,
          12 * mark,
          Paint()..color = ink.onMedia.coral.withValues(alpha: mark),
        );
      }
    }
    canvas.restore();
    // The rim of the iris is there before its blades are.
    final rim = part(480, 560);
    if (rim > 0 && !alone) {
      canvas.drawCircle(
        gather,
        circle,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = ink.lime.withValues(alpha: rim * .8),
      );
    }
    return circle;
  }

  static List<Offset> _opening(double r, double closed) => [
    for (int i = 0; i < _blades; i++)
      Offset.fromDirection(
        2 * math.pi * i / _blades + 1.25 * closed,
        r * 1.1 * (1 - closed),
      ),
  ];

  void _shut(Canvas canvas, Offset at, double r, double closed, double fade) {
    final shape = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: at, radius: r));
    if (closed < 1) {
      shape.addPolygon([for (final p in _opening(r, closed)) p + at], true);
    }
    canvas
      ..save()
      ..clipPath(Path()..addOval(Rect.fromCircle(center: at, radius: r + .5)))
      ..drawPath(
        shape,
        Paint()
          ..color = Color.lerp(
            Color.lerp(ink.lime, ink.onPick, .42),
            ink.lime,
            Curves.easeIn.transform(closed),
          )!,
      )
      ..restore();
    _seams(canvas, at, r, 1 - closed, closed, 1 - fade);
  }

  // Each blade's edge, carried on from the opening out to the rim.
  void _seams(
    Canvas canvas,
    Offset at,
    double r,
    double left,
    double closed,
    double alpha,
  ) {
    if (alpha <= 0) return;
    final pen = Paint()
      ..color = ink.onPick.withValues(alpha: .45 * alpha)
      ..strokeWidth = 1;
    canvas
      ..save()
      ..clipPath(Path()..addOval(Rect.fromCircle(center: at, radius: r)));
    // Slightly open, so that the edges keep a direction to follow.
    final points = _opening(r, math.min(closed, .985));
    for (int i = 0; i < _blades; i++) {
      final a = points[i], b = points[(i + 1) % _blades];
      final way = (b - a) / (b - a).distance;
      canvas.drawLine(at + a, at + b + way * r * 1.2, pen);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Iris old) =>
      old.ink != ink || old.seat != seat || old.flights != flights;
}
