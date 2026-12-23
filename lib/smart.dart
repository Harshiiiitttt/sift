import 'package:intl/intl.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'discovery.dart';
import 'totals.dart';
export 'discovery.dart' show SmartMode;
import 'design.dart';
import 'gallery.dart';
import 'media.dart';
import 'session.dart';
import 'store.dart';

// Keep category counts in sync with the media shown in each review.
Iterable<Media> visibleMatches(Sift s, Iterable<Media> items) => items.where(
  (m) =>
      s.byKey[m.key]?.scanKey == m.scanKey &&
      s.states[m.key] != Decision.trash &&
      !s.isProtected(m) &&
      (!m.video || s.flag('videos', true)),
);

class SmartPage extends ConsumerStatefulWidget {
  const SmartPage(this.mode, {super.key});
  final SmartMode mode;
  @override
  ConsumerState<SmartPage> createState() => _SmartPageState();
}

class _SmartPageState extends ConsumerState<SmartPage> {
  late final Discovery scan;
  SmartMode get mode => widget.mode;
  final selection = <String>{};
  bool saving = false;
  @override
  void initState() {
    super.initState();
    scan = ref.read(siftProvider).discovery;
    scan.watch(this, mode);
  }

  @override
  void dispose() {
    scan.leave(this);
    super.dispose();
  }

