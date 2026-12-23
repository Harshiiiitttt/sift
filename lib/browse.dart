import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:photo_manager/photo_manager.dart';
import 'design.dart';
import 'gallery.dart';
import 'media.dart';
import 'session.dart';
import 'smart.dart';
import 'discovery.dart' show largeFeed;
import 'store.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = TickerMode.of(context)
        ? ref.watch(siftProvider)
        : ref.read(siftProvider);
    final colors = context.ink;
    final videos = s.videos;
    final r = s.unfinished.firstOrNull;
    final pending = s.pending;
    final covers = (r == null ? s.media : s.upcoming(r)).take(3).toList();
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: s.refresh,
        child: ListView(
          key: const PageStorageKey('home'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 22),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 12, 4),
              child: Row(
                children: [
                  const Mark(size: 38),
                  const SizedBox(width: 7),
                  Text('Sift', style: style(30, 760)),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Statistics',
                    onPressed: () => context.push('/stats'),
                    icon: const Icon(LucideIcons.chartNoAxesColumn),
                  ),
                  IconButton(
                    tooltip: 'Pending deletions',
                    onPressed: () => context.push('/pending'),
                    icon: Badge(
                      isLabelVisible: pending.isNotEmpty,
                      label: Text('${pending.length}'),
                      backgroundColor: colors.coral,
                      textColor: colors.contrast,
                      child: const Icon(LucideIcons.trash2),
                    ),
                  ),
                ],
              ),
            ),
            if (s.loading) const LinearProgressIndicator(),
            if (s.permission == PermissionState.limited)
              ListTile(
                title: const Text('Limited gallery access'),
                trailing: TextButton(
                  onPressed: () async {
                    await PhotoManager.presentLimited(type: RequestType.common);
                    await s.refresh();
                  },
                  child: const Text('Manage'),
                ),
              ),
            if (s.media.isEmpty && !s.loading && s.permission != null)
              const Message(
                'No media found',
                'Add photos or videos to your gallery or change your selection in Settings.',
              ),
            Padding(
              padding: gutter,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  gap,
                  Text(
                    s.loading && s.media.isEmpty
                        ? '…'
                        : '${bytes(s.totalBytes)}${s.unknownSizes > 0 || s.loading ? "+" : ""}',
                    style: style(43, 690),
                  ),
                  Text(
                    s.loading && s.media.isEmpty
                        ? 'Opening gallery…'
                        : '${s.media.length - videos} photos   ·   $videos videos${s.loading
                              ? "   ·   Updating"
                              : s.unknownSizes > 0
                              ? "   ·   Some sizes unknown"
                              : ""}',
                    style: style(14, 480, colors.muted),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r == null ? 'Daily goal' : 'Continue sifting',
                              style: style(20, 680),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              r?.label ??
                                  '${s.today} of ${s.goal} reviewed today',
                              style: style(14, 500, colors.muted),
                            ),
                            gap,
                            LinearProgressIndicator(
                              value: r == null
                                  ? math.min(1, s.today / s.goal)
                                  : r.count / r.keys.length,
                            ),
                            if (r != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                '${r.count} of ${r.keys.length}  ·  Today ${s.today}/${s.goal}',
                                style: style(12, 500, colors.muted),
                              ),
                            ],
                          ],
                        ),
                      ),
                      space,
                      if (covers.isNotEmpty)
                        SizedBox(
                          width: 120,
                          height: 124,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              for (int i = covers.length - 1; i >= 0; i--)
                                Transform.translate(
                                  offset: Offset(12.0 * i - 9, 0),
                                  child: Transform.rotate(
                                    angle: i * .16 - .1,
                                    child: Container(
                                      width: 81,
                                      height: 108,
                                      padding: const EdgeInsets.all(2),
                                      decoration: BoxDecoration(
                                        color: colors.bg,
                                        borderRadius: BorderRadius.circular(15),
                                      ),
                                      child: MediaTile(
                                        covers[i],
                                        radius: 13,
                                        duration: false,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  gap,
                  MainButton(
                    r != null ? 'Resume session' : 'Start sifting',
                    s.media.isEmpty
                        ? null
                        : () => r != null
                              ? context.push('/session', extra: r)
                              : begin(context, s, 'Recent', s.media),
                    icon: LucideIcons.layers,
                  ),
                  gap,
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    children: [
                      Text(
                        '${s.photos} photos reviewed',
                        style: style(13, 500, colors.muted),
                      ),
                      Text(
                        '${bytes(s.recovered)} deleted',
                        style: style(13, 500, colors.muted),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (pending.isNotEmpty)
              ListTile(
                onTap: () => context.push('/pending'),
                leading: Icon(LucideIcons.trash2, color: colors.coral),
                title: Text('${s.marked.types} marked'),
                subtitle: Text(
                  '${s.marked.weight} estimated savings',
                  style: style(15, 650, colors.lime),
                ),
                trailing: const Icon(LucideIcons.chevronRight),
              ),
            Heading(
              'Quick clean',
              action: 'All modes',
              onTap: () => context.go('/clean'),
            ),
            Padding(
              padding: gutter,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final e in [
                    (LucideIcons.shuffle, 'Random', null),
                    (
                      LucideIcons.scanLine,
                      'Screenshots',
                      SmartMode.screenshots,
                    ),
                    (LucideIcons.copy, 'Duplicates', SmartMode.duplicates),
                  ])
                    Expanded(
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: colors.text,
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                        child: Column(
                          children: [
                            Icon(e.$1, size: 23),
                            const SizedBox(height: 8),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(e.$2, style: style(13, 540)),
                            ),
                          ],
                        ),
                        onPressed: () => e.$3 == null
                            ? begin(
                                context,
                                s,
                                'Random',
                                s.media.toList()..shuffle(),
                              )
                            : context.push('/smart', extra: e.$3),
                      ),
                    ),
                ],
              ),
            ),
            Heading(
              'By month',
              action: 'See all',
              onTap: () => context.push('/months'),
            ),
            for (final group in s.months.values.take(4)) GroupTile(group, s),
          ],
        ),
      ),
    );
  }
}

