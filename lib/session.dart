import 'dart:async';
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
import 'effects.dart';

Future<void> begin(
  BuildContext context,
  Sift s,
  String label,
  Iterable<Media> items, {
  int? limit,
  String? feed,
}) async {
  final previous = s.unfinished.where((r) => r.label == label).firstOrNull;
  if (previous != null) {
    context.push('/session', extra: previous);
    return;
  }
  final r = await s.start(label, items, limit ?? s.limit, feed: feed);
  if (!context.mounted) return;
  if (r == null) {
    say(context, 'No unreviewed items in this selection.');
    return;
  }
  context.push('/session', extra: r);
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

  @override
  void dispose() {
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
    final next = s.upcoming(r).take(5).toList();
    final m = next.firstOrNull;
    if (m == null) {
      if (s.loading || searching) {
        return Scaffold(
          appBar: AppBar(leading: backControl(context), title: Text(r.label)),
          body: Column(
            children: [
              const LinearProgressIndicator(),
              gap,
              const Text('Looking for more matches…'),
              if (s.canUndo(r))
                TextButton(
                  onPressed: () => s.undo(r),
                  child: const Text('Undo last swipe'),
                ),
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
          appBar: AppBar(leading: backControl(context)),
          body: const Message(
            'Session paused',
            'Check gallery access to resume.',
          ),
        );
      }
      return Completion(r, elapsed);
    }
    final pixels =
        (MediaQuery.sizeOf(context).width *
                .785 *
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
        leading: Center(
          child: RoundButton(
            tooltip: 'Save and exit',
            icon: const Icon(LucideIcons.chevronLeft),
            onPressed: () => context.pop(),
          ),
        ),
        title: Pill('${r.count + 1}  /  ${r.keys.length}'),
        actions: [
          RoundButton(
            tooltip: 'Focus mode',
            icon: Icon(
              focus ? LucideIcons.minimize2 : LucideIcons.maximize2,
              color: focus ? context.ink.lime : null,
            ),
            onPressed: () => setState(() => focus = !focus),
          ),
          RoundButton(
            count: s.marked.count,
            tooltip: 'Review marked items',
            icon: const Icon(LucideIcons.trash2),
            onPressed: () => context.push('/pending'),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(5),
          child: Padding(
            padding: gutter,
            child: ValueListenableBuilder(
              valueListenable: swipe,
              builder: (_, drag, _) => Meter(
                (r.count + drag) / r.keys.length,
                thickness: 5,
                live: true,
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 12),
            Reveal(
              visible: !focus,
              child: Semantics(
                liveRegion: true,
                child: Pill(
                  '${s.marked.count} marked · ${s.marked.weight} estimated savings',
                  danger: true,
                ),
              ),
            ),
            Expanded(
              child: Deck(
                cards: [
                  for (final item in next.take(3))
                    MediaHero(
                      item,
                      key: ValueKey(item.key),
                      flying: item.video ? MediaTile(item, size: side) : null,
                      child: item.video
                          ? InlineVideoCard(item, size: side, active: item == m)
                          : MediaTile(item, size: side),
                    ),
                ],
                caption: '${DateFormat.yMMMd().format(m.date)}  ·  ${m.weight}',
                open: () {
                  preview(context, m, size: side);
                  if (!s.flag('learnedZoom')) s.set('learnedZoom', true);
                },
                ratio: s.swipeRatio,
                focus: focus,
                progress: swipe,
                reverse: s.flag('reverse'),
                haptics: s.flag('haptic', true),
                undo: s.canUndo(r) ? () => s.undo(r) : null,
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
    Widget mark = Center(
      child: Panel(
        radius: 50,
        padding: const EdgeInsets.all(12),
        child: Icon(LucideIcons.circleCheck, size: 32, color: context.ink.lime),
      ),
    );
    if (!context.still) {
      mark = mark
          .animate()
          .fadeIn(duration: 240.ms)
          .scale(
            begin: const Offset(.76, .76),
            curve: Curves.easeOutBack,
            duration: 440.ms,
          );
    }
    Widget body(BoxConstraints box) {
      final tight = box.maxHeight < 700;
      final small = SizedBox(height: tight ? 4 : 10);
      return Padding(
        padding: EdgeInsets.fromLTRB(24, tight ? 8 : 16, 24, tight ? 4 : 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Spacer(),
            mark,
            small,
            Text(
              'All sifted.',
              style: style(tight ? 30 : 34, 730),
              textAlign: TextAlign.center,
            ),
            Text(
              r.label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style(15, 500, context.ink.muted),
            ),
            small,
            Text(
              queued.weight,
              textAlign: TextAlign.center,
              style: style(tight ? 28 : 32, 730, context.ink.lime),
            ),
            Text(
              'Estimated savings · ${queued.types} pending',
              textAlign: TextAlign.center,
            ),
            if (queued.size > 0) ...[
              SizedBox(height: tight ? 5 : 12),
              BeforeAfter(s.totalBytes, s.totalBytes - queued.size),
            ],
            const SizedBox(height: 8),
            const Spacer(),
            GroupCard([
              for (final e in {
                'Reviewed': '${r.count}',
                'Kept': '${r.count - r.marked}',
                'Favourited':
                    '${r.actions.where((a) => a["decision"] == "star").length}',
                'Marked during session': '${r.marked}',
                'Session time': clock(widget.seconds),
              }.entries)
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: tight ? 5 : 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          e.key,
                          style: style(15, 500, context.ink.muted),
                        ),
                      ),
                      Text(e.value, style: style(16, 660)),
                    ],
                  ),
                ),
            ]),
            const Spacer(),
            small,
            if (s.canUndo(r))
              TextButton.icon(
                icon: const Icon(LucideIcons.undo2),
                label: const Text('Undo last swipe'),
                onPressed: busy
                    ? null
                    : () async {
                        setState(() => busy = true);
                        await s.reopenAndUndo(r);
                      },
              ),
            if (s.pending.isNotEmpty) ...[
              MainButton(
                'Review deletions',
                () => context.push('/pending'),
                icon: LucideIcons.trash2,
              ),
              SizedBox(height: tight ? 6 : 10),
            ],
            OutlinedButton(
              onPressed: () => context.go('/clean'),
              child: const Text('Start another session'),
            ),
            TextButton(
              onPressed: () => context.go('/home'),
              child: const Text('Return home'),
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
  const PendingPage({super.key});
  @override
  ConsumerState<PendingPage> createState() => _PendingPageState();
}

class _PendingPageState extends ConsumerState<PendingPage> {
  late Set<String> selected = ref
      .read(siftProvider)
      .pending
      // Marks made before an album was protected need a deliberate choice.
      .where((m) => !ref.read(siftProvider).isProtected(m))
      .map((m) => m.key)
      .toSet();
  List<Media>? operation;
  MediaTotals confirmed = MediaTotals();
  int before = 0;
  int? delta;
  bool done = false;
  // Leaving the grid. Excluded from the selection straight away.
  final restoring = <String>{};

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
    final totals = MediaTotals(items);
    final ok = await confirm(
      context,
      'Delete ${totals.types}?',
      'This removes the selected originals from your gallery. Synced copies may also be affected. This can be permanent. System trash may delay space recovery.',
      'Delete',
      savings: totals.weight,
    );
    if (!ok || !mounted || operation != null) return;
    setState(() {
      operation = items;
      before = s.totalBytes;
      confirmed = MediaTotals();
      delta = null;
      done = false;
    });
    try {
      final before = await freeSpace();
      await s.deleteSelected(
        items.map((m) => m.key).toSet(),
        onConfirmed: (batch) {
          for (final m in batch) {
            confirmed.change(m, 1);
            selected.remove(m.key);
          }
        },
      );
      final after = await freeSpace();
      if (before != null && after != null) delta = after - before;
      if (confirmed.count > 0 && s.flag('haptic', true)) {
        HapticFeedback.lightImpact();
      }
    } finally {
      if (mounted) setState(() => done = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(siftProvider);
    final list = s.pending;
    final staying = list.where((m) => !restoring.contains(m.key)).toList();
    final picked = staying.where((m) => selected.contains(m.key)).toList();
    final all = picked.length == staying.length;
    final count = picked.length;
    final totals = MediaTotals(picked);
    if (operation != null) {
      return PopScope(
        canPop: done,
        child: Scaffold(
          body: SafeArea(
            child: DeletionStatus(
              operation!,
              confirmed,
              done,
              delta,
              () {
                if (confirmed.count == operation!.length &&
                    s.marked.count == 0) {
                  Navigator.pop(context);
                } else {
                  setState(() => operation = null);
                }
              },
              before: before,
              milestone: s.reached,
            ),
          ),
        ),
      );
    }
    return PopScope(
      canPop: !s.deleting,
      child: Scaffold(
        appBar: AppBar(
          leading: backControl(context),
          title: const Text('Review deletions'),
        ),
        body: SafeArea(
          child: list.isEmpty
              ? const Message(
                  'Nothing marked',
                  'Items you swipe away will appear here. Your originals stay in the gallery until you confirm.',
                  icon: LucideIcons.trash2,
                )
              : AbsorbPointer(
                  absorbing: s.deleting,
                  child: Column(
                    children: [
                      Padding(
                        padding: gutter,
                        child: Row(
                          children: [
                            Expanded(
                              child: Roll(
                                count,
                                (n) => '$n selected',
                                style: style(20, 650),
                              ),
                            ),
                            OutlinedButton(
                              onPressed: () => setState(
                                () => selected = all
                                    ? {}
                                    : list.map((m) => m.key).toSet(),
                              ),
                              child: Text(all ? 'Deselect all' : 'Select all'),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: GridView.builder(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 14,
                          ),
                          itemCount: list.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                childAspectRatio: 1.16,
                                mainAxisSpacing: 12,
                                crossAxisSpacing: 12,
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
                              active: selected.contains(m.key),
                              leaving: restoring.contains(m.key),
                              locked: s.isProtected(m),
                              toggle: () => toggle(s, m),
                              restore: () => restore(s, m),
                            );
                          },
                        ),
                      ),
                      if (s.deleting || s.loading)
                        const LinearProgressIndicator(),
                    ],
                  ),
                ),
        ),
        // Outside the body, so snackbars float above the delete button.
        bottomNavigationBar: list.isEmpty
            ? null
            : AbsorbPointer(
                absorbing: s.deleting,
                child: Dock(
                  child: Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Roll(
                              totals.size,
                              (n) => totals.unknown == 0
                                  ? bytes(n)
                                  : totals.size == 0
                                  ? 'Size unknown'
                                  : 'At least ${bytes(n)}',
                              style: style(18, 720),
                            ),
                            Text(
                              'estimated savings',
                              style: style(12, 480, context.ink.muted),
                            ),
                            Text(
                              totals.types,
                              style: style(12, 480, context.ink.muted),
                            ),
                          ],
                        ),
                      ),
                      space,
                      Expanded(
                        flex: 4,
                        child: MainButton(
                          'Delete selected',
                          s.loading || count == 0
                              ? null
                              : () => remove(s, picked),
                          count: count,
                          danger: true,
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

class _PendingTile extends StatelessWidget {
  const _PendingTile(
    this.item, {
    super.key,
    required this.active,
    required this.leaving,
    this.locked = false,
    required this.toggle,
    required this.restore,
  });
  static const exit = Duration(milliseconds: 180);
  final Media item;
  final bool active, leaving, locked;
  final VoidCallback toggle, restore;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final duration = context.still
        ? Duration.zero
        : leaving
        ? exit
        : Motion.filter;
    final curve = leaving ? Curves.easeInCubic : Curves.easeOutCubic;
    return IgnorePointer(
      ignoring: leaving,
      child: AnimatedOpacity(
        opacity: leaving ? 0 : 1,
        duration: duration,
        curve: curve,
        child: AnimatedScale(
          scale: leaving
              ? .7
              : active
              ? 1
              : .96,
          duration: duration,
          curve: curve,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                onTap: () => preview(context, item),
                child: MediaHero(item, child: MediaTile(item, radius: 16)),
              ),
              IgnorePointer(
                child: AnimatedContainer(
                  duration: duration,
                  curve: curve,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: active ? 0 : .3),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: c.coral.withValues(alpha: active ? .9 : 0),
                      width: 2,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                child: IconButton(
                  tooltip: active ? 'Deselect' : 'Select',
                  onPressed: toggle,
                  icon: AnimatedSwitcher(
                    duration: duration,
                    switchInCurve: Curves.easeOutBack,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) =>
                        ScaleTransition(scale: animation, child: child),
                    child: CircleAvatar(
                      key: ValueKey(active),
                      radius: 13,
                      backgroundColor: active ? c.coral : c.scrim,
                      child: Icon(
                        active ? LucideIcons.check : LucideIcons.circle,
                        size: 19,
                        color: active ? c.contrast : c.onMedia.text,
                      ),
                    ),
                  ),
                ),
              ),
              if (locked) const Positioned(top: 8, left: 8, child: LockBadge()),
              Positioned(
                bottom: 0,
                left: 0,
                child: IconButton(
                  tooltip: 'Restore to kept',
                  onPressed: restore,
                  icon: CircleAvatar(
                    radius: 15,
                    backgroundColor: c.scrim,
                    child: Icon(
                      LucideIcons.undo2,
                      color: c.onMedia.text,
                      size: 18,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
