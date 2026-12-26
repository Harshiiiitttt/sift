import 'dart:math' as math;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'badges.dart';
import 'design.dart';
import 'gallery.dart';
import 'store.dart';

String _left(Sift s, Achievement a) =>
    '${bytes(math.max(1, a.size - s.recovered), a.size - s.recovered < 1000000000 ? 1 : 2)} to go';

// Runs [then] when the page holding [state] has finished coming in. A route
// says that it has while its first frame is laid out unseen, so it is asked
// only after that.
void whenArrived(State state, VoidCallback then) =>
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!state.mounted) return;
      final arrival = ModalRoute.of(state.context)?.animation;
      if (arrival == null || arrival.isCompleted) return then();
      void ready(AnimationStatus status) {
        if (status == AnimationStatus.forward) return;
        arrival.removeStatusListener(ready);
        if (state.mounted && status == AnimationStatus.completed) then();
      }

      arrival.addStatusListener(ready);
    });

class AchievementsPage extends ConsumerStatefulWidget {
  const AchievementsPage({super.key});
  @override
  ConsumerState<AchievementsPage> createState() => _AchievementsPageState();
}

class _AchievementsPageState extends ConsumerState<AchievementsPage> {
  // Any earned while there was no chance to show them, once the page is in.
  @override
  void initState() {
    super.initState();
    whenArrived(this, () {
      final s = ref.read(siftProvider);
      if (s.newBadges.isNotEmpty) showUnlocks(context, s, s.newBadges);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(siftProvider);
    final c = context.ink;
    final next = s.nextMilestone;
    return Scaffold(
      appBar: AppBar(
        leading: backControl(context),
        title: Text('Achievements', style: style(18, 680, c.text)),
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final medal = math.min(124.0, box.maxWidth * .31);
            return ListView(
              padding: const EdgeInsets.fromLTRB(22, 4, 22, 28),
              children: [
                Semantics(
                  label: '${s.earnedCount} of ${achievements.length} earned',
                  excludeSemantics: true,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '${s.earnedCount} / ${achievements.length}',
                        style: style(34, 690, c.text).tabular,
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text('earned', style: style(15, 480, c.muted)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                next == null
                    ? Text(
                        'You have earned every achievement.',
                        style: style(15, 480, c.muted),
                      )
                    : _Next(s, achievement(next)),
                const SizedBox(height: 26),
                for (int row = 0; row < 3; row++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 28),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final a in achievements.skip(row * 2).take(2))
                          Expanded(child: _Cell(s, a, medal, next == a.size)),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// The one being worked towards, inside a ring of how far along it is.
class _Next extends StatelessWidget {
  const _Next(this.s, this.award);
  final Sift s;
  final Achievement award;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final share = (s.recovered / award.size).clamp(0.0, 1.0);
    return Panel(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(14, 14, 18, 14),
      onTap: () => _inspect(context, award, 'next'),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 84,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: share),
              duration: context.time(const Duration(milliseconds: 900)),
              curve: Curves.easeOutCubic,
              builder: (_, v, child) => CustomPaint(
                painter: _RingPainter(v, c.lime, c.track),
                child: child,
              ),
              child: Center(
                child: Hero(
                  tag: 'next-${award.size}',
                  child: Medal(award, earned: false, size: 54),
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Next: ${award.name}', style: style(17, 660, c.text)),
                const SizedBox(height: 3),
                Text(
                  _left(s, award),
                  style: style(15, 600, c.leafText).tabular,
                ),
                const SizedBox(height: 3),
                Text(
                  '${bytes(s.recovered)} of ${milestoneLabel(award.size)} deleted',
                  style: style(13, 460, c.muted).tabular,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.share, this.color, this.track);
  final double share;
  final Color color, track;
  @override
  void paint(Canvas canvas, Size size) {
    final area = (Offset.zero & size).deflate(2.5);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas.drawOval(area, pen..color = track);
    if (share > 0) {
      canvas.drawArc(
        area,
        -math.pi / 2,
        2 * math.pi * share,
        false,
        pen..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.share != share || old.color != color || old.track != track;
}

class _Cell extends StatelessWidget {
  const _Cell(this.s, this.award, this.size, this.next);
  final Sift s;
  final Achievement award;
  final double size;
  final bool next;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final earned = s.earned(award.size);
    final note = earned
        ? 'Earned'
        : next
        ? _left(s, award)
        : 'Locked';
    return Semantics(
      button: true,
      label: '${award.name}, ${milestoneLabel(award.size)}, $note',
      excludeSemantics: true,
      onTap: () => _inspect(context, award, 'award'),
      child: Press(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _inspect(context, award, 'award'),
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Hero(
                    tag: 'award-${award.size}',
                    child: Medal(award, earned: earned, size: size),
                  ),
                  if (!earned)
                    Positioned(
                      right: 2,
                      bottom: 0,
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: c.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: c.line),
                        ),
                        child: Icon(LucideIcons.lock, size: 13, color: c.muted),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                award.name,
                textAlign: TextAlign.center,
                style: style(15.5, 650, earned ? c.text : c.muted),
              ),
              const SizedBox(height: 2),
              Text(
                milestoneLabel(award.size),
                style: style(13.5, 480, c.muted).tabular,
              ),
              const SizedBox(height: 2),
              Text(
                note,
                style: style(
                  13,
                  560,
                  earned || next ? c.leafText : c.muted,
                ).tabular,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void _inspect(BuildContext context, Achievement award, String from) =>
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: context.time(Motion.tab),
        reverseTransitionDuration: context.time(Motion.sheet),
        pageBuilder: (_, _, _) => AwardPage(award, tag: '$from-${award.size}'),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );

// One medal, large enough to turn in the light.
class AwardPage extends ConsumerStatefulWidget {
  const AwardPage(this.award, {super.key, required this.tag});
  final Achievement award;
  final String tag;
  @override
  ConsumerState<AwardPage> createState() => _AwardPageState();
}

class _AwardPageState extends ConsumerState<AwardPage>
    with TickerProviderStateMixin {
  late final play = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.award.play),
    value: 1,
  );
  late final settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  );
  final tilt = ValueNotifier(Offset.zero);
  Offset released = Offset.zero;

  @override
  void initState() {
    super.initState();
    settle.addListener(
      () => tilt.value =
          released * (1 - Curves.easeOutBack.transform(settle.value)),
    );
  }

  @override
  void dispose() {
    play.dispose();
    settle.dispose();
    tilt.dispose();
    super.dispose();
  }

  void drag(DragUpdateDetails d) {
    settle.stop();
    final to = tilt.value + d.delta / 110;
    tilt.value = Offset(to.dx.clamp(-1.0, 1.0), to.dy.clamp(-1.0, 1.0));
  }

  void release() {
    released = tilt.value;
    context.still ? tilt.value = Offset.zero : settle.forward(from: 0);
  }

  void replay() {
    if (ref.read(siftProvider).flag('haptic', true)) {
      HapticFeedback.lightImpact();
    }
    if (!context.still) play.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(siftProvider);
    final c = context.ink;
    final a = widget.award;
    final earned = s.earned(a.size);
    final day = s.earnedOn(a.size);
    return Scaffold(
      appBar: AppBar(leading: backControl(context)),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final size = math.min(
              280.0,
              math.min(box.maxWidth * .72, box.maxHeight * .46),
            );
            return SingleChildScrollView(
              padding: gutter,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: box.maxHeight,
                  minWidth: box.maxWidth - 40,
                ),
                child: IntrinsicHeight(
                  child: Column(
                    children: [
                      const SizedBox(height: 12),
                      const Spacer(),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onPanUpdate: drag,
                        onPanEnd: (_) => release(),
                        onPanCancel: release,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 16,
                          ),
                          child: Semantics(
                            image: true,
                            label: '${a.name} medal',
                            child: Tilted(
                              tilt,
                              child: Hero(
                                tag: widget.tag,
                                child: Medal(
                                  a,
                                  earned: earned,
                                  size: size,
                                  play: play,
                                  tilt: tilt,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),
                      Semantics(
                        header: true,
                        child: Text(
                          a.name,
                          textAlign: TextAlign.center,
                          style: style(28, 700, c.text),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        a.requirement,
                        textAlign: TextAlign.center,
                        style: style(16, 480, c.muted),
                      ),
                      const SizedBox(height: 26),
                      if (earned)
                        Text(
                          day == null
                              ? 'Earned before dates were kept'
                              : 'Earned ${DateFormat.yMMMMd().format(day)}',
                          textAlign: TextAlign.center,
                          style: style(15.5, 600, c.leafText),
                        )
                      else ...[
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 260),
                          child: Meter(
                            (s.recovered / a.size).clamp(0.0, 1.0),
                            thickness: 5,
                            track: c.track,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _left(s, a),
                          style: style(15.5, 600, c.leafText).tabular,
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        '${bytes(s.recovered, s.recovered < 1000000000 ? 1 : 2)} deleted so far',
                        textAlign: TextAlign.center,
                        style: style(14, 460, c.muted).tabular,
                      ),
                      const SizedBox(height: 24),
                      const Spacer(),
                      SizedBox(
                        height: 52,
                        child: earned && !context.still
                            ? TextButton.icon(
                                onPressed: replay,
                                style: TextButton.styleFrom(
                                  foregroundColor: c.text,
                                  backgroundColor: c.well,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 22,
                                  ),
                                  textStyle: style(15, 600),
                                ),
                                icon: const Icon(
                                  LucideIcons.rotateCcw,
                                  size: 17,
                                ),
                                label: const Text('Replay animation'),
                              )
                            : null,
                      ),
                      const SizedBox(height: 28),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class Tilted extends StatelessWidget {
  const Tilted(this.tilt, {super.key, required this.child});
  final ValueListenable<Offset> tilt;
  final Widget child;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: tilt,
    child: child,
    builder: (_, at, child) => Transform(
      alignment: Alignment.center,
      transform: Matrix4.identity()
        ..setEntry(3, 2, .0013)
        ..rotateX(-at.dy * .5)
        ..rotateY(at.dx * .6),
      child: child,
    ),
  );
}

// Introduces what was just earned. Each achievement is shown on its own once,
// and is counted as shown from the moment it begins.
Future<void> showUnlocks(BuildContext context, Sift s, List<int> sizes) {
  final awards = [for (final size in sizes) achievement(size)];
  s.celebrated(sizes).ignore();
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: context.time(const Duration(milliseconds: 260)),
      reverseTransitionDuration: context.time(Motion.sheet),
      pageBuilder: (_, _, _) =>
          UnlockPage(awards, haptics: s.flag('haptic', true)),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(
        opacity: animation.drive(CurveTween(curve: Curves.easeOut)),
        child: child,
      ),
    ),
  );
}

class UnlockPage extends StatefulWidget {
  const UnlockPage(this.awards, {super.key, this.haptics = false});
  final List<Achievement> awards;
  final bool haptics;
  @override
  State<UnlockPage> createState() => _UnlockPageState();
}

class _UnlockPageState extends State<UnlockPage>
    with SingleTickerProviderStateMixin {
  // Between one medal and the next, in milliseconds.
  static const _hold = 320;
  late final play = AnimationController(vsync: this);
  int at = 0;
  bool started = false, struck = false;
  bool get last => at == widget.awards.length - 1;
  bool get over => last && play.isCompleted;
  // Several in a row go by a little faster.
  double get _shown =>
      widget.awards[at].play * (widget.awards.length > 1 ? .85 : 1);

  // The medal's own movement, without the pause after it.
  late final Animation<double> medal = play.drive(
    Animatable.fromCallback(
      (t) => started ? (t * _span / _shown).clamp(0.0, 1.0) : 0,
    ),
  );
  double get _span => _shown + (last ? 0 : _hold);

  @override
  void initState() {
    super.initState();
    play
      ..addListener(() {
        if (struck || medal.value < .55) return;
        struck = true;
        if (widget.haptics) HapticFeedback.mediumImpact();
      })
      ..addStatusListener((status) {
        if (status != AnimationStatus.completed || !mounted) return;
        if (last) {
          setState(() {});
        } else {
          setState(() => at++);
          begin();
        }
      });
  }

  void begin() {
    struck = false;
    play
      ..duration = Duration(milliseconds: _span.round())
      ..forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (started) return;
    started = true;
    if (context.still) return skip();
    // Waits for the page before it to clear, so the two never overlap.
    whenArrived(this, () {
      if (!play.isCompleted) begin();
    });
  }

  // Straight to the end, with everything in its place.
  void skip() {
    at = widget.awards.length - 1;
    struck = true;
    play.value = 1;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    play.dispose();
    super.dispose();
  }

  Animation<double> _part(double from, double to) => medal.drive(
    CurveTween(curve: Interval(from, to, curve: Curves.easeOutCubic)),
  );

  Widget _rise(double from, double to, Widget child) {
    final part = _part(from, to);
    return FadeTransition(
      opacity: part,
      child: AnimatedBuilder(
        animation: part,
        child: child,
        builder: (_, child) => Transform.translate(
          offset: Offset(0, 10 * (1 - part.value)),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final award = widget.awards[at];
    final many = widget.awards.length > 1;
    return Material(
      color: c.bg,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: over ? null : skip,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              padding: gutter,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: box.maxHeight,
                  minWidth: box.maxWidth - 40,
                ),
                child: IntrinsicHeight(
                  child: Column(
                    children: [
                      const SizedBox(height: 24),
                      const Spacer(flex: 4),
                      Medal(
                        award,
                        key: ValueKey(award.place),
                        earned: true,
                        size: math.min(230, box.maxHeight * .36),
                        play: medal,
                      ),
                      const SizedBox(height: 34),
                      _rise(
                        .5,
                        .78,
                        Semantics(
                          header: true,
                          liveRegion: true,
                          child: Text(
                            award.name,
                            textAlign: TextAlign.center,
                            style: style(30, 700, c.text),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _rise(
                        .62,
                        .92,
                        Text(
                          '${milestoneLabel(award.size)} deleted',
                          textAlign: TextAlign.center,
                          style: style(17, 560, c.leafText).tabular,
                        ),
                      ),
                      const SizedBox(height: 30),
                      // Those already shown gather in a row underneath.
                      if (many)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (final (i, a) in widget.awards.indexed)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                ),
                                child: AnimatedScale(
                                  scale: i < at || over ? 1 : .2,
                                  duration: context.time(Motion.tab),
                                  curve: Curves.easeOutBack,
                                  child: AnimatedOpacity(
                                    opacity: i < at || over ? 1 : 0,
                                    duration: context.time(Motion.filter),
                                    child: Medal(a, earned: true, size: 44),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      const Spacer(flex: 5),
                      const SizedBox(height: 16),
                      IgnorePointer(
                        ignoring: !over,
                        child: AnimatedOpacity(
                          opacity: over ? 1 : 0,
                          duration: context.time(Motion.filter),
                          child: MainButton(
                            'Continue',
                            () => Navigator.of(context).pop(),
                            height: 56,
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
