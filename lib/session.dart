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
            child: Meter(r.count / r.keys.length, thickness: 5),
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            gap,
            Semantics(
              liveRegion: true,
              child: Pill(
                '${s.marked.count} marked · ${s.marked.weight} estimated savings',
                danger: true,
              ),
            ),
            Expanded(
              child: Deck(
                cards: [
                  for (final item in next.take(3))
                    MediaTile(item, key: ValueKey(item.key), size: side),
                ],
                caption: '${DateFormat.yMMMd().format(m.date)}  ·  ${m.weight}',
                open: () => preview(context, m),
                reverse: s.flag('reverse'),
                haptics: s.flag('haptic', true),
                undo: s.canUndo(r) ? () => s.undo(r) : null,
                commit: (d) => s.decide({m: d}, round: r, elapsed: elapsed),
              ),
            ),
            if (searching) const LinearProgressIndicator(minHeight: 2),
            Text(
              feedError ??
                  (searching
                      ? 'Finding more matches…'
                      : m.video
                      ? 'Tap to play video'
                      : 'Tap photo to zoom'),
              style: style(13, 480, context.ink.muted),
            ),
            gap,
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
        padding: const EdgeInsets.all(18),
        child: Icon(LucideIcons.circleCheck, size: 44, color: context.ink.lime),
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
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 30, 24, 24),
          children: [
            mark,
            gap,
            Text(
              'All sifted.',
              style: style(36, 730),
              textAlign: TextAlign.center,
            ),
            Text(
              r.label,
              textAlign: TextAlign.center,
              style: style(16, 500, context.ink.muted),
            ),
            gap,
            Text(
              queued.weight,
              textAlign: TextAlign.center,
              style: style(34, 730, context.ink.lime),
            ),
            Text(
              'Estimated savings · ${queued.types} pending',
              textAlign: TextAlign.center,
            ),
            gap,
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          e.key,
                          style: style(15, 500, context.ink.muted),
                        ),
                      ),
                      Text(e.value, style: style(17, 660)),
                    ],
                  ),
                ),
            ]),
            gap,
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
            gap,
            if (s.pending.isNotEmpty)
              MainButton(
                'Review deletions',
                () => context.push('/pending'),
                icon: LucideIcons.trash2,
              ),
            gap,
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
      .map((m) => m.key)
      .toSet();
  List<Media>? operation;
  MediaTotals confirmed = MediaTotals();
  int? delta;
  bool done = false;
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
    final picked = list.where((m) => selected.contains(m.key)).toList();
    final count = picked.length;
    final totals = MediaTotals(picked);
    if (operation != null) {
      return PopScope(
        canPop: done,
        child: Scaffold(
          body: SafeArea(
            child: DeletionStatus(operation!, confirmed, done, delta, () {
              if (confirmed.count == operation!.length && s.marked.count == 0) {
                Navigator.pop(context);
              } else {
                setState(() => operation = null);
              }
            }),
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
                              child: Text(
                                '$count selected',
                                style: style(20, 650),
                              ),
                            ),
                            OutlinedButton(
                              onPressed: () => setState(
                                () => selected = count == list.length
                                    ? {}
                                    : list.map((m) => m.key).toSet(),
                              ),
                              child: Text(
                                count == list.length
                                    ? 'Deselect all'
                                    : 'Select all',
                              ),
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
                          itemBuilder: (context, i) {
                            final m = list[i];
                            final active = selected.contains(m.key);
                            return Stack(
                              fit: StackFit.expand,
                              children: [
                                GestureDetector(
                                  onTap: () => preview(context, m),
                                  child: MediaTile(m, radius: 16),
                                ),
                                Positioned(
                                  top: 0,
                                  right: 0,
                                  child: IconButton(
                                    tooltip: active ? 'Deselect' : 'Select',
                                    onPressed: () => setState(() {
                                      if (!selected.remove(m.key)) {
                                        selected.add(m.key);
                                      }
                                    }),
                                    icon: CircleAvatar(
                                      radius: 13,
                                      backgroundColor: active
                                          ? context.ink.coral
                                          : context.ink.scrim,
                                      child: Icon(
                                        active
                                            ? LucideIcons.check
                                            : LucideIcons.circle,
                                        size: 19,
                                        color: active
                                            ? context.ink.contrast
                                            : context.ink.onMedia.text,
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  bottom: 0,
                                  left: 0,
                                  child: IconButton(
                                    tooltip: 'Restore to kept',
                                    onPressed: () =>
                                        s.decide({m: Decision.keep}),
                                    icon: CircleAvatar(
                                      radius: 15,
                                      backgroundColor: context.ink.scrim,
                                      child: Icon(
                                        LucideIcons.undo2,
                                        color: context.ink.onMedia.text,
                                        size: 18,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      if (s.deleting || s.loading)
                        const LinearProgressIndicator(),

                      Dock(
                        child: Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(totals.weight, style: style(18, 720)),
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
                                'Delete selected ($count)',
                                s.loading || count == 0
                                    ? null
                                    : () => remove(s, picked),
                                danger: true,
                              ),
                            ),
                          ],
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
