import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'deck.dart';
import 'design.dart';
import 'gallery.dart';
import 'media.dart';
import 'store.dart';
import 'discovery.dart';
import 'totals.dart';
import 'icons.dart';

// Where the latest session was opened from, for its photo to return to.
Origin _origin = Origin.home;

// Pixels the deck decodes a photo at.
int deckSide(BuildContext context) {
  final pixels =
      ((MediaQuery.sizeOf(context).width - 28) *
              MediaQuery.devicePixelRatioOf(context))
          .ceil();
  return pixels <= 640
      ? 640
      : pixels <= 840
      ? 840
      : 1080;
}

// Opens a session. When [from] is the photo it starts with, that photo flies
// from where it is shown to the top of the deck.
void openSession(
  BuildContext context,
  Sift s,
  Round r, {
  Media? from,
  Origin origin = Origin.home,
}) {
  final first = s.opening(r) ? null : s.upcoming(r).firstOrNull;
  // A second quick tap must not open it twice.
  final open = GoRouter.of(context).routerDelegate.currentConfiguration;
  if (open.isNotEmpty && open.last.matchedLocation == '/session') return;
  final flies = !context.still && from != null && from.key == first?.key;
  deal(flies ? from : null, from: origin);
  _origin = origin;
  if (flies) {
    precacheImage(
      Thumbnail(from, deckSide(context)),
      context,
      onError: (_, _) {},
    );
  }
  s.opened(r);
  context.push('/session', extra: r);
}

// The deck rises and settles into place as the page behind it fades. With a
// photo in the air both pages instead fade through the canvas, so that the two
// sets of controls never overlap behind it, and the deck stays still for it to
// land on. That needs only the canvas drawn thinly over one page and then the
// other, and no layer the size of the screen.
Page<void> sessionRoute(BuildContext context, LocalKey key, Round round) {
  return CustomTransitionPage(
    key: key,
    child: SessionPage(round),
    transitionDuration: context.time(Motion.dealOut),
    reverseTransitionDuration: context.time(Motion.dealIn),
    transitionsBuilder: (context, animation, _, child) {
      final t = animation.value;
      final deal = dealing;
      final flying = deal?.flies ?? false;
      final canvas = context.ink.bg;
      double fade(double begin, double end) =>
          Interval(begin, end, curve: Curves.easeOut).transform(t);
      const turn = .42;
      // The cards left behind are gone before the photo returning is small
      // enough to show them.
      final veil = !flying ? 0.0 : 1 - fade(turn, deal!.back ? 1 : .75);
      final rise = flying ? 1.0 : Curves.easeOutCubic.transform(t);
      return Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: canvas.withValues(
              alpha: flying ? fade(0, turn) : fade(0, .55),
            ),
          ),
          Opacity(
            opacity: !flying
                ? fade(0, .55)
                : t > turn
                ? 1
                : 0,
            child: Transform.translate(
              offset: Offset(0, 56 * (1 - rise)),
              child: Transform.scale(scale: .92 + .08 * rise, child: child),
            ),
          ),
          if (veil > 0 && t > turn)
            IgnorePointer(
              child: ColoredBox(color: canvas.withValues(alpha: veil)),
            ),
        ],
      );
    },
  );
}

// Sessions being put together, which takes a moment for thousands of photos.
final _beginning = Expando<bool>();

Future<void> begin(
  BuildContext context,
  Sift s,
  String label,
  Iterable<Media> items, {
  int? limit,
  String? feed,
  Media? from,
  Origin origin = Origin.home,
}) async {
  final previous = s.unfinished.where((r) => r.label == label).firstOrNull;
  if (previous != null) {
    openSession(context, s, previous, from: from, origin: origin);
    return;
  }
  if (_beginning[s] ?? false) return;
  _beginning[s] = true;
  final Round? r;
  try {
    r = await s.start(label, items, limit ?? s.limit, feed: feed);
  } finally {
    _beginning[s] = false;
  }
  if (!context.mounted) return;
  if (r == null) {
    say(context, 'No unreviewed items in this selection.');
    return;
  }
  openSession(context, s, r, from: from, origin: origin);
}

