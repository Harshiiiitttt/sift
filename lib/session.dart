import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'effects.dart' show DeletionStatus;
import 'icons.dart';

// Opens a session. When [from] is the photo it starts with, that photo flies
// from where it is shown to the top of the deck.
void openSession(BuildContext context, Sift s, Round r, {Media? from}) {
  final first = s.opening(r) ? null : s.upcoming(r).firstOrNull;
  final flies = !context.still && from != null && from.key == first?.key;
  deal(flies ? from : null);
  s.opened(r);
  context.push('/session', extra: r);
}

// The deck rises and settles into place as the page behind it fades.
Page<void> sessionRoute(BuildContext context, LocalKey key, Round round) {
  final expand = dealingPhoto && !context.still;
  return CustomTransitionPage(
    key: key,
    child: SessionPage(round),
    transitionDuration: context.time(const Duration(milliseconds: 440)),
    reverseTransitionDuration: context.time(Motion.sheet),
    transitionsBuilder: (context, animation, _, child) {
      // Fade through the canvas so the two sets of controls never overlap
      // behind the photo. The deck stays still for the landing.
      if (expand) {
        return Stack(
          fit: StackFit.expand,
          children: [
            FadeTransition(
              opacity: animation.drive(
                CurveTween(curve: const Interval(0, .3, curve: Curves.easeOut)),
              ),
              child: ColoredBox(color: context.ink.bg),
            ),
            FadeTransition(
              opacity: animation.drive(
                CurveTween(
                  curve: const Interval(.3, .9, curve: Curves.easeOut),
                ),
              ),
              child: child,
            ),
          ],
        );
      }
      final rise = animation.drive(CurveTween(curve: Curves.easeOutCubic));
      return FadeTransition(
        opacity: animation.drive(
          CurveTween(curve: const Interval(0, .55, curve: Curves.easeOut)),
        ),
        child: ColoredBox(
          color: context.ink.bg,
          child: AnimatedBuilder(
            animation: rise,
            child: child,
            builder: (_, child) => Transform.translate(
              offset: Offset(0, 56 * (1 - rise.value)),
              child: Transform.scale(
                scale: .92 + .08 * rise.value,
                child: child,
              ),
            ),
          ),
        ),
      );
    },
  );
}