  Future<void> apply(Sift s, Decision decision) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      final chosen = selection.map((key) => s.byKey[key]).whereType<Media>();
      await s.decide({for (final m in chosen) m: decision});
      selection.clear();
    } catch (_) {
      if (mounted) say(context, 'Could not save your choices.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(siftProvider);
    final exact = mode == SmartMode.duplicates;
    final paired = exact || mode == SmartMode.similar;
    return ListenableBuilder(
      listenable: scan,
      builder: (context, _) {
        final busy = scan.busy(mode);
        final groups = <String, List<Media>>{};
        for (final e in scan.groups[mode]!.entries) {
          if (paired && e.value.length < 2) continue;
          final active = visibleMatches(s, e.value).toList();
          if (active.length >= (paired ? 2 : 1)) groups[e.key] = active;
        }
        final labels = groups.keys.toList();
        if (selection.isNotEmpty) {
          final visible = groups.values
              .expand((e) => e)
              .map((m) => m.key)
              .toSet();
          selection.removeWhere((k) => !visible.contains(k));
        }
        final chosen = MediaTotals(
          selection.map((k) => s.byKey[k]).whereType<Media>(),
        );
        final failed = scan.failed(mode);
        final extras = exact
            ? [for (final g in groups.values) ...extraCopies(s, g)]
            : const <Media>[];
        return Scaffold(
          appBar: AppBar(
            leading: backControl(context),
            title: Text(
              exact
                  ? 'Duplicates'
                  : mode == SmartMode.similar
                  ? 'Similar'
                  : mode.title,
              maxLines: 2,
              style: style(18, 700),
            ),
          ),
          // Outside the body, so snackbars float above these buttons.
          bottomNavigationBar:
              exact && (groups.isNotEmpty || s.marked.count > 0)
              ? dock(s, chosen, extras)
              : null,
          body: SafeArea(
            child: Column(
              children: [
                if (busy) const LinearProgressIndicator(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Text(
                    scan.error ??
                        [
                          if (busy) 'Scanning on this device…',
                          if (failed > 0) '$failed unavailable',
                          if (exact)
                            'Identical file contents. Tap a photo to preview.',
                          if (mode == SmartMode.similar)
                            'Visual matches may differ. Compare before deciding.',
                        ].join('  '),
                    textAlign: TextAlign.center,
                    style: style(14, 500, context.ink.muted),
                  ),
                ),
                Expanded(
                  child: groups.isEmpty
                      ? (busy
                            ? const Align(
                                alignment: Alignment.topCenter,
                                child: Padding(
                                  padding: EdgeInsets.all(20),
                                  child: Text(
                                    'Matches will appear here as they’re found.',
                                  ),
                                ),
                              )
                            : const Message(
                                'No matches',
                                'No more suggestions in the accessible gallery.',
                                icon: LucideIcons.check,
                              ))
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 16),
                          itemCount: labels.length,
                          itemBuilder: (context, i) {
                            final label = labels[i], items = groups[label]!;
                            if (exact) return duplicates(s, items, i, label);
                            final name = paired
                                ? 'Similar set ${i + 1}'
                                : label;
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Heading(
                                  '$name · ${items.length}',
                                  action: paired ? 'Compare' : 'Sift',
                                  onTap: () => paired
                                      ? battle(context, s, items)
                                      : begin(
                                          context,
                                          s,
                                          label,
                                          items,
                                          feed: label,
                                        ),
                                ),
                                SizedBox(
                                  height: 136,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    padding: gutter,
                                    itemCount: items.length,
                                    separatorBuilder: (_, i) =>
                                        const SizedBox(width: 6),
                                    itemBuilder: (context, j) =>
                                        GestureDetector(
                                          onTap: () =>
                                              preview(context, items[j]),
                                          child: SizedBox(
                                            width: 108,
                                            child: MediaHero(
                                              items[j],
                                              child: MediaTile(
                                                items[j],
                                                radius: 14,
                                              ),
                                            ),
                                          ),
                                        ),
                                  ),
                                ),
                                Padding(
                                  padding: gutter,
                                  child: Text(
                                    '${s.reviewedIn(items)} reviewed',
                                    style: style(13, 500, context.ink.muted),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // Prefer a favourite or explicitly kept original, then the oldest copy.
  int rank(Sift s, Media m) => s.favourites.contains(m.key)
      ? 2
      : s.states[m.key] == Decision.keep
      ? 1
      : 0;
  Media original(Sift s, List<Media> group) => group.reduce((a, b) {
    final x = rank(s, a), y = rank(s, b);
    return y > x || y == x && b.date.isBefore(a.date) ? b : a;
  });
  // Copies safe to suggest. Favourites and earlier keeps are never included.
  List<Media> extraCopies(Sift s, List<Media> group) {
    final best = original(s, group);
    return [
      for (final m in group)
        if (m != best && rank(s, m) == 0) m,
    ];
  }

  Future<void> markExtras(Sift s, List<Media> extras) async {
    if (saving || extras.isEmpty) return;
    setState(() => saving = true);
    try {
      await s.decide({for (final m in extras) m: Decision.trash});
      selection.removeAll(extras.map((m) => m.key));
      if (mounted) {
        say(
          context,
          'Marked ${extras.length} for review. Nothing is deleted yet.',
        );
      }
    } catch (_) {
      if (mounted) say(context, 'Could not save your choices.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void review() => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => const PendingPage()),
  );

  Widget dock(Sift s, MediaTotals chosen, List<Media> extras) {
    final picked = selection.isNotEmpty;
    final muted = style(14, 520, context.ink.muted);
    return Dock(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: picked
                    ? Text(
                        '${chosen.count} selected · ${chosen.weight}',
                        style: muted,
                      )
                    : Text(
                        extras.isEmpty
                            ? 'No extra copies left'
                            : '${tallyCopies(extras.length)} · ${MediaTotals(extras).weight}',
                        style: muted,
                      ),
              ),
              if (picked)
                TextButton(
                  onPressed: saving ? null : () => setState(selection.clear),
                  child: const Text('Clear'),
                ),
              if (s.marked.count > 0)
                TextButton(
                  onPressed: review,
                  child: Text('Review marked (${s.marked.count})'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (picked)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 54),
                    ),
                    onPressed: saving ? null : () => apply(s, Decision.keep),
                    child: const Text('Keep'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: MainButton(
                    'Mark',
                    saving ? null : () => apply(s, Decision.trash),
                    danger: true,
                  ),
                ),
              ],
            )
          else
            MainButton(
              'Mark all extra copies',
              saving || extras.isEmpty ? null : () => markExtras(s, extras),
              icon: LucideIcons.copyCheck,
            ),
        ],
      ),
    );
  }

  static String tallyCopies(int n) => '$n extra cop${n == 1 ? "y" : "ies"}';

  Widget duplicates(Sift s, List<Media> group, int index, String groupId) {
    final best = original(s, group);
    final extras = extraCopies(s, group);
    final savings = MediaTotals(group.where((m) => m != best));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Set ${index + 1} · ${group.length} identical',
                    style: style(16, 650),
                  ),
                ),
                Pill(savings.weight, lime: true),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 124 + MediaQuery.textScalerOf(context).scale(16),
              child: ListView.separated(
                key: PageStorageKey(groupId),
                scrollDirection: Axis.horizontal,
                itemCount: group.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => copy(s, group[i], group[i] == best),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: context.ink.dangerText,
                        backgroundColor: context.ink.blush,
                        disabledBackgroundColor: context.ink.soft,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        minimumSize: const Size(48, 40),
                      ),
                      onPressed: saving || extras.isEmpty
                          ? null
                          : () => markExtras(s, extras),
                      icon: const Icon(LucideIcons.trash2, size: 16),
                      label: Text(
                        extras.isEmpty
                            ? 'No extras'
                            : 'Mark ${extras.length} extra${extras.length == 1 ? "" : "s"}',
                      ),
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: context.ink.muted,
                  ),
                  onPressed: saving
                      ? null
                      : () => setState(() {
                          final keys = group.map((m) => m.key);
                          if (keys.every(selection.contains)) {
                            selection.removeAll(keys);
                          } else {
                            selection.addAll(keys);
                          }
                        }),
                  child: const Text('Toggle all'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void pick(Media m) => setState(() {
    if (!selection.remove(m.key)) selection.add(m.key);
  });

  Widget copy(Sift s, Media m, bool best) {
    final c = context.ink;
    final picked = selection.contains(m.key);
    final (label, fill, ink) = picked
        ? ('Selected', c.coral, c.contrast)
        : best
        ? ('Original', c.lime, c.contrast)
        : (rank(s, m) > 0 ? 'Kept' : 'Copy', c.scrim, c.onMedia.text);
    return SizedBox(
      width: 118,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox.square(
            dimension: 118,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Semantics(
                  button: true,
                  label: 'Preview ${m.title}',
                  child: GestureDetector(
                    onTap: () => preview(context, m),
                    child: MediaHero(m, child: MediaTile(m, radius: 14)),
                  ),
                ),
                IgnorePointer(
                  child: AnimatedContainer(
                    duration: context.time(Motion.filter),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        width: 2,
                        color: c.coral.withValues(alpha: picked ? 1 : 0),
                      ),
                    ),
                  ),
                ),
                if (s.favourites.contains(m.key))
                  Positioned(
                    right: 7,
                    bottom: 7,
                    child: Icon(
                      Icons.favorite,
                      size: 17,
                      color: c.onMedia.gold,
                      semanticLabel: 'Favourite',
                    ),
                  ),
                Positioned(
                  top: 0,
                  left: 0,
                  child: Semantics(
                    button: true,
                    selected: picked,
                    label: '$label, ${m.title}',
                    excludeSemantics: true,
                    onTap: saving ? null : () => pick(m),
                    child: GestureDetector(
                      key: ValueKey('pick-${m.key}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: saving ? null : () => pick(m),
                      child: SizedBox(
                        height: 48,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(7, 7, 14, 0),
                          child: Align(
                            alignment: Alignment.topLeft,
                            widthFactor: 1,
                            child: AnimatedContainer(
                              duration: context.time(Motion.badge),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: fill,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (!best || picked) ...[
                                    Icon(
                                      picked
                                          ? LucideIcons.check
                                          : LucideIcons.circle,
                                      size: 12,
                                      color: ink,
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                  Text(label, style: style(11, 680, ink)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.topLeft,
              child: Text(
                '${m.weight} · ${DateFormat.yMd().format(m.date)}',
                style: style(12, 480, c.muted),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> battle(BuildContext context, Sift s, List<Media> group) async {
    var winner = group.first;
    for (final challenger in group.skip(1)) {
      if (!context.mounted) return;
      final pair = [winner, challenger];
      final choice = await showModalBottomSheet<int>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        sheetAnimationStyle: context.transition,
        builder: (c) => SafeArea(
          child: SingleChildScrollView(
            padding: gutter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Which one stays?', style: style(24, 720)),
                gap,
                Text(
                  'Tap a photo to zoom. Choosing one marks the other for deletion review.',
                  textAlign: TextAlign.center,
                  style: style(14, 450, c.ink.muted),
                ),
                gap,
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (int i = 0; i < 2; i++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Panel(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                GestureDetector(
                                  onTap: () => preview(c, pair[i], size: 740),
                                  child: AspectRatio(
                                    aspectRatio: .8,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        MediaTile(
                                          pair[i],
                                          size: 740,
                                          radius: 14,
                                        ),
                                        if (s.favourites.contains(pair[i].key))
                                          Positioned(
                                            right: 6,
                                            top: 6,
                                            child: CircleAvatar(
                                              radius: 15,
                                              backgroundColor: c.ink.scrim,
                                              child: Icon(
                                                Icons.favorite,
                                                size: 18,
                                                color: c.ink.onMedia.gold,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                gap,
                                Text(
                                  pair[i].title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  pair[i].weight,
                                  style: style(13, 500, c.ink.muted),
                                ),
                                gap,
                                MainButton(
                                  'Keep this',
                                  () => Navigator.pop(c, i),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                gap,
                TextButton(
                  onPressed: () => Navigator.pop(c, 2),
                  child: const Text('Keep both'),
                ),
                gap,
              ],
            ),
          ),
        ),
      );
      if (choice == null) return;
      Decision keep(Media m) => Decision.keep;
      await s.decide({
        for (int i = 0; i < 2; i++)
          pair[i]: choice == 2 || choice == i ? keep(pair[i]) : Decision.trash,
      });
      if (choice == 1) winner = challenger;
    }
  }
}