class SessionPage extends ConsumerStatefulWidget {
  const SessionPage(this.round, {super.key});
  final Round round;
  @override
  ConsumerState<SessionPage> createState() => _SessionPageState();
}

class _SessionPageState extends ConsumerState<SessionPage> {
  final timer = Stopwatch()..start();
  late final int prior = widget.round.elapsed;
  late final AppLifecycleListener life;
  String? warmed;
  late final Sift model;
  bool extending = false, again = false;
  String? feedError;
  bool focus = false;
  final swipe = ValueNotifier<double>(0);
  // Survives a card being rebuilt after its flight back from the viewer.
  final playbacks = <String, Playback>{};
  Playback playback(Media m) => playbacks[m.key] ??= Playback();
  bool get searching {
    final r = widget.round;
    if (!r.growing || feedError != null) return false;
    final mode = modeFor(r.source);
    return extending ||
        model.loading ||
        (mode != null && model.discovery.busy(mode));
  }

  int fed = 0;
  List<Media>? lastGroup;
  Future<void> fill() async {
    final r = widget.round;
    if (!mounted || !r.growing || r.done) return;
    if (extending) {
      again = true;
      return;
    }
    final mode = modeFor(r.source);
    final items = mode == null
        ? model.large
        : model.discovery.groups[mode]![r.source] ?? const <Media>[];
    extending = true;
    try {
      if (!identical(items, lastGroup)) {
        fed = 0;
        lastGroup = items;
      }
      final length = items.length;
      await model.extend(
        r,
        mode == null || length < fed ? items : items.skip(fed),
      );
      fed = length;
    } catch (_) {
      feedError = 'Unable to save additional matches.';
    } finally {
      extending = false;
      if (mounted) {
        if (again) {
          again = false;
          unawaited(fill());
        }
        setState(() {});
      }
    }
  }

  int get elapsed => prior + timer.elapsed.inSeconds;
  @override
  void initState() {
    super.initState();
    model = ref.read(siftProvider);
    model.discovery.suspendWarmup = true;
    if (widget.round.growing) {
      final mode = modeFor(widget.round.source);
      if (mode != null) {
        model.discovery.watch(this, mode);
        model.discovery.addListener(fill);
      } else {
        model.addListener(fill);
      }
      unawaited(fill());
    }
    life = AppLifecycleListener(onPause: timer.stop, onResume: timer.start);
  }