class GroupTile extends StatelessWidget {
  const GroupTile(
    this.items,
    this.s, {
    super.key,
    this.title,
    this.onTap,
    this.limit,
  });
  final List<Media> items;
  final Sift s;
  final String? title;
  final VoidCallback? onTap;
  final int? limit;
  @override
  Widget build(BuildContext context) {
    final name = title ?? DateFormat.yMMMM().format(items.first.date);
    final n = s.reviewedIn(items);
    final resume = s.unfinished.any((r) => r.label == name);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      leading: SizedBox.square(
        dimension: 56,
        child: items.isEmpty
            ? Icon(LucideIcons.images, color: context.ink.muted)
            : MediaTile(items.first, radius: 11, duration: false),
      ),
      title: Text(name, style: style(16, 630)),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          '${resume ? "Resume  ·  " : ""}$n / ${items.length} reviewed',
        ),
      ),
      trailing: SizedBox.square(
        dimension: 28,
        child: n == items.length && n > 0
            ? Icon(LucideIcons.circleCheck, color: context.ink.lime)
            : CircularProgressIndicator(
                value: items.isEmpty ? 0 : n / items.length,
                strokeWidth: 3,
                backgroundColor: context.ink.line,
              ),
      ),
      onTap: onTap ?? () => begin(context, s, name, items, limit: limit),
    );
  }
}

class CleanPage extends ConsumerWidget {
  const CleanPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = TickerMode.of(context)
        ? ref.watch(siftProvider)
        : ref.read(siftProvider);
    final photos = s.images;
    final large = s.large;
    return SafeArea(
      bottom: false,
      child: ListView(
        key: const PageStorageKey('clean'),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
            child: Row(
              children: [
                Expanded(child: Text('Clean', style: style(32, 730))),
                IconButton(
                  tooltip: 'Pending deletions',
                  onPressed: () => context.push('/pending'),
                  icon: const Icon(LucideIcons.trash2),
                ),
              ],
            ),
          ),
          Padding(
            padding: gutter,
            child: Text(
              'Session size',
              style: style(14, 550, context.ink.muted),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: gutter,
            child: Row(
              children: [
                for (final n in sizes.keys)
                  Padding(
                    padding: const EdgeInsets.only(right: 7),
                    child: ChoiceChip(
                      showCheckmark: false,
                      shape: const StadiumBorder(),
                      selected: s.limit == n,
                      selectedColor: context.ink.lime,
                      label: Text(
                        n == 0 ? 'All' : '$n',
                        style: style(
                          14,
                          650,
                          s.limit == n
                              ? context.ink.contrast
                              : context.ink.text,
                        ),
                      ),
                      onSelected: (_) => s.set('limit', n),
                    ),
                  ),
              ],
            ),
          ),
          if (s.unfinished.isNotEmpty) ...[
            const Heading('In progress'),
            for (final r in s.unfinished)
              ListTile(
                leading: const Icon(LucideIcons.play),
                title: Text(r.label),
                subtitle: Text('${r.count} of ${r.keys.length}'),
                onTap: () => context.push('/session', extra: r),
              ),
          ],
          const Heading('Browse by date'),
          for (final e in [
            (false, 'Monthly cleanup', LucideIcons.calendarDays),
            (true, 'Yearly cleanup', LucideIcons.calendarRange),
          ])
            ListTile(
              leading: Icon(e.$3),
              title: Text(e.$2),
              trailing: const Icon(LucideIcons.chevronRight),
              onTap: () => context.push('/months', extra: e.$1),
            ),
          GroupTile(photos, s, title: 'Recent photos'),
          GroupTile(
            photos,
            s,
            title: 'Random photos',
            onTap: () =>
                begin(context, s, 'Random photos', photos.toList()..shuffle()),
          ),
          GroupTile(s.memories, s, title: 'Forgotten memories'),
          const Heading('Smart clean'),
          GroupTile(
            large,
            s,
            title: largeFeed,
            onTap: () => begin(context, s, largeFeed, large, feed: largeFeed),
          ),
          for (final mode in SmartMode.values)
            ListTile(
              leading: Icon(mode.icon),
              title: Text(mode.title),
              subtitle: Text(mode.hint),
              trailing: const Icon(LucideIcons.chevronRight),
              onTap: () => context.push('/smart', extra: mode),
            ),
        ],
      ),
    );
  }
}

