import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'achievements.dart';
import 'design.dart';
import 'gallery.dart';
import 'history.dart';
import 'icons.dart';
import 'media.dart';
import 'store.dart';

String _size(int size) => bytes(size, size < 1000000000 ? 1 : 2);
String _count(int n) => NumberFormat.decimalPattern().format(n);

// How long a session took, in words short enough for a row.
String spell(int seconds) => seconds < 60
    ? '${seconds}s'
    : seconds < 3600
    ? '${seconds ~/ 60}m ${seconds % 60}s'
    : '${seconds ~/ 3600}h ${seconds % 3600 ~/ 60}m';

String _day(DateTime date) {
  final now = DateTime.now();
  final days = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(date.year, date.month, date.day)).inHours;
  return days < 12
      ? 'Today'
      : days < 36
      ? 'Yesterday'
      : date.year == now.year
      ? DateFormat.MMMd().format(date)
      : DateFormat.yMMMd().format(date);
}

class StatsPage extends ConsumerWidget {
  const StatsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(siftProvider);
    final c = context.ink;
    final now = DateTime.now();
    final monthly = <DateTime, int>{
      for (int i = 5; i >= 0; i--) DateTime(now.year, now.month - i): 0,
    };
    for (final e in s.activity.entries) {
      final day = DateTime.tryParse(e.key);
      if (day == null) continue;
      final month = DateTime(day.year, day.month);
      if (monthly.containsKey(month)) {
        monthly[month] = monthly[month]! + e.value;
      }
    }
    final past = s.rounds.where((r) => r.count > 0);
    final rule = Divider(color: c.line, indent: 20, endIndent: 20);
    return Scaffold(
      appBar: AppBar(
        leading: backControl(context),
        title: Text('Statistics', style: style(18, 680, c.text)),
        actions: [
          RoundButton(
            quiet: true,
            tooltip: 'Achievements',
            dot: s.newBadges.isNotEmpty,
            onPressed: () => beside<void>(context, const AchievementsPage()),
            icon: SiftIcon(Glyph.medal, color: c.lime, size: 24),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.only(top: 4, bottom: 28),
          children: [
            _Dial(s),
            const SizedBox(height: 14),
            Text(
              s.media.isEmpty
                  ? 'Your gallery is empty'
                  : '${_count(s.reviewed)} of ${_count(s.media.length)} items',
              textAlign: TextAlign.center,
              style: style(15.5, 480, c.muted).tabular,
            ),
            const SizedBox(height: 20),
            rule,
            _Sizes(s),
            rule,
            const SizedBox(height: 16),
            MonthChart(s, monthly),
            const SizedBox(height: 18),
            rule,
            const SizedBox(height: 8),
            SectionHead(
              'Latest session',
              link: s.rounds.isEmpty ? null : 'View all',
              onTap: () => beside<void>(context, const SessionsPage()),
            ),
            if (past.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                child: Text(
                  'Your first session will appear here.',
                  style: style(14.5, 460, c.muted),
                ),
              )
            else
              SessionRow(s, past.first, key: ValueKey(past.first.id)),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'Deleted sizes are those of the original files. System trash or shared copies may delay free space.',
                style: style(12.5, 450, c.muted).copyWith(height: 1.4),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// How much of the gallery has been reviewed, as a hundred ticks round a photo
// from it.
class _Dial extends StatefulWidget {
  const _Dial(this.s);
  final Sift s;
  @override
  State<_Dial> createState() => _DialState();
}

class _DialState extends State<_Dial> with SingleTickerProviderStateMixin {
  late final sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  bool first = true;
  late double from = 0, to = share;
  double get share =>
      widget.s.media.isEmpty ? 0 : widget.s.reviewed / widget.s.media.length;
  double get shown =>
      from +
      (to - from) *
          const Interval(
            .06,
            .84,
            curve: Curves.easeInOutCubic,
          ).transform(sweep.value);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.still) {
      sweep.value = 1;
    } else if (sweep.isDismissed) {
      sweep.forward();
    }
  }

  @override
  void didUpdateWidget(_Dial old) {
    super.didUpdateWidget(old);
    if (share == to) return;
    from = shown;
    to = share;
    first = false;
    context.still ? sweep.value = 1 : sweep.forward(from: 0);
  }

  @override
  void dispose() {
    sweep.dispose();
    super.dispose();
  }

  // A photo that is not on its way out, and may be shown.
  Media? get cover => widget.s.images
      .where((m) => widget.s.states[m.key] != Decision.trash)
      .firstOrNull;

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final photo = cover;
    // Whole only when everything has been reviewed.
    int percent(double v) => (v * 100 + 1e-6).floor();
    return LayoutBuilder(
      builder: (context, box) {
        final size = math.min(252.0, box.maxWidth * .66);
        final ink = photo == null ? c.text : c.onMedia.text;
        final inner = size * _DialPainter.photo;
        return Center(
          child: Semantics(
            label: '${percent(share)} percent of your gallery reviewed',
            excludeSemantics: true,
            child: RepaintBoundary(
              child: SizedBox.square(
                dimension: size,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _DialPainter(
                          sweep,
                          () => shown,
                          c.lime,
                          Color.lerp(
                            c.bg,
                            c.text,
                            c == InkSet.dark ? .16 : .17,
                          )!,
                        ),
                      ),
                    ),
                    SizedBox.square(
                      dimension: inner,
                      child: ClipOval(
                        child: photo == null
                            ? ColoredBox(color: c.well)
                            : Stack(
                                fit: StackFit.expand,
                                children: [
                                  AnimatedBuilder(
                                    animation: sweep,
                                    child: MediaTile(
                                      photo,
                                      size: 512,
                                      soft: true,
                                      duration: false,
                                    ),
                                    builder: (_, child) => Transform.scale(
                                      scale: first
                                          ? 1.04 -
                                                .04 *
                                                    Curves.easeOutCubic
                                                        .transform(sweep.value)
                                          : 1,
                                      child: child,
                                    ),
                                  ),
                                  ColoredBox(
                                    color: Colors.black.withValues(alpha: .42),
                                  ),
                                ],
                              ),
                      ),
                    ),
                    SizedBox(
                      width: inner * .86,
                      height: inner * .7,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: MediaQuery.withNoTextScaling(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedBuilder(
                                animation: sweep,
                                builder: (_, _) => Text(
                                  '${percent(shown)}%',
                                  style: style(size * .228, 710, ink)
                                      .copyWith(
                                        height: 1.1,
                                        letterSpacing: -size * .0096,
                                      )
                                      .tabular,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Gallery reviewed',
                                style: style(size * .056, 620, ink),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter(this.sweep, this.shown, this.on, this.off)
    : super(repaint: sweep);
  // Shares of the whole width, measured from the design.
  static const photo = .782;
  static const _inner = .421, _short = .465, _long = .5;
  final Animation<double> sweep;
  final double Function() shown;
  final Color on, off;
  @override
  void paint(Canvas canvas, Size size) {
    final wide = size.shortestSide;
    canvas.translate(size.width / 2, size.height / 2);
    final value = shown() * 100;
    // The furthest tick reaches out a little and draws back as it stops.
    final reach =
        1 -
        const Interval(
          .78,
          1,
          curve: Curves.easeOutBack,
        ).transform(sweep.value);
    final pen = Paint()..strokeCap = StrokeCap.round;
    for (int i = 0; i < 100; i++) {
      final major = i % 5 == 0;
      // Anything reviewed at all lights the first.
      final lit = i == 0 && value > 0
          ? 1.0
          : (value - i + .001).clamp(0.0, 1.0).floorToDouble();
      final near = value - i;
      final out = near >= 0 && near < 3 ? .022 * (1 - near / 3) * reach : 0.0;
      final way = Offset.fromDirection(2 * math.pi * i / 100 - math.pi / 2);
      pen
        ..color = lit == 1 ? on : off
        ..strokeWidth = wide * (major ? .0125 : .0085);
      canvas.drawLine(
        way * wide * _inner,
        way * wide * ((major ? _long : _short) - .006 + out),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_DialPainter old) => old.on != on || old.off != off;
}

class _Sizes extends StatelessWidget {
  const _Sizes(this.s);
  final Sift s;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    Widget side(Widget figure, String note, {VoidCallback? onTap}) => Expanded(
      child: MergeSemantics(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(fit: BoxFit.scaleDown, child: figure),
                const SizedBox(height: 4),
                Text(note, style: style(14, 470, c.muted).tabular),
              ],
            ),
          ),
        ),
      ),
    );
    TextStyle big(Color color) => style(31, 690, color).copyWith(height: 1.15);
    final marked = s.marked;
    return IntrinsicHeight(
      child: Row(
        children: [
          side(
            Roll(s.recovered, _size, maxLines: 1, style: big(c.text)),
            '${_count(s.deleted)} deleted file${s.deleted == 1 ? "" : "s"}',
          ),
          VerticalDivider(
            width: 1,
            thickness: 1,
            indent: 20,
            endIndent: 20,
            color: c.line,
          ),
          side(
            Roll(
              marked.size,
              (n) => '${_size(n)}${marked.unknown > 0 ? "+" : ""}',
              maxLines: 1,
              style: big(c.dangerText),
            ),
            'Pending review',
            onTap: marked.count == 0 ? null : () => context.push('/pending'),
          ),
        ],
      ),
    );
  }
}

// Items reviewed in each of the last months. Tapping or dragging along the line
// looks at one month.
class MonthChart extends StatefulWidget {
  const MonthChart(this.s, this.months, {super.key});
  final Sift s;
  final Map<DateTime, int> months;
  @override
  State<MonthChart> createState() => _MonthChartState();
}

class _MonthChartState extends State<MonthChart> with TickerProviderStateMixin {
  static const _tall = 74.0, _edge = 13.0;
  // The line, its points, and one pulse from the last of them.
  late final draw = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  );
  late final change = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 1,
  );
  late final focus = AnimationController.unbounded(
    vsync: this,
    value: widget.months.length - 1.0,
  );
  late List<double> from = _levels, to = _levels;
  late int at = widget.months.length - 1;
  // A month has been chosen, so its details are shown.
  bool chosen = false;
  late Future<Map<String, ({int count, int size})>> removed = widget.s
      .removedByMonth();
  late int deleted = widget.s.deleted;

  List<double> get _levels {
    final peak = widget.months.values.fold(1, math.max);
    return [for (final n in widget.months.values) n / peak];
  }

  List<double> get _now {
    final t = Curves.easeInOutCubic.transform(change.value);
    return [
      for (int i = 0; i < to.length; i++) from[i] + (to[i] - from[i]) * t,
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.still) {
      draw.value = 1;
    } else if (draw.isDismissed) {
      draw.forward();
    }
  }

  @override
  void didUpdateWidget(MonthChart old) {
    super.didUpdateWidget(old);
    if (deleted != widget.s.deleted) {
      deleted = widget.s.deleted;
      removed = widget.s.removedByMonth();
    }
    final next = _levels;
    if (Iterable.generate(6).every((i) => next[i] == to[i])) return;
    from = _now;
    to = next;
    context.still ? change.value = 1 : change.forward(from: 0);
  }

  @override
  void dispose() {
    draw.dispose();
    change.dispose();
    focus.dispose();
    super.dispose();
  }

  void select(int i, {bool tap = false}) {
    i = i.clamp(0, widget.months.length - 1);
    if (i == at) {
      if (tap || !chosen) setState(() => chosen = !chosen);
      return;
    }
    if (widget.s.flag('haptic', true)) HapticFeedback.selectionClick();
    setState(() {
      at = i;
      chosen = true;
    });
    context.still
        ? focus.value = i.toDouble()
        : focus.animateTo(
            i.toDouble(),
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final months = widget.months.keys.toList();
    final last = at == months.length - 1;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Semantics(
                header: true,
                child: Text('Monthly activity', style: style(17, 660, c.text)),
              ),
              space,
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Roll(
                    widget.months[months[at]]!,
                    (n) =>
                        '${last ? "" : "${DateFormat.MMM().format(months[at])}: "}${_count(n)} reviewed',
                    maxLines: 1,
                    style: style(14, 600, c.leafText),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, box) {
              final step = (box.maxWidth - 2 * _edge) / (months.length - 1);
              int near(double x) => ((x - _edge) / step).round();
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTapUp: (d) => select(near(d.localPosition.dx), tap: true),
                onHorizontalDragUpdate: (d) {
                  final i = near(d.localPosition.dx);
                  if (i != at) select(i);
                },
                child: SizedBox(
                  height: _tall + 42,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: _tall,
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: _LinePainter(
                              draw,
                              change,
                              focus,
                              () => _now,
                              c,
                              _edge,
                            ),
                          ),
                        ),
                      ),
                      for (final (i, month) in months.indexed)
                        Positioned(
                          left: _edge + step * i - 30,
                          width: 60,
                          top: 0,
                          bottom: 0,
                          child: Semantics(
                            button: true,
                            selected: chosen && i == at,
                            label:
                                '${DateFormat.yMMMM().format(month)}, ${tally(widget.months[month]!, 'item')} reviewed',
                            onTap: () => select(i, tap: true),
                            excludeSemantics: true,
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: AnimatedDefaultTextStyle(
                                duration: context.time(Motion.filter),
                                style: style(
                                  13.5,
                                  i == at ? 640 : 480,
                                  i == at ? c.leafText : c.muted,
                                ),
                                child: Text(
                                  DateFormat.MMM().format(month),
                                  maxLines: 1,
                                  textScaler: MediaQuery.textScalerOf(
                                    context,
                                  ).clamp(maxScaleFactor: 1.3),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
          AnimatedSize(
            duration: context.time(Motion.sheet),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: !chosen
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: FutureBuilder(
                      future: removed,
                      builder: (context, snap) =>
                          _details(c, months[at], snap.data ?? const {}),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _details(
    InkSet c,
    DateTime month,
    Map<String, ({int count, int size})> removed,
  ) {
    final key = DateFormat('yyyy-MM').format(month);
    final days = [
      for (final e in widget.s.activity.entries)
        if (e.key.startsWith(key) && e.value > 0) e,
    ];
    final best = days.isEmpty
        ? null
        : days.reduce((a, b) => b.value > a.value ? b : a);
    final gone = removed[key];
    return Semantics(
      liveRegion: true,
      child: Text(
        [
          best == null
              ? 'No activity in ${DateFormat.MMMM().format(month)}.'
              : 'Active on ${tally(days.length, 'day')}, most on ${DateFormat.MMMd().format(DateTime.parse(best.key))} (${best.value}).',
          gone == null
              ? 'Nothing deleted.'
              : '${tally(gone.count, 'file')} deleted, ${bytes(gone.size)}.',
        ].join('\n'),
        style: style(13.5, 470, c.muted).copyWith(height: 1.45).tabular,
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(
    this.draw,
    Animation<double> change,
    this.focus,
    this.levels,
    this.ink,
    this.edge,
  ) : super(repaint: Listenable.merge([draw, change, focus]));
  final Animation<double> draw, focus;
  final List<double> Function() levels;
  final InkSet ink;
  final double edge;

  // Slopes that never carry the curve past the points it joins.
  static List<double> _slopes(List<double> y) {
    final n = y.length;
    final d = [for (int i = 0; i < n - 1; i++) y[i + 1] - y[i]];
    return [
      for (int i = 0; i < n; i++)
        if (i == 0)
          d.first
        else if (i == n - 1)
          d.last
        else if (d[i - 1] * d[i] <= 0)
          0
        else
          2 * d[i - 1] * d[i] / (d[i - 1] + d[i]),
    ];
  }

  static double _along(List<double> y, List<double> m, double x) {
    final i = x.floor().clamp(0, y.length - 2);
    final t = (x - i).clamp(0.0, 1.0);
    final t2 = t * t, t3 = t2 * t;
    return (2 * t3 - 3 * t2 + 1) * y[i] +
        (t3 - 2 * t2 + t) * m[i] +
        (3 * t2 - 2 * t3) * y[i + 1] +
        (t3 - t2) * m[i + 1];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rule = Paint()
      ..color = ink.line
      ..strokeWidth = 1;
    for (final y in [.5, size.height / 2, size.height - .5]) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), rule);
    }
    // Room at the top for the pointer's halo, and at the foot for a zero.
    final values = [
      for (final v in levels()) size.height - 5 - v * (size.height - 13),
    ];
    final slopes = _slopes(values);
    final step = (size.width - 2 * edge) / (values.length - 1);
    Offset point(double x) =>
        Offset(edge + step * x, _along(values, slopes, x));
    final line = Path()..moveTo(edge, values.first);
    for (int i = 0; i < values.length - 1; i++) {
      line.cubicTo(
        edge + step * (i + 1 / 3),
        values[i] + slopes[i] / 3,
        edge + step * (i + 2 / 3),
        values[i + 1] - slopes[i + 1] / 3,
        edge + step * (i + 1),
        values[i + 1],
      );
    }
    final t = const Interval(
      .1,
      .7,
      curve: Curves.easeInOutCubic,
    ).transform(draw.value);
    final front = t * (values.length - 1);
    if (t > 0) {
      canvas
        ..save()
        ..clipRect(
          Rect.fromLTRB(0, -12, edge + step * front + .5, size.height + 12),
        )
        ..drawPath(
          line,
          Paint()
            ..color = ink.lime
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8
            ..strokeCap = StrokeCap.round,
        )
        ..restore();
    }
    for (int i = 0; i < values.length; i++) {
      final seen = Curves.easeOutBack.transform(
        ((front - i + .08) / .45).clamp(0.0, 1.0),
      );
      if (seen <= 0) continue;
      final at = point(i.toDouble());
      canvas
        ..drawCircle(at, 3.6 * seen, Paint()..color = ink.bg)
        ..drawCircle(
          at,
          3 * seen,
          Paint()
            ..color = ink.lime
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.7,
        );
    }
    final shown = const Interval(
      .66,
      .8,
      curve: Curves.easeOutBack,
    ).transform(draw.value);
    if (shown <= 0) return;
    final at = point(focus.value.clamp(0, values.length - 1));
    final pulse = const Interval(.74, 1).transform(draw.value);
    if (pulse > 0 && pulse < 1) {
      canvas.drawCircle(
        at,
        9 + 11 * Curves.easeOutCubic.transform(pulse),
        Paint()..color = ink.lime.withValues(alpha: .26 * (1 - pulse)),
      );
    }
    canvas
      ..drawCircle(
        at,
        10 * shown,
        Paint()..color = ink.lime.withValues(alpha: .24),
      )
      ..drawCircle(at, 4.6 * shown, Paint()..color = ink.lime);
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.ink != ink || old.edge != edge;
}

// One past session, with a photo from it.
class SessionRow extends StatefulWidget {
  const SessionRow(this.s, this.round, {super.key});
  final Sift s;
  final Round round;
  @override
  State<SessionRow> createState() => _SessionRowState();
}

class _SessionRowState extends State<SessionRow> {
  late final face = widget.s.face(widget.round);
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final r = widget.round;
    return InkWell(
      onTap: r.count == 0 ? null : () => showSession(context, r),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 48,
              child: FutureBuilder(
                future: face,
                builder: (_, snap) => snap.data == null
                    ? DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.well,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Icon(
                          LucideIcons.image,
                          size: 20,
                          color: c.muted,
                        ),
                      )
                    : MediaTile(snap.data!, radius: 13, duration: false),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style(15.5, 630, c.text),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_day(DateTime.fromMillisecondsSinceEpoch(r.started))}  ·  ${_count(r.count)} reviewed',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style(13.5, 460, c.muted).tabular,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(spell(r.elapsed), style: style(14, 470, c.muted).tabular),
            const SizedBox(width: 6),
            Icon(LucideIcons.chevronRight, size: 18, color: c.muted),
          ],
        ),
      ),
    );
  }
}

class SessionsPage extends ConsumerWidget {
  const SessionsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(siftProvider);
    return Scaffold(
      appBar: AppBar(
        leading: backControl(context),
        title: Text(
          'Previous sessions',
          style: style(18, 680, context.ink.text),
        ),
      ),
      body: s.rounds.isEmpty
          ? const Message(
              'No sessions yet',
              'Your first session will appear here.',
            )
          : ListView.builder(
              padding: EdgeInsets.only(
                top: 4,
                bottom: 20 + MediaQuery.paddingOf(context).bottom,
              ),
              itemCount: s.rounds.length,
              itemBuilder: (_, i) =>
                  SessionRow(s, s.rounds[i], key: ValueKey(s.rounds[i].id)),
            ),
    );
  }
}
