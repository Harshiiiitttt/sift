import 'dart:async';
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

Future<void> begin(
  BuildContext context,
  Sift s,
  String label,
  Iterable<Media> items, {
  int? limit,
}) async {
  final previous = s.unfinished.where((r) => r.label == label).firstOrNull;
  if (previous != null) {
    context.push('/session', extra: previous);
    return;
  }
  final r = await s.start(label, items, limit ?? s.limit);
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
  int get elapsed => prior + timer.elapsed.inSeconds;
  @override
  void initState() {
    super.initState();
    life = AppLifecycleListener(onPause: timer.stop, onResume: timer.start);
  }

  @override
  void dispose() {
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
      if (s.loading) {
        return Scaffold(
          appBar: AppBar(title: Text(r.label)),
          body: const LinearProgressIndicator(),
        );
      }
      if (!s.access || s.error != null) {
        return Scaffold(
          appBar: AppBar(),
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
        leading: IconButton(
          tooltip: 'Save and exit',
          icon: const Icon(LucideIcons.chevronLeft),
          onPressed: () => context.pop(),
        ),
        title: Text('${r.count + 1}  /  ${r.keys.length}'),
        actions: [
          IconButton(
            tooltip: 'Review marked items',
            icon: const Icon(LucideIcons.trash2),
            onPressed: () => context.push('/pending'),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: Padding(
            padding: gutter,
            child: LinearProgressIndicator(
              value: r.count / r.keys.length,
              minHeight: 3,
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            gap,
            Expanded(
              child: Deck(
                cards: [
                  for (final item in next.take(3))
                    MediaTile(item, key: ValueKey(item.key), size: side),
                ],
                caption:
                    '${DateFormat.yMMMd().format(m.date)}   ·   ${m.weight}',
                open: () => preview(context, m),
                reverse: s.flag('reverse'),
                haptics: s.flag('haptic', true),
                undo: s.canUndo(r) ? () => s.undo(r) : null,
                commit: (d) => s.decide({m: d}, round: r, elapsed: elapsed),
              ),
            ),
            Text(
              m.video ? 'Tap to play video' : 'Tap photo to zoom',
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
    Widget mark = Icon(
      LucideIcons.circleCheck,
      size: 64,
      color: context.ink.lime,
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
          padding: const EdgeInsets.fromLTRB(24, 56, 24, 24),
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
            const SizedBox(height: 36),
            for (final e in {
              'Reviewed': '${r.count}',
              'Kept': '${r.count - r.marked}',
              'Favourited':
                  '${r.actions.where((a) => a["decision"] == "star").length}',
              'Marked for deletion': '${r.marked}',
              'Estimated savings': bytes(r.savings),
              'Session time': clock(widget.seconds),
            }.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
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
            MainButton(
              'Start another session',
              () => context.go('/clean'),
              icon: LucideIcons.layers,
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
  Future<void> remove(Sift s, int count) async {
    final ok = await confirm(
      context,
      'Delete $count items?',
      'This removes the selected originals from your system gallery. Synced copies may also be affected. This can be permanent.',
      'Delete',
    );
    if (!ok || !mounted) return;
    final removed = await s.deleteSelected(selected);
    if (!mounted) return;
    say(
      context,
      removed == count
          ? 'Deleted $removed items.'
          : removed == 0
          ? 'No deletions confirmed. Check gallery access or try again.'
          : 'Deleted $removed of $count. Review the remaining items.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(siftProvider);
    final list = s.pending;
    final picked = list.where((m) => selected.contains(m.key)).toList();
    final count = picked.length;
    final sum = picked.fold<int>(0, (n, m) => n + m.size);
    return PopScope(
      canPop: !s.deleting,
      child: Scaffold(
        appBar: AppBar(title: const Text('Review deletions')),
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
                            TextButton(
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
                          padding: const EdgeInsets.all(8),
                          itemCount: list.length,
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 175,
                                mainAxisSpacing: 5,
                                crossAxisSpacing: 5,
                              ),
                          itemBuilder: (context, i) {
                            final m = list[i];
                            final active = selected.contains(m.key);
                            return Stack(
                              fit: StackFit.expand,
                              children: [
                                GestureDetector(
                                  onTap: () => preview(context, m),
                                  child: MediaTile(m, radius: 8),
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
                                          : Colors.black54,
                                      child: Icon(
                                        active
                                            ? LucideIcons.check
                                            : LucideIcons.circle,
                                        size: 19,
                                        color: Colors.white,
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
                                    icon: const CircleAvatar(
                                      radius: 15,
                                      backgroundColor: Colors.black54,
                                      child: Icon(
                                        LucideIcons.undo2,
                                        color: Colors.white,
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
                      gap,
                      Text(
                        'Estimated savings  ·  ${bytes(sum)}',
                        style: style(15, 600),
                      ),
                      gap,
                      Padding(
                        padding: gutter,
                        child: MainButton(
                          'Delete selected ($count)',
                          s.loading || count == 0
                              ? null
                              : () => remove(s, count),
                          danger: true,
                        ),
                      ),
                      gap,
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