class MonthsPage extends ConsumerStatefulWidget {
  const MonthsPage({super.key, required this.yearly});
  final bool yearly;
  @override
  ConsumerState<MonthsPage> createState() => _MonthsPageState();
}

class _MonthsPageState extends ConsumerState<MonthsPage> {
  bool oldest = false;
  int filter = 0;
  @override
  Widget build(BuildContext context) {
    final s = ref.watch(siftProvider);
    final groups = <String, List<Media>>{};
    for (final e in s.months.entries) {
      (groups[widget.yearly ? e.key.substring(0, 4) : e.key] ??= []).addAll(
        e.value,
      );
    }
    final keys = groups.keys.where((k) {
      final items = groups[k]!;
      return filter == 0 ||
          (s.reviewedIn(items) == items.length) == (filter == 2);
    }).toList()..sort((a, b) => oldest ? a.compareTo(b) : b.compareTo(a));
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.yearly ? 'Years' : 'Months'),
        actions: [
          IconButton(
            tooltip: oldest ? 'Newest first' : 'Oldest first',
            icon: Icon(oldest ? LucideIcons.arrowUp : LucideIcons.arrowDown),
            onPressed: () => setState(() => oldest = !oldest),
          ),
          IconButton(
            tooltip: 'Filter progress',
            icon: Icon(
              LucideIcons.listFilter,
              color: filter == 0 ? null : context.ink.lime,
            ),
            onPressed: () async {
              final result = await choose(context, 'Progress', {
                0: 'All',
                1: 'Unfinished',
                2: 'Complete',
              }, current: filter);
              if (result != null && mounted) setState(() => filter = result);
            },
          ),
        ],
      ),
      body: SafeArea(
        child: keys.isEmpty
            ? const Message('No matches', 'Try changing the filter.')
            : ListView.builder(
                itemCount: keys.length,
                itemBuilder: (context, i) {
                  final k = keys[i];
                  final year = k.substring(0, 4);
                  return Column(
                    children: [
                      if (!widget.yearly &&
                          (i == 0 || !keys[i - 1].startsWith(year)))
                        Heading(year),
                      GroupTile(
                        groups[k]!,
                        s,
                        title: widget.yearly ? year : null,
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}

class StatsPage extends ConsumerWidget {
  const StatsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(siftProvider);
    final now = DateTime.now();
    final monthly = <DateTime, int>{};
    for (int i = 5; i >= 0; i--) {
      final date = DateTime(now.year, now.month - i);
      final prefix = DateFormat('yyyy-MM').format(date);
      monthly[date] = s.activity.entries
          .where((e) => e.key.startsWith(prefix))
          .fold(0, (n, e) => n + e.value);
    }
    final peak = monthly.values.fold(1, math.max);
    return Scaffold(
      appBar: AppBar(title: const Text('Statistics')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            Padding(
              padding: gutter,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    bytes(s.recovered),
                    style: style(40, 710, context.ink.lime),
                  ),
                  Text(
                    'Size of ${s.deleted} confirmed deletions. Space may remain in system trash.',
                    style: style(15, 550),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Based on original file sizes. System trash or shared copies may delay free space.',
                    style: style(12, 450, context.ink.muted),
                  ),
                  gap,
                  Text(
                    '${s.marked.weight} estimated savings pending',
                    style: style(14, 550, context.ink.coral),
                  ),
                  const SizedBox(height: 26),
                  Text(
                    '${s.reviews.length} media reviewed',
                    style: style(20, 660),
                  ),
                  gap,
                  LinearProgressIndicator(
                    value: s.media.isEmpty ? 0 : s.reviewed / s.media.length,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${s.reviewed} of ${s.media.length} in the current gallery',
                    style: style(14, 450, context.ink.muted),
                  ),
                ],
              ),
            ),
            const Heading('Reviewed by month'),
            gap,
            Padding(
              padding: gutter,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final e in monthly.entries)
                    Expanded(
                      child: Column(
                        children: [
                          FittedBox(
                            child: Text('${e.value}', style: style(12, 600)),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            height: 3 + 92 * e.value / peak,
                            width: 24,
                            decoration: BoxDecoration(
                              color: e.value == 0
                                  ? context.ink.line
                                  : context.ink.lime,
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            DateFormat.MMM().format(e.key),
                            style: style(12, 500, context.ink.muted),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const Heading('Previous sessions'),
            if (s.rounds.isEmpty)
              const Padding(
                padding: gutter,
                child: Text('Your first session will appear here.'),
              ),
            for (final r in s.rounds)
              ListTile(
                title: Text(r.label),
                subtitle: Text(
                  '${DateFormat.yMMMd().format(DateTime.fromMillisecondsSinceEpoch(r.started))}  ·  ${r.count} reviewed',
                ),
                trailing: Text(clock(r.elapsed)),
              ),
          ],
        ),
      ),
    );
  }
}