  Animation<double>? arrival;
  final Origin origin = _origin;
  // What the page brings in after its photo, and at rest without one.
  final stage = ProxyAnimation(kAlwaysCompleteAnimation);
  Deal? flight;
  // The front photo is in the air, and its card is empty.
  bool lifted = false, landed = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (arrival != null) return;
    arrival = ModalRoute.of(context)?.animation?..addStatusListener(arrived);
    final route = ModalRoute.of(context);
    if (dealing case final d? when route != null) {
      flight = d;
      lifted = true;
      // Measured for the flight first, out of sight and as if it had arrived.
      if (!route.offstage) return follow(d);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && flight == d && dealing == d) follow(d);
      });
    }
  }

  // Moves what is around the photo along with it.
  void follow(Deal d) {
    stage.parent = arrival;
    // The last session may still be on its way out.
    dealMotion.parent = dealMotion.value == 0
        ? arrival
        : AnimationMax(dealMotion.parent!, arrival!);
  }

  // Ends this page's own flight, and leaves a later one alone.
  void rest() {
    if (flight == null || dealing != flight) return;
    flight = null;
    dealMotion.parent = kAlwaysDismissedAnimation;
    deal(null);
  }

  void arrived(AnimationStatus status) {
    if (status.isDismissed) return rest();
    if (!status.isCompleted) return;
    landed = true;
    rest();
    stage.parent = kAlwaysCompleteAnimation;
    if (lifted) setState(() => lifted = false);
  }

  // Sends the front photo back to where the session was opened from, when it is
  // on top there now. Otherwise the page leaves as it is.
  void leave() {
    // Before it has landed, the flight in turns round by itself.
    if (!landed || context.still || swipe.value > 0) return;
    final m = model.opening(widget.round)
        ? null
        : model.upcoming(widget.round).firstOrNull;
    if (m == null) return;
    final d = flight = deal(m, from: origin, back: true)!;
    // By then the page below has been built with what has changed since.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || dealing != d) return;
      if (!d.met) return rest();
      d.flies = true;
      follow(d);
      setState(() => lifted = true);
    });
  }

  @override
  void dispose() {
    arrival?.removeStatusListener(arrived);
    // Others are listening, and cannot be told while this is being removed.
    if (flight != null) scheduleMicrotask(rest);
    model.removeListener(fill);
    model.discovery.removeListener(fill);
    model.discovery.leave(this);
    model.discovery.suspendWarmup = false;
    model.discovery.wake();
    life.dispose();
    swipe.dispose();
    timer.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(siftProvider);
    final r = widget.round;
    // Hold on until the next photo is known, so none is passed over.
    final next = s.opening(r)
        ? const <Media>[]
        : s.upcoming(r).take(5).toList();
    final waiting = s.loading || searching;
    // The check behind the last card has a moment to itself. Then the deck
    // fades out and the summary fades in, hardly overlapping.
    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        if (popped) leave();
      },
      child: ColoredBox(
        color: context.ink.bg,
        child: AnimatedSwitcher(
          duration: context.time(const Duration(milliseconds: 560)),
          reverseDuration: context.time(const Duration(milliseconds: 380)),
          switchInCurve: const Interval(.55, 1, curve: Curves.easeOutCubic),
          switchOutCurve: const Interval(0, .5),
          // A second quick tap must not land on a button that is not there yet.
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: AnimatedBuilder(
              animation: animation,
              child: child,
              builder: (_, child) =>
                  IgnorePointer(ignoring: animation.value < 1, child: child),
            ),
          ),
          child: KeyedSubtree(
            key: ValueKey(
              next.isNotEmpty
                  ? 'deck'
                  : waiting
                  ? 'waiting'
                  : 'done',
            ),
            child: Builder(builder: (context) => page(context, s, r, next)),
          ),
        ),
      ),
    );
  }

  Widget page(BuildContext context, Sift s, Round r, List<Media> next) {
    final m = next.firstOrNull;
    if (m == null) {
      if (s.loading || searching) {
        return Scaffold(
          appBar: AppBar(
            leading: backControl(context, quiet: true),
            title: Text(r.label),
          ),
          body: Column(
            children: [
              const LinearProgressIndicator(),
              gap,
              Text(
                r.growing
                    ? 'Looking for more matches…'
                    : 'Opening your gallery…',
              ),
              if (s.canUndo(r))
                TextButton(
                  onPressed: () => s.undo(r),
                  child: const Text('Undo last swipe'),
                ),
              if (r.growing)
                TextButton(
                  onPressed: () => setState(() {
                    r.cap = r.keys.length;
                  }),
                  child: const Text('Finish with these items'),
                ),
            ],
          ),
        );
      }
      if (!s.access || s.error != null) {
        return Scaffold(
          appBar: AppBar(leading: backControl(context, quiet: true)),
          body: const Message(
            'Session paused',
            'Check gallery access to resume.',
          ),
        );
      }
      return Completion(r, elapsed);
    }
    final side = deckSide(context);
    final warmKey = '${next.last.key}/$side';
    if (warmed != warmKey) {
      warmed = warmKey;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || warmed != warmKey) return;
        for (final item in next.skip(3)) {
          precacheImage(Thumbnail(item, side), context, onError: (_, stack) {});
        }
      });
    }
    final bar = AppBar(
      toolbarHeight: 48,
      leadingWidth: 56,
      leading: Center(
        child: RoundButton(
          quiet: true,
          tooltip: 'Save and exit',
          icon: const SiftIcon(Glyph.back),
          onPressed: () => context.pop(),
        ),
      ),
      titleSpacing: 8,
      // A long name gives way to the count.
      title: Semantics(
        label: '${r.label}, ${r.count + 1} of ${r.keys.length}',
        excludeSemantics: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                r.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style(15, 600, context.ink.text),
              ),
            ),
            Text(
              ' · ${r.count + 1} / ${r.keys.length}',
              style: style(14, 500, context.ink.muted).tabular,
            ),
          ],
        ),
      ),
      actions: [QueueButton(s.marked, () => context.push('/pending'))],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(2),
        child: ValueListenableBuilder(
          valueListenable: swipe,
          builder: (_, drag, _) => Meter(
            (r.count + drag) / r.keys.length,
            thickness: 2,
            live: true,
            track: context.ink.track,
          ),
        ),
      ),
    );
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: bar.preferredSize,
        child: Entrance(stage, begin: .45, end: .9, dy: -8, child: bar),
      ),
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 12),
            Expanded(
              child: Deck(
                cards: [
                  for (final item in next.take(3))
                    MediaHero(
                      item,
                      key: ValueKey(item.key),
                      dealt: true,
                      corner: 22,
                      flying: item.video
                          ? MediaTile(
                              item,
                              size: side,
                              soft: true,
                              duration: false,
                            )
                          : null,
                      child: item.video
                          ? InlineVideoCard(
                              item,
                              key: ValueKey(item.key),
                              size: side,
                              active: item == m,
                              playback: playback(item),
                            )
                          : MediaTile(item, size: side, soft: true),
                    ),
                ],
                caption: DateFormat.yMMMd().format(m.date),
                detail: ['', m.weight, ?m.album].join(' · '),
                last: next.length == 1 && !r.growing && !s.loading,
                arrival: stage,
                lifted: lifted,
                toggleFocus: () => setState(() => focus = !focus),
                open: () {
                  preview(context, m, size: side, playback: playback(m));
                  if (!s.flag('learnedZoom')) s.set('learnedZoom', true);
                },
                ratio: s.swipeRatio,
                focus: focus,
                progress: swipe,
                reverse: s.flag('reverse'),
                haptics: s.flag('haptic', true),
                favourited: s.favourites.contains(m.key),
                undo: s.canUndo(r)
                    ? () async {
                        if (!s.canUndo(r)) return null;
                        final last = r.actions.last['decision'] as String;
                        await s.undo(r);
                        return Decision.values.byName(last);
                      }
                    : null,
                commit: (d) => s.decide({m: d}, round: r, elapsed: elapsed),
              ),
            ),
            if (searching) const LinearProgressIndicator(minHeight: 2),
            Reveal(
              visible:
                  feedError != null ||
                  searching ||
                  !focus && !s.flag('learnedZoom'),
              child: Entrance(
                stage,
                begin: .58,
                child: Text(
                  feedError ??
                      (searching
                          ? 'Finding more matches…'
                          : m.video
                          ? 'Tap to play video'
                          : 'Tap photo to zoom'),
                  style: style(13, 480, context.ink.muted),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

// What is waiting to be deleted, and how much space that would free. It gives a
// small nudge when something is added.
class QueueButton extends StatefulWidget {
  const QueueButton(
    this.marked,
    this.onTap, {
    super.key,
    this.weight = true,
    this.soft = false,
  });
  final MediaTotals marked;
  final VoidCallback onTap;
  // Whether to show the size beside the count.
  final bool weight;
  // On soft red, for pages where it is a way in rather than a running total.
  final bool soft;
  @override
  State<QueueButton> createState() => _QueueButtonState();
}

class _QueueButtonState extends State<QueueButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController nudge;
  @override
  void initState() {
    super.initState();
    nudge = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
  }

  // The totals are updated in place, so remember the count.
  late int count = widget.marked.count;
  @override
  void didUpdateWidget(QueueButton old) {
    super.didUpdateWidget(old);
    if (widget.marked.count > count && !context.still) nudge.forward(from: 0);
    count = widget.marked.count;
  }

  @override
  void dispose() {
    nudge.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final marked = widget.marked;
    const tooltip = 'Review marked items';
    final ink = widget.soft ? c.dangerText : c.text;
    final tall = !widget.soft
        ? 32.0
        : widget.weight
        ? 34.0
        : 36.0;
    if (marked.count == 0) {
      return RoundButton(
        quiet: true,
        tooltip: tooltip,
        icon: SiftIcon(Glyph.trash, size: widget.soft ? 22 : 20),
        onPressed: widget.onTap,
      );
    }
    final size = !widget.weight || marked.size == 0
        ? null
        : '${bytes(marked.size, marked.size < 1000000000 ? 0 : 1)}${marked.unknown > 0 ? "+" : ""}';
    return AnimatedBuilder(
      animation: nudge,
      builder: (_, child) => Transform.scale(
        scale: 1 + .06 * math.sin(math.pi * nudge.value),
        child: child,
      ),
      child: Semantics(
        liveRegion: true,
        child: Tooltip(
          message: tooltip,
          child: TextButton(
            onPressed: widget.onTap,
            style: TextButton.styleFrom(
              // Drawn at this height. The padded target around it is 48.
              minimumSize: Size(48, tall),
              tapTargetSize: MaterialTapTargetSize.padded,
              visualDensity: VisualDensity.standard,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              backgroundColor: widget.soft ? c.blush : c.well,
              foregroundColor: ink,
              shape: const StadiumBorder(),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .32,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SiftIcon(
                      Glyph.trash,
                      size: !widget.soft
                          ? 14
                          : widget.weight
                          ? 16
                          // As large to the eye as the gear beside it.
                          : 22,
                      color: c.dangerText,
                    ),
                    const SizedBox(width: 6),
                    Text.rich(
                      TextSpan(
                        text: '${marked.count}',
                        children: [
                          if (size != null)
                            TextSpan(
                              text: ' · $size${widget.soft ? " ›" : ""}',
                              style: style(
                                13,
                                500,
                                widget.soft ? ink : c.muted,
                              ),
                            ),
                        ],
                      ),
                      semanticsLabel:
                          '${marked.count} marked, ${marked.weight} estimated savings',
                      style: style(
                        widget.soft && !widget.weight ? 14.5 : 13,
                        650,
                        ink,
                      ).tabular,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Completion extends ConsumerStatefulWidget {
  const Completion(this.round, this.seconds, {super.key});
  final Round round;
  final int seconds;
  @override
  ConsumerState<Completion> createState() => _CompletionState();
}

class _CompletionState extends ConsumerState<Completion> {
  bool busy = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(siftProvider).finish(widget.round, widget.seconds);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(siftProvider);
    final r = widget.round;
    final queued = MediaTotals(
      r.actions
          .map((a) => s.byKey[a['media']])
          .whereType<Media>()
          .where((m) => s.states[m.key] == Decision.trash),
    );
    final c = context.ink;
    final marked = r.marked, kept = r.count - marked;
    final keptShare = r.count == 0 ? 0 : (kept / r.count * 100).round();
    final markedShare = r.count == 0 ? 0 : 100 - keptShare;
    final left = s.pending.length;
    Widget mark = Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(shape: BoxShape.circle, color: c.leaf),
      child: Icon(LucideIcons.check, size: 20, color: c.lime),
    );
    if (!context.still) {
      mark = mark
          .animate()
          .fadeIn(duration: 240.ms)
          .scale(
            begin: const Offset(.8, .8),
            curve: Curves.easeOutCubic,
            duration: 320.ms,
          );
    }
    Widget legend(Color color, String text) => Flexible(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(radius: 3.5, backgroundColor: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style(13, 500, c.muted).tabular,
            ),
          ),
        ],
      ),
    );
    Widget body(BoxConstraints box) {
      final tight = box.maxHeight < 720;
      Widget room(double full) => SizedBox(height: tight ? full * .4 : full);
      return Padding(
        padding: EdgeInsets.fromLTRB(20, tight ? 0 : 8, 20, tight ? 8 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${r.label} · ${clock(widget.seconds)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style(14, 500, c.muted).tabular,
                    ),
                  ),
                  if (s.canUndo(r))
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: c.lime,
                        minimumSize: const Size(44, 44),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        textStyle: style(14, 550),
                      ),
                      icon: const Icon(LucideIcons.undo2, size: 16),
                      label: const Text(
                        'Undo',
                        semanticsLabel: 'Undo last swipe',
                      ),
                      onPressed: busy
                          ? null
                          : () async {
                              setState(() => busy = true);
                              await s.reopenAndUndo(r);
                            },
                    ),
                ],
              ),
            ),
            room(20),
            Align(alignment: Alignment.centerLeft, child: mark),
            room(16),
            Semantics(
              header: true,
              child: Text('All sifted', style: style(tight ? 28 : 32, 650)),
            ),
            room(24),
            Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Roll(
                  queued.size,
                  (n) => queued.size > 0
                      ? '${bytes(n)}${queued.unknown > 0 ? "+" : ""}'
                      : queued.weight,
                  duration: Motion.storage,
                  style: style(tight ? 46 : 54, 600, c.text).copyWith(
                    letterSpacing: -.045 * (tight ? 46 : 54),
                    height: 1.12,
                  ),
                ),
              ),
            ),
            room(8),
            Text(
              queued.count > 0
                  ? 'Estimated savings · ${queued.types} pending'
                  : marked == 0
                  ? 'Nothing marked in this session'
                  : 'Nothing left pending from this session',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: style(14, 450, c.muted).tabular,
            ),
            room(24),
            SplitBar(
              (kept.toDouble(), marked.toDouble(), 0),
              (c.lime, c.danger, c.line),
              height: 6,
              label: '$kept kept, $marked marked',
            ),
            const SizedBox(height: 8),
            ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  legend(c.lime, '$kept kept ($keptShare%)'),
                  space,
                  legend(c.danger, '$marked marked ($markedShare%)'),
                ],
              ),
            ),
            room(20),
            Row(
              children: [
                for (final (i, e) in [
                  (r.count, 'Reviewed'),
                  (kept, 'Kept'),
                  (marked, 'Marked'),
                ].indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: MergeSemantics(
                      child: Well(
                        radius: 14,
                        padding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: tight ? 8 : 14,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${e.$1}',
                                style: style(24, 600, c.text).tabular,
                              ),
                            ),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(e.$2, style: style(13, 500, c.muted)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            room(16),
            const Divider(),
            for (final (name, value) in [
              (
                'Gallery size',
                queued.size == 0
                    ? bytes(s.totalBytes, 2)
                    : '${bytes(s.totalBytes, 2)} → ${bytes(math.max(0, s.totalBytes - queued.size), 2)}',
              ),
              (
                'Favourited',
                '${r.actions.where((a) => a["decision"] == "star").length}',
              ),
              ('Session time', clock(widget.seconds)),
            ]) ...[
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: tight ? 34 : 45),
                child: Row(
                  children: [
                    Text(name, style: style(15, 500, c.muted)),
                    space,
                    Expanded(
                      child: Text(
                        value,
                        textAlign: TextAlign.end,
                        style: style(15, 550, c.text).tabular,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(),
            ],
            SizedBox(height: tight ? 8 : 16),
            const Spacer(),
            if (left > 0)
              MainButton(
                'Review $left ${left == 1 ? "deletion" : "deletions"}',
                () => context.push('/pending'),
                height: 52,
              )
            else
              MainButton('New session', () => context.go('/clean'), height: 52),
            const SizedBox(height: 8),
            Row(
              children: [
                if (left > 0) ...[
                  Expanded(
                    child: WellButton(
                      'New session',
                      () => context.go('/clean'),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(child: WellButton('Home', () => context.go('/home'))),
              ],
            ),
          ],
        ),
      );
    }

    // Fills one screen. It scrolls only when large text or a short window
    // leaves too little room.
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: IntrinsicHeight(child: body(box)),
            ),
          ),
        ),
      ),
    );
  }
}