Future<void> begin(
  BuildContext context,
  Sift s,
  String label,
  Iterable<Media> items, {
  int? limit,
  String? feed,
  Media? from,
}) async {
  final previous = s.unfinished.where((r) => r.label == label).firstOrNull;
  if (previous != null) {
    openSession(context, s, previous, from: from);
    return;
  }
  final r = await s.start(label, items, limit ?? s.limit, feed: feed);
  if (!context.mounted) return;
  if (r == null) {
    say(context, 'No unreviewed items in this selection.');
    return;
  }
  openSession(context, s, r, from: from);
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
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (arrival != null) return;
    arrival = ModalRoute.of(context)?.animation?..addStatusListener(arrived);
  }

  void arrived(AnimationStatus status) {
    if (status.isCompleted || status.isDismissed) deal(null);
  }

  @override
  void dispose() {
    arrival?.removeStatusListener(arrived);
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
    return ColoredBox(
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
          child: Builder(builder: (context) => stage(context, s, r, next)),
        ),
      ),
    );
  }

  Widget stage(BuildContext context, Sift s, Round r, List<Media> next) {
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
    final pixels =
        ((MediaQuery.sizeOf(context).width - 28) *
                MediaQuery.devicePixelRatioOf(context))
            .ceil();
    final side = pixels <= 640
        ? 640
        : pixels <= 840
        ? 840
        : 1080;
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
    return Scaffold(
      appBar: AppBar(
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
                      flying: item.video ? MediaTile(item, size: side) : null,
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
        icon: SiftIcon(Glyph.trash, size: widget.soft ? 17 : 20),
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
                          : 17,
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

class PendingPage extends ConsumerStatefulWidget {
  const PendingPage({super.key, this.only});
  // Keys to select and show first. Otherwise everything waiting is selected.
  final Set<String>? only;
  @override
  ConsumerState<PendingPage> createState() => _PendingPageState();
}

class _PendingPageState extends ConsumerState<PendingPage> {
  late Set<String> selected = ref
      .read(siftProvider)
      .pending
      .where((m) => widget.only?.contains(m.key) ?? true)
      // Marks made before an album was protected need a deliberate choice.
      .where((m) => !ref.read(siftProvider).isProtected(m))
      .map((m) => m.key)
      .toSet();
  List<Media> waiting(Sift s) {
    final only = widget.only;
    if (only == null) return s.pending;
    return [
      ...s.pending.where((m) => only.contains(m.key)),
      ...s.pending.where((m) => !only.contains(m.key)),
    ];
  }

  List<Media>? operation;
  MediaTotals confirmed = MediaTotals();
  int before = 0;
  int? delta;
  bool done = false;
  // Leaving the grid. Excluded from the selection straight away.
  final restoring = <String>{};

  // A deletion plays out on the grid before the summary replaces it. The grid
  // keeps the items it started with, so rows do not close up part way.
  List<Media> display = const [];
  Set<String> deletingKeys = const {};
  // Confirmed deletions, with each one's place in the staggered exit.
  final dissolving = <String, int>{};
  Future<void> exit = Future.value();
  bool showSummary = false;
  bool get deletingPhase => operation != null && !showSummary;
  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  // Counts from the first row on screen and stops at eight, so a large batch
  // leaves as briskly as a small one.
  void dissolve(List<Media> batch) {
    final row = (MediaQuery.sizeOf(context).width - 22) / 2;
    final first = scroll.hasClients
        ? math.max(0, (scroll.offset - 4) / row).floor() * 2
        : 0;
    final places = {for (final (i, m) in display.indexed) m.key: i};
    setState(() {
      for (final m in batch) {
        confirmed.change(m, 1);
        selected.remove(m.key);
        dissolving[m.key] = ((places[m.key] ?? 0) - first).clamp(0, 7);
      }
    });
    if (!context.still && batch.isNotEmpty) {
      final last = batch.map((m) => dissolving[m.key]!).reduce(math.max);
      exit = Future.delayed(_PendingTile.stagger * last + _PendingTile.beat);
    }
  }

  void finish(Sift s) {
    if (s.marked.count == 0) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      operation = null;
      showSummary = false;
      display = const [];
      deletingKeys = const {};
      dissolving.clear();
    });
  }

  void toggle(Sift s, Media m) {
    if (s.flag('haptic', true)) HapticFeedback.selectionClick();
    setState(() {
      if (!selected.remove(m.key)) selected.add(m.key);
    });
  }

  Future<void> restore(Sift s, Media m) async {
    if (!restoring.add(m.key)) return;
    final messenger = ScaffoldMessenger.of(context);
    final motion = context.still ? AnimationStyle.noAnimation : null;
    setState(() {});
    bool saved = false;
    try {
      // The tile's own exit runs meanwhile. Leaving the page still commits.
      if (motion == null) await Future<void>.delayed(_PendingTile.exit);
      await s.decide({m: Decision.keep});
      saved = s.states[m.key] == Decision.keep;
    } catch (_) {
      // Reported below. The item stays in the queue.
    } finally {
      restoring.remove(m.key);
      if (mounted) setState(() {});
    }
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          persist: false,
          duration: const Duration(seconds: 4),
          content: Text(
            saved ? 'Restored to kept.' : 'Could not restore this item.',
          ),
          action: saved
              ? SnackBarAction(
                  label: 'Undo',
                  onPressed: () {
                    // Skip if the item changed or was decided again since.
                    if (s.byKey.containsKey(m.key) &&
                        s.states[m.key] == Decision.keep) {
                      s.decide({m: Decision.trash});
                    }
                  },
                )
              : null,
        ),
        snackBarAnimationStyle: motion,
      );
  }

  Future<int?> freeSpace() async {
    try {
      return await device.invokeMethod<int>('freeBytes');
    } catch (_) {
      return null;
    }
  }

  Future<void> remove(Sift s, List<Media> items) async {
    final ok = await _confirmDeletion(context, items);
    if (!ok || !mounted || operation != null) return;
    final still = context.still;
    if (s.flag('haptic', true)) HapticFeedback.selectionClick();
    setState(() {
      operation = items;
      display = waiting(s).where((m) => !restoring.contains(m.key)).toList();
      deletingKeys = items.map((m) => m.key).toSet();
      dissolving.clear();
      exit = Future.value();
      before = s.totalBytes;
      confirmed = MediaTotals();
      delta = null;
      showSummary = false;
      done = false;
    });
    try {
      // The tiles draw in before the first one can leave.
      final compressed = still ? null : Future<void>.delayed(_PendingTile.beat);
      final before = await freeSpace();
      if (compressed != null) await compressed;
      await s.deleteSelected(
        items.map((m) => m.key).toSet(),
        onConfirmed: (batch) {
          if (mounted) {
            dissolve(batch);
          } else {
            for (final m in batch) {
              confirmed.change(m, 1);
            }
          }
        },
      );
      final after = await freeSpace();
      if (before != null && after != null) delta = after - before;
    } finally {
      // Anything not confirmed returns to full size first.
      if (mounted) setState(() => done = true);
      if (!still) {
        await Future.wait([
          exit,
          if (confirmed.count < items.length)
            Future<void>.delayed(const Duration(milliseconds: 240)),
        ]);
      }
      if (mounted) setState(() => showSummary = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(siftProvider);
    final removing = deletingPhase;
    final list = removing ? display : waiting(s);
    final staying = list.where((m) => !restoring.contains(m.key)).toList();
    final picked = staying.where((m) => selected.contains(m.key)).toList();
    final all = removing
        ? operation!.length == display.length
        : picked.length == staying.length;
    final count = removing
        ? operation!.length - confirmed.count
        : picked.length;
    final totals = MediaTotals(removing ? operation! : picked);
    return PopScope(
      canPop: operation == null ? !s.deleting : showSummary,
      child: ColoredBox(
        color: context.ink.bg,
        child: AnimatedSwitcher(
          duration: context.time(const Duration(milliseconds: 260)),
          reverseDuration: context.time(_PendingTile.beat),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic.flipped,
          transitionBuilder: (child, animation) => _Arrival(
            animation: animation,
            child: FadeTransition(opacity: animation, child: child),
          ),
          child: showSummary
              ? Scaffold(
                  key: const ValueKey('summary'),
                  body: _Rise(
                    14,
                    child: SafeArea(
                      child: DeletionStatus(
                        operation!,
                        confirmed,
                        delta,
                        () => finish(s),
                        before: before,
                        total: s.recovered,
                        milestone: s.reached,
                        remaining: s.marked.count > 0,
                        haptics: s.flag('haptic', true),
                      ),
                    ),
                  ),
                )
              : queue(s, list, picked, totals, count, all),
        ),
      ),
    );
  }

  Widget queue(
    Sift s,
    List<Media> list,
    List<Media> picked,
    MediaTotals totals,
    int count,
    bool all,
  ) {
    final removing = deletingPhase;
    final c = context.ink;
    final still = s.deleting || removing;
    return Scaffold(
      key: const ValueKey('queue'),
      extendBody: true,
      appBar: quietBar(
        context,
        'Review deletions',
        action: list.isEmpty
            ? null
            : all
            ? 'Deselect all'
            : 'Select all',
        onAction: still
            ? null
            : () => setState(
                () => selected = all ? {} : list.map((m) => m.key).toSet(),
              ),
      ),
      body: SafeArea(
        bottom: false,
        child: list.isEmpty
            ? const Message(
                'Nothing marked',
                'Items you swipe away will appear here. Your originals stay in the gallery until you confirm.',
                icon: LucideIcons.trash2,
              )
            : AbsorbPointer(
                absorbing: still,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(end: totals.size.toDouble()),
                              duration: context.time(Motion.progress),
                              curve: Curves.easeOutCubic,
                              builder: (_, v, _) =>
                                  totals.size == 0 && totals.unknown > 0
                                  ? const BigFigure('Size unknown')
                                  : BigFigure(
                                      '${bytes(v.round())}${totals.unknown > 0 ? "+" : ""}',
                                      word: 'to free',
                                    ),
                            ),
                          ),
                          space,
                          MediaQuery.withClampedTextScaling(
                            maxScaleFactor: 1.4,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                DecoratedBox(
                                  decoration: ShapeDecoration(
                                    shape: const StadiumBorder(),
                                    color: c.well,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    child: Roll(
                                      count,
                                      (n) => tally(n, 'item'),
                                      maxLines: 1,
                                      style: style(13, 620, c.text),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  [
                                    if (totals.photos > 0 || totals.count == 0)
                                      tally(totals.photos, 'photo'),
                                    if (totals.videos > 0)
                                      tally(totals.videos, 'video'),
                                  ].join(' · '),
                                  maxLines: 1,
                                  style: style(13, 450, c.muted).tabular,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    // The delete button shows its own progress.
                    if (s.loading && !removing) const LinearProgressIndicator(),
                    Expanded(
                      child: Builder(
                        builder: (context) => GridView.builder(
                          controller: scroll,
                          padding: EdgeInsets.fromLTRB(
                            16,
                            4,
                            16,
                            MediaQuery.paddingOf(context).bottom + 20,
                          ),
                          itemCount: list.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                mainAxisSpacing: 10,
                                crossAxisSpacing: 10,
                              ),
                          findChildIndexCallback: (key) {
                            final i = list.indexWhere(
                              (m) => ValueKey(m.key) == key,
                            );
                            return i < 0 ? null : i;
                          },
                          itemBuilder: (context, i) {
                            final m = list[i];
                            return _PendingTile(
                              m,
                              key: ValueKey(m.key),
                              active:
                                  deletingKeys.contains(m.key) ||
                                  selected.contains(m.key),
                              leaving: restoring.contains(m.key),
                              compressing:
                                  removing &&
                                  !done &&
                                  deletingKeys.contains(m.key),
                              dissolving: dissolving[m.key],
                              locked: s.isProtected(m),
                              toggle: () => toggle(s, m),
                              restore: () => restore(s, m),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
      // Outside the body, so snackbars float above the delete button.
      bottomNavigationBar: list.isEmpty
          ? null
          : AbsorbPointer(
              absorbing: still,
              child: _Rise(
                10,
                child: FloatingDock(
                  child: _DeleteButton(
                    totals.size == 0
                        ? 'Delete ${tally(count, 'item')}'
                        : 'Delete ${tally(count, 'item')} · ${bytes(totals.size)}',
                    s.loading || count == 0 || removing
                        ? null
                        : () => remove(s, picked),
                    progress: removing
                        ? (confirmed.count, operation!.length)
                        : null,
                  ),
                ),
              ),
            ),
    );
  }
}

// Asks once more before anything leaves the gallery.
Future<bool> _confirmDeletion(BuildContext context, List<Media> items) async {
  final totals = MediaTotals(items);
  final answer = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    shape: const RoundedRectangleBorder(),
    sheetAnimationStyle: context.transition,
    builder: (sheet) {
      final c = sheet.ink;
      Widget pill(String label, Color fill, Color ink, bool result) => Expanded(
        child: Press(
          child: FilledButton(
            onPressed: () => Navigator.pop(sheet, result),
            style: FilledButton.styleFrom(
              backgroundColor: fill,
              foregroundColor: ink,
              minimumSize: const Size(48, 52),
              textStyle: style(16, 650),
            ),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
          ),
        ),
      );
      return SafeArea(
        minimum: const EdgeInsets.all(12),
        child: Material(
          color: c.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
            side: BorderSide(color: c.line),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Fan(items.take(3).toList()),
                const SizedBox(height: 20),
                Semantics(
                  header: true,
                  child: Text(
                    'Delete ${tally(items.length, 'item')}?',
                    textAlign: TextAlign.center,
                    style: style(22, 650, c.text).tabular,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  totals.size == 0
                      ? 'These will be removed from your gallery'
                      : '${bytes(totals.size)}${totals.unknown > 0 ? "+" : ""} will be freed from your gallery',
                  textAlign: TextAlign.center,
                  style: style(15, 550, c.text).tabular,
                ),
                const SizedBox(height: 6),
                Text(
                  'Can be permanent. Synced copies may go too.',
                  textAlign: TextAlign.center,
                  style: style(13, 450, c.muted),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    pill('Cancel', c.soft, c.text, false),
                    const SizedBox(width: 10),
                    pill('Delete', c.danger, c.onDanger, true),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  return answer == true;
}

// Up to three of the photos, held like a small hand of cards.
class _Fan extends StatelessWidget {
  const _Fan(this.items);
  final List<Media> items;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    // The first photo goes on top, in the middle.
    final places = switch (items.length) {
      1 => const [0.0],
      2 => const [-.5, .5],
      _ => const [0.0, -1.0, 1.0],
    };
    return SizedBox(
      height: 96,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (int i = items.length - 1; i >= 0; i--)
            Transform.translate(
              offset: Offset(38 * places[i], 4 * places[i].abs()),
              child: Transform.rotate(
                angle: places[i] * 8 * math.pi / 180,
                child: Container(
                  width: 68,
                  height: 84,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    // Keeps the photos apart where they overlap.
                    color: c.surface,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: c.line),
                  ),
                  child: MediaTile(items[i], radius: 12, duration: false),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// How far a page has arrived, for the parts of it that also move.
class _Arrival extends InheritedWidget {
  const _Arrival({required this.animation, required super.child});
  final Animation<double> animation;
  @override
  bool updateShouldNotify(_Arrival old) => animation != old.animation;
}

class _Rise extends StatelessWidget {
  const _Rise(this.distance, {required this.child});
  final double distance;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final animation = context
        .dependOnInheritedWidgetOfExactType<_Arrival>()!
        .animation;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (_, child) => Transform.translate(
        offset: Offset(0, distance * (1 - animation.value)),
        child: child,
      ),
    );
  }
}

// Becomes its own progress bar once a deletion is confirmed.
class _DeleteButton extends StatelessWidget {
  const _DeleteButton(this.label, this.onTap, {this.progress});
  final String label;
  final VoidCallback? onTap;
  // Items confirmed so far, out of all being removed.
  final (int, int)? progress;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final running = progress;
    final time = context.time(_PendingTile.beat);
    return Press(
      enabled: onTap != null,
      child: Semantics(
        liveRegion: running != null,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            shadows: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .16),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: FilledButton(
            onPressed: onTap,
            clipBehavior: Clip.antiAlias,
            style: FilledButton.styleFrom(
              animationDuration: time,
              backgroundColor: c.danger,
              foregroundColor: c.onDanger,
              // Opaque, because photos pass underneath.
              disabledBackgroundColor: running != null ? c.night : c.well,
              disabledForegroundColor: running != null
                  ? c.onMedia.text
                  : c.muted,
              minimumSize: const Size.fromHeight(54),
              padding: EdgeInsets.zero,
              shape: const StadiumBorder(),
              textStyle: style(16, 650).tabular,
            ),
            child: SizedBox(
              height: 54,
              width: double.infinity,
              child: Stack(
                children: [
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: AnimatedSwitcher(
                        duration: time,
                        // Large text shrinks to fit rather than wrapping.
                        child: FittedBox(
                          key: ValueKey(running != null),
                          fit: BoxFit.scaleDown,
                          child: running == null
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const SiftIcon(Glyph.trash, size: 18),
                                    const SizedBox(width: 8),
                                    Text(label, maxLines: 1),
                                  ],
                                )
                              : Roll(
                                  running.$1,
                                  (n) => 'Deleting $n of ${running.$2}…',
                                  maxLines: 1,
                                ),
                        ),
                      ),
                    ),
                  ),
                  if (running != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 3.5,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(
                          begin: 0,
                          end: math.max(.08, running.$1 / running.$2),
                        ),
                        duration: context.time(Motion.progress),
                        curve: Curves.easeOutCubic,
                        builder: (_, v, _) => FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: v,
                          child: ColoredBox(color: c.onMedia.lime),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PendingTile extends StatelessWidget {
  const _PendingTile(
    this.item, {
    super.key,
    required this.active,
    required this.leaving,
    this.compressing = false,
    this.dissolving,
    this.locked = false,
    required this.toggle,
    required this.restore,
  });
  static const exit = Duration(milliseconds: 180);
  static const beat = Duration(milliseconds: 220);
  static const stagger = Duration(milliseconds: 45);
  final Media item;
  final bool active, leaving, compressing, locked;
  // Place in the staggered exit, once this item is confirmed deleted.
  final int? dissolving;
  final VoidCallback toggle, restore;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final gone = dissolving != null;
    final wait = stagger * (dissolving ?? 0);
    final duration = context.time(
      gone
          ? wait + beat
          : leaving
          ? exit
          : compressing
          ? beat
          : Motion.filter,
    );
    // The stagger is part of the animation, so no timers are needed.
    final curve = gone
        ? Interval(
            wait.inMicroseconds / (wait + beat).inMicroseconds,
            1,
            curve: Curves.easeInCubic,
          )
        : leaving
        ? Curves.easeInCubic
        : Curves.easeOutCubic;
    return IgnorePointer(
      ignoring: leaving || gone,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: gone ? 14 : 0),
        duration: duration,
        curve: curve,
        builder: (_, y, child) =>
            Transform.translate(offset: Offset(0, y), child: child),
        child: AnimatedOpacity(
          opacity: leaving || gone ? 0 : 1,
          duration: duration,
          curve: curve,
          child: AnimatedScale(
            // On top of the five percent a selected photo already gives up.
            scale: gone
                ? .72 / .95
                : leaving
                ? .7
                : 1,
            duration: duration,
            curve: curve,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // A selected photo draws in and shows the mat behind it.
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.mat,
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                AnimatedScale(
                  scale: active ? .95 : 1,
                  duration: context.time(Motion.filter),
                  curve: Curves.easeOutCubic,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      GestureDetector(
                        onTap: () => preview(context, item),
                        child: MediaHero(
                          item,
                          child: MediaTile(item, radius: 14),
                        ),
                      ),
                      IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: c.line),
                          ),
                        ),
                      ),
                      // Takes out the colour while the item is removed.
                      // Blending in place avoids a layer for every tile.
                      TweenAnimationBuilder<double>(
                        tween: Tween(
                          end: gone
                              ? .9
                              : compressing
                              ? .35
                              : 0,
                        ),
                        duration: duration,
                        curve: curve,
                        builder: (_, v, _) => v == 0
                            ? const SizedBox.shrink()
                            : IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.grey.withValues(alpha: v),
                                    backgroundBlendMode: BlendMode.saturation,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  top: 0,
                  right: 0,
                  child: IconButton(
                    tooltip: active ? 'Deselect' : 'Select',
                    isSelected: active,
                    onPressed: toggle,
                    icon: PickMark(active),
                  ),
                ),
                if (locked)
                  const Positioned(top: 8, left: 8, child: LockBadge()),
                Positioned(
                  bottom: 0,
                  left: 0,
                  child: IconButton(
                    tooltip: 'Restore to kept',
                    onPressed: restore,
                    icon: CircleAvatar(
                      radius: 13,
                      backgroundColor: c.scrim,
                      child: Icon(
                        LucideIcons.undo2,
                        color: c.onMedia.text,
                        size: 14,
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
  }
}
