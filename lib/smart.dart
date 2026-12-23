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
          final active = e.value
              .where(
                (m) =>
                    s.byKey[m.key]?.scanKey == m.scanKey &&
                    s.states[m.key] != Decision.trash &&
                    (!m.video || s.flag('videos', true)),
              )
              .toList();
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
            title: Text(mode.title, maxLines: 2, style: style(18, 700)),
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
                                              radius: 10,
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
                  Padding(
                    padding: gutter,
                    child: Column(
                      children: [
                        Text(
                          '${chosen.count} selected · ${chosen.weight}',
                          style: style(16, 650),
                        ),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            IconButton(
                              tooltip: 'Clear selection',
                              onPressed: saving
                                  ? null
                                  : () => setState(selection.clear),
                              icon: const Icon(LucideIcons.x),
                            ),
                            TextButton.icon(
                              onPressed: saving || selection.isEmpty
                                  ? null
                                  : () => apply(s, Decision.keep),
                              icon: const Icon(LucideIcons.check),
                              label: const Text('Keep'),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: context.ink.coral,
                              ),
                              onPressed: saving || selection.isEmpty
                                  ? null
                                  : () => apply(s, Decision.trash),
                              icon: const Icon(LucideIcons.trash2),
                              label: const Text('Mark'),
                            ),
                            IconButton(
                              tooltip: 'Review deletions',
                              icon: Badge(
                                label: Text('${s.marked.count}'),
                                child: const Icon(LucideIcons.listChecks),
                              ),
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
      padding: const EdgeInsets.fromLTRB(18, 18, 0, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Exact set ${index + 1} · ${group.length} files',
            style: style(18, 700),
          ),
          Text(
            'Potential savings · ${savings.weight}',
            style: style(15, 600, context.ink.lime),
          ),
          gap,
          SizedBox(
            height: 160 + MediaQuery.textScalerOf(context).scale(115),
            child: ListView.builder(
              key: PageStorageKey(groupId),
              scrollDirection: Axis.horizontal,
              itemCount: group.length,
              itemBuilder: (context, j) {
                final m = group[j], picked = selection.contains(m.key);
                return SizedBox(
                  width: 178,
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
                        Text(
                          m == best
                              ? 'Suggested keeper'
                              : s.states[m.key] == Decision.keep
                              ? 'Kept'
                              : 'Copy',
                          style: style(
                            13,
                            600,
                            m == best ? context.ink.lime : context.ink.muted,
                          ),
                        ),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: saving
                                  ? null
                                  : () => setState(() {
                                      if (!selection.remove(m.key)) {
                                        selection.add(m.key);
                                      }
                                    }),
                              icon: Icon(
                                picked
                                    ? LucideIcons.circleCheck
                                    : LucideIcons.circle,
                              ),
                              label: Text(picked ? 'Selected' : 'Select'),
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
          Wrap(
            children: [
              TextButton(
                onPressed: saving
                    ? null
                    : () => setState(() {
                        for (final m in group) {
                          selection.remove(m.key);
                          if (m != best && rank(m) == 0) selection.add(m.key);
                        }
                      }),
                child: const Text('Select extra copies'),
              ),
              TextButton(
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
                child: const Text('Toggle set'),
              ),
            ],
          ),
          const Divider(),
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
                          child: Column(
                            children: [
                              GestureDetector(
                                onTap: () => preview(c, pair[i]),
                                child: AspectRatio(
                                  aspectRatio: .74,
                                  child: MediaTile(
                                    pair[i],
                                    size: 740,
                                    radius: 16,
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
                              if (s.favourites.contains(pair[i].key))
                                Icon(LucideIcons.heart, color: c.ink.gold),
                              gap,
                              MainButton(
                                'Keep this',
                                () => Navigator.pop(c, i),
                              ),
                            ],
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
