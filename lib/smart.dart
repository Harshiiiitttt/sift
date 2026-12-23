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
          body: SafeArea(
            child: Column(
              children: [
                if (busy) const LinearProgressIndicator(),
                Padding(
                  padding: gutter,
                  child: Text(
                    scan.error ??
                        [
                          if (busy) 'Scanning on this device…',
                          if (failed > 0) '$failed unavailable',
                          if (exact)
                            'Identical file contents. Tap a file to preview.',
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
                                            child: MediaTile(
                                              items[j],
                                              radius: 14,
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
                if (exact)
                  Dock(
                    child: Column(
                      children: [
                        Text(
                          '${chosen.count} selected · ${chosen.weight}',
                          style: style(15, 520, context.ink.muted),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            RoundButton(
                              tooltip: 'Clear selection',
                              onPressed: saving
                                  ? null
                                  : () => setState(selection.clear),
                              icon: const Icon(LucideIcons.x),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: saving || selection.isEmpty
                                    ? null
                                    : () => apply(s, Decision.keep),
                                child: const Text('Keep'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: MainButton(
                                'Mark',
                                saving || selection.isEmpty
                                    ? null
                                    : () => apply(s, Decision.trash),
                                danger: true,
                              ),
                            ),
                            const SizedBox(width: 6),
                            RoundButton(
                              tooltip: 'Review deletions',
                              count: s.marked.count,
                              icon: const Icon(LucideIcons.listChecks),
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const PendingPage(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget duplicates(Sift s, List<Media> group, int index, String groupId) {
    // Prefer a favourite or explicitly kept original, then the oldest copy.
    int rank(Media m) => s.favourites.contains(m.key)
        ? 2
        : s.states[m.key] == Decision.keep
        ? 1
        : 0;
    final best = group.reduce(
      (a, b) =>
          rank(b) > rank(a) || rank(b) == rank(a) && b.date.isBefore(a.date)
          ? b
          : a,
    );
    final savings = MediaTotals(group.where((m) => m != best));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(
                  'Exact set ${index + 1} · ${group.length} files',
                  style: style(16, 670),
                ),
                Pill('${savings.weight} savings', lime: true),
              ],
            ),
            gap,
            SizedBox(
              height: 214 + MediaQuery.textScalerOf(context).scale(61),
              child: ListView.builder(
                key: PageStorageKey(groupId),
                scrollDirection: Axis.horizontal,
                itemCount: group.length,
                itemBuilder: (context, j) {
                  final m = group[j], picked = selection.contains(m.key);
                  return SizedBox(
                    width: ((MediaQuery.sizeOf(context).width - 64) / 2).clamp(
                      128.0,
                      178.0,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            height: 140,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Semantics(
                                  button: true,
                                  label: 'Preview ${m.title}',
                                  child: GestureDetector(
                                    onTap: () => preview(context, m),
                                    child: MediaTile(m, radius: 12),
                                  ),
                                ),
                                Positioned(
                                  top: 0,
                                  right: 0,
                                  child: FavouriteButton(m),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            m.title,
                            style: style(14, 600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${m.weight} · ${DateFormat.yMd().format(m.date)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style(13),
                          ),
                          Text(
                            '${m.asset.width} × ${m.asset.height}${m.video ? " · ${clock(m.asset.duration)}" : ""}',
                            style: style(13),
                            maxLines: 1,
                          ),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Semantics(
                                button: true,
                                selected: picked,
                                child: InkWell(
                                  customBorder: const StadiumBorder(),
                                  onTap: saving
                                      ? null
                                      : () => setState(() {
                                          if (!selection.remove(m.key)) {
                                            selection.add(m.key);
                                          }
                                        }),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minHeight: 48,
                                    ),
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Pill(
                                          picked
                                              ? 'Selected'
                                              : m == best
                                              ? 'Suggested keeper'
                                              : s.states[m.key] == Decision.keep
                                              ? 'Kept'
                                              : 'Select',
                                          icon: picked
                                              ? LucideIcons.circleCheck
                                              : LucideIcons.circle,
                                          danger: picked,
                                          lime: m == best && !picked,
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
                  );
                },
              ),
            ),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: OutlinedButton(
                    onPressed: saving
                        ? null
                        : () => setState(() {
                            for (final m in group) {
                              selection.remove(m.key);
                              if (m != best && rank(m) == 0) {
                                selection.add(m.key);
                              }
                            }
                          }),
                    child: const Text(
                      'Select extra copies',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: OutlinedButton(
                    onPressed: saving
                        ? null
                        : () => setState(() {
                            final all = group.every(
                              (m) => selection.contains(m.key),
                            );
                            for (final m in group) {
                              if (all) {
                                selection.remove(m.key);
                              } else {
                                selection.add(m.key);
                              }
                            }
                          }),
                    child: const Text(
                      'Toggle set',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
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
                                  onTap: () => preview(c, pair[i]),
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
