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
import 'history.dart';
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
    final pending = s.marked;
    final covers = (r == null ? s.media : s.upcoming(r)).take(3).toList();
    // Offstage tabs can resume before Flutter's inherited text colors settle.
    return Material(
      color: colors.bg,
      animationDuration: Duration.zero,
      textStyle: style(14, 500, colors.text),
      child: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: s.refresh,
          child: ListView(
            key: const PageStorageKey('home'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.only(bottom: context.navClearance),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 16, 12),
                child: Row(
                  children: [
                    const Mark(size: 38),
                    const SizedBox(width: 7),
                    Text('Sift', style: style(30, 760, colors.text)),
                    const Spacer(),
                    RoundButton(
                      tooltip: 'Statistics',
                      onPressed: () => context.push('/stats'),
                      icon: const Icon(LucideIcons.chartColumn),
                    ),
                    _PendingButton(s),
                  ],
                ),
              ),
              if (s.loading) const LinearProgressIndicator(),
              if (s.permission == PermissionState.limited)
                ListTile(
                  title: Text(
                    'Limited gallery access',
                    style: style(15, 550, colors.text),
                  ),
                  trailing: TextButton(
                    onPressed: () async {
                      await PhotoManager.presentLimited(
                        type: RequestType.common,
                      );
                      await s.refresh();
                    },
                    child: Text('Manage', style: style(14, 600, colors.lime)),
                  ),
                ),
              if (s.media.isEmpty && !s.loading && s.permission != null)
                const Message(
                  'No media found',
                  'Add photos or videos to your gallery or change your selection in Settings.',
                ),

              Padding(
                padding: gutter,
                child: Panel(
                  radius: 28,
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Roll(
                                    s.totalBytes,
                                    (n) => s.loading && s.media.isEmpty
                                        ? '…'
                                        : '${bytes(n)}${s.unknownSizes > 0 || s.loading ? "+" : ""}',
                                    style: style(39, 740, colors.text),
                                    duration: Motion.storage,
                                  ),
                                ),
                                Text(
                                  s.loading && s.media.isEmpty
                                      ? 'Opening gallery…'
                                      : '${s.media.length - videos} photos · $videos videos${s.loading
                                            ? " · Updating"
                                            : s.unknownSizes > 0
                                            ? " · Some sizes unknown"
                                            : ""}',
                                  style: style(13, 470, colors.muted),
                                ),
                                gap,
                                Text(
                                  r == null ? 'Daily goal' : 'Continue sifting',
                                  style: style(15, 640, colors.text),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  r?.label ??
                                      '${s.today} of ${s.goal} reviewed today',
                                  style: style(13, 480, colors.muted),
                                ),
                                if (r != null)
                                  Text(
                                    '${r.count} of ${r.keys.length} · Today ${s.today}/${s.goal}',
                                    style: style(12, 500, colors.muted),
                                  ),
                              ],
                            ),
                          ),
                          if (covers.isNotEmpty)
                            SizedBox(
                              width: MediaQuery.sizeOf(context).width < 360
                                  ? 84
                                  : 122,
                              height: 120,
                              child: FittedBox(
                                child: SizedBox(
                                  width: 134,
                                  height: 114,
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      for (
                                        int i = covers.length - 1;
                                        i >= 0;
                                        i--
                                      )
                                        Transform.translate(
                                          offset: Offset(
                                            (i - (covers.length - 1) / 2) * 30,
                                            i == 1 ? -10 : 4,
                                          ),
                                          child: Transform.rotate(
                                            angle:
                                                (i - (covers.length - 1) / 2) *
                                                .19,
                                            child: Container(
                                              width: 65,
                                              height: 86,
                                              decoration: BoxDecoration(
                                                color: colors.surface,
                                                borderRadius:
                                                    BorderRadius.circular(11),
                                                boxShadow: [
                                                  BoxShadow(
                                                    color: colors.scrim
                                                        .withValues(alpha: .21),
                                                    blurRadius: 8,
                                                    offset: const Offset(1, 4),
                                                  ),
                                                ],
                                              ),
                                              child: MediaTile(
                                                covers[i],
                                                radius: 10,
                                                duration: false,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      gap,
                      Meter(
                        r == null
                            ? math.min(1, s.today / s.goal)
                            : r.count / r.keys.length,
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
                    ],
                  ),
                ),
              ),
              if (pending.count > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                  child: Panel(
                    alert: true,
                    radius: 16,
                    padding: const EdgeInsets.all(14),
                    onTap: () => context.push('/pending'),
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.trash2,
                          size: 19,
                          color: colors.dangerText,
                        ),
                        space,
                        Expanded(
                          child: Text(
                            '${pending.count} marked · ${pending.weight} estimated savings',
                            style: style(14, 550, colors.dangerText),
                          ),
                        ),
                        Icon(
                          LucideIcons.chevronRight,
                          size: 18,
                          color: colors.dangerText,
                        ),
                      ],
                    ),
                  ),
                ),
              OnThisDayCard(s, top: 14),
              Heading(
                'Quick clean',
                action: 'All modes',
                onTap: () => context.go('/clean'),
              ),
              Padding(
                padding: gutter,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final size = _tileLabel(
                      context,
                      (box.maxWidth - 16) / 3 - 22,
                    );
                    return Row(
                      children: [
                        for (final mode in [
                          null,
                          SmartMode.screenshots,
                          SmartMode.duplicates,
                        ]) ...[
                          if (mode != null) const SizedBox(width: 8),
                          Expanded(child: _ModeTile(s, mode, compact: size)),
                        ],
                      ],
                    );
                  },
                ),
              ),
              Heading(
                'By month',
                action: 'See all',
                onTap: () => context.push('/months'),
              ),
              for (final group in s.months.values.take(4)) GroupTile(group, s),
              Padding(
                padding: gutter,
                child: Text(
                  '${s.photos} photos reviewed · ${bytes(s.recovered)} deleted',
                  style: style(13, 500, colors.muted),
                ),
              ),
            ],
          ),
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Panel(
        padding: EdgeInsets.zero,
        onTap: onTap ?? () => begin(context, s, name, items, limit: limit),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 9,
          ),
          minVerticalPadding: 4,
          horizontalTitleGap: 12,
          leading: SizedBox.square(
            dimension: 56,
            child: items.isEmpty
                ? Icon(LucideIcons.images, color: context.ink.muted)
                : MediaTile(items.first, radius: 11, duration: false),
          ),
          title: Text(name, style: style(16, 630, context.ink.text)),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${resume ? "Resume  ·  " : ""}$n / ${items.length} reviewed',
            ),
          ),
          trailing: SizedBox.square(
            dimension: 32,
            child: n == items.length && n > 0
                ? CircleAvatar(
                    backgroundColor: context.ink.lime,
                    child: Icon(
                      LucideIcons.check,
                      color: context.ink.contrast,
                      size: 20,
                    ),
                  )
                : Meter(items.isEmpty ? 0 : n / items.length, ring: true),
          ),
        ),
      ),
    );
  }
}

class _PendingButton extends StatelessWidget {
  const _PendingButton(this.s);
  final Sift s;
  @override
  Widget build(BuildContext context) => RoundButton(
    tooltip: 'Pending deletions',
    count: s.marked.count,
    onPressed: () => context.push('/pending'),
    icon: const Icon(LucideIcons.trash2),
  );
}

// Appears only while there are photos from this date left to review.
class OnThisDayCard extends StatelessWidget {
  const OnThisDayCard(this.s, {super.key, this.top = 0});
  final Sift s;
  final double top;
  @override
  Widget build(BuildContext context) {
    final items = s.onThisDay;
    if (items.isEmpty) return const SizedBox.shrink();
    final years = items.map((m) => m.date.year);
    final first = years.reduce(math.min), last = years.reduce(math.max);
    final date = DateFormat.MMMd().format(DateTime.now());
    return Padding(
      padding: EdgeInsets.fromLTRB(20, top, 20, 0),
      child: Panel(
        padding: const EdgeInsets.all(12),
        onTap: () => begin(context, s, 'On this day · $date', items),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 46,
              child: MediaTile(items.first, radius: 11, duration: false),
            ),
            space,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('On this day', style: style(16, 630, context.ink.text)),
                  const SizedBox(height: 2),
                  Text(
                    '${items.length} ${items.length == 1 ? "memory" : "memories"} · ${first == last ? first : "$first–$last"}',
                    style: style(13, 480, context.ink.muted),
                  ),
                ],
              ),
            ),
            Icon(LucideIcons.chevronRight, size: 18, color: context.ink.muted),
          ],
        ),
      ),
    );
  }
}

// The largest size, up to 14, at which the longest name fits. All three quick
// clean cards share it so their labels match.
double _tileLabel(BuildContext context, double width) {
  final text = TextPainter(
    text: TextSpan(text: 'Screenshots', style: style(14, 610)),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final natural = text.width + 1;
  text.dispose();
  return natural <= width ? 14 : 14 * width / natural;
}

class _ModeTile extends StatelessWidget {
  const _ModeTile(this.s, this.mode, {double? compact}) : labelSize = compact;
  final Sift s;
  final SmartMode? mode;
  // Set for the small cards on Home.
  final double? labelSize;
  @override
  Widget build(BuildContext context) {
    final compact = labelSize != null;
    final name = switch (mode) {
      null => 'Random',
      SmartMode.duplicates => 'Duplicates',
      SmartMode.similar => 'Similar',
      SmartMode.screenshots => 'Screenshots',
      SmartMode.blur => 'Blurry',
    };
    final icon = Icon(
      switch (mode) {
        null => LucideIcons.shuffle,
        SmartMode.similar => LucideIcons.images,
        SmartMode.blur => LucideIcons.image,
        _ => mode!.icon,
      },
      size: 22,
      color: context.ink.text,
    );
    final label = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(name, style: style(labelSize ?? 16, 610, context.ink.text)),
    );
    final count = _ModeCount(s, mode, compact);
    return Panel(
      radius: 20,
      padding: compact
          ? const EdgeInsets.symmetric(vertical: 18, horizontal: 10)
          : const EdgeInsets.all(15),
      onTap: () => mode == null
          ? begin(context, s, 'Random', s.media.toList()..shuffle())
          : context.push('/smart', extra: mode),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: compact
            ? [
                icon,
                const SizedBox(height: 18),
                label,
                const SizedBox(height: 4),
                count,
              ]
            : [
                Row(
                  children: [
                    icon,
                    const SizedBox(width: 6),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FittedBox(fit: BoxFit.scaleDown, child: count),
                      ),
                    ),
                  ],
                ),
                gap,
                label,
                const SizedBox(height: 3),
                _ModeSavings(s, mode!),
              ],
      ),
    );
  }
}

typedef _Matches = ({int count, int size, bool partial});
// Several cards show the same totals, so count each set of results once.
final _known = Expando<Map<SmartMode, ((int, int), _Matches)>>();
_Matches _matches(Sift s, SmartMode mode) {
  final now = (s.version, s.discovery.version);
  final saved = _known[s] ??= {};
  final last = saved[mode];
  if (last != null && last.$1 == now) return last.$2;
  final result = _countMatches(s, mode);
  saved[mode] = (now, result);
  return result;
}

// Hidden tabs and covered pages catch up when they are shown again.
Listenable _whileVisible(BuildContext context, Listenable source) =>
    TickerMode.of(context) ? source : const AlwaysStoppedAnimation(0);

_Matches _countMatches(Sift s, SmartMode mode) {
  final scan = s.discovery;
  final paired = mode == SmartMode.duplicates || mode == SmartMode.similar;
  int count = 0, size = 0;
  for (final group in scan.groups[mode]!.values) {
    if (group.length < 2 && paired) continue;
    final items = visibleMatches(s, group).toList();
    if (items.length < 2 && paired) continue;
    count += items.length;
    size += items.fold(0, (n, m) => n + m.size);
    // One of each set stays, so leave the largest out of the estimate.
    if (paired) size -= items.map((m) => m.size).reduce(math.max);
  }
  return (
    count: count,
    size: size,
    partial: scan.busy(mode) || scan.error != null || scan.failed(mode) > 0,
  );
}

class _ModeSavings extends StatelessWidget {
  const _ModeSavings(this.s, this.mode);
  final Sift s;
  final SmartMode mode;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _whileVisible(context, s.discovery),
    builder: (context, _) {
      final found = _matches(s, mode);
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Roll(
          found.size,
          (n) => found.count == 0
              ? (s.discovery.busy(mode) ? 'Checking…' : 'No matches')
              : 'Up to ${bytes(n)}',
          style: style(13, 480, context.ink.muted),
        ),
      );
    },
  );
}

class _ModeCount extends StatelessWidget {
  const _ModeCount(this.s, this.mode, this.compact);
  final Sift s;
  final SmartMode? mode;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    Widget badge(String value) => compact
        ? Text(value, style: style(13, 500, context.ink.muted))
        : Pill(value, lime: true);
    if (mode == null) return badge('${s.media.length - s.shielded}');

    final scan = s.discovery;
    return ListenableBuilder(
      listenable: _whileVisible(context, scan),
      builder: (context, _) {
        final (count: n, size: _, :partial) = _matches(s, mode!);
        return badge(partial ? (n == 0 ? 'Scan' : '$n+') : '$n');
      },
    );
  }
}

class _SizePicker extends StatelessWidget {
  const _SizePicker(this.s);
  final Sift s;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    // Keep the active 10/20-item preset visible until another size is chosen.
    final options = [if (s.limit != 0 && s.limit < 25) s.limit, 25, 50, 100, 0];
    final index = options.indexOf(s.limit);
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.soft,
        borderRadius: BorderRadius.circular(32),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            // Width follows too, for when the 10/20-item preset is dropped.
            child: AnimatedFractionallySizedBox(
              duration: context.time(Motion.progress),
              curve: Curves.easeOutCubic,
              alignment: AlignmentDirectional(
                -1 + 2 * index / (options.length - 1),
                0,
              ),
              widthFactor: 1 / options.length,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  shape: const StadiumBorder(),
                  color: c.lime,
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final n in options)
                Expanded(
                  child: Semantics(
                    selected: n == s.limit,
                    button: true,
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () => s.set('limit', n),
                      child: SizedBox(
                        height: 44,
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: AnimatedDefaultTextStyle(
                              duration: context.time(Motion.progress),
                              curve: Curves.easeOutCubic,
                              style: style(
                                15,
                                600,
                                n == s.limit ? c.contrast : c.muted,
                              ),
                              child: Text(n == 0 ? 'All' : '$n'),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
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
    final videos = large.where((m) => m.video).toList();
    return SafeArea(
      bottom: false,
      child: ListView(
        key: const PageStorageKey('clean'),
        padding: EdgeInsets.only(bottom: context.navClearance),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 16, 12),
            child: Row(
              children: [
                Expanded(child: Text('Clean', style: style(32, 730))),
                _PendingButton(s),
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

          _SizePicker(s),
          OnThisDayCard(s, top: 16),
          const Heading('Smart clean'),
          Padding(
            padding: gutter,
            child: Column(
              children: [
                for (final pair in [
                  (SmartMode.duplicates, SmartMode.similar),
                  (SmartMode.screenshots, SmartMode.blur),
                ]) ...[
                  Row(
                    children: [
                      Expanded(child: _ModeTile(s, pair.$1)),
                      space,
                      Expanded(child: _ModeTile(s, pair.$2)),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                Panel(
                  onTap: () => begin(context, s, 'Large videos', videos),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text('Large videos', style: style(16, 610)),
                          ),
                          Pill(
                            bytes(videos.fold<int>(0, (n, m) => n + m.size)),
                            lime: true,
                          ),
                        ],
                      ),
                      if (videos.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            for (final (i, m) in videos.take(3).indexed) ...[
                              if (i > 0) const SizedBox(width: 7),
                              Expanded(
                                child: SizedBox(
                                  height: 72,
                                  child: MediaTile(m, radius: 12),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ] else
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'No videos of 50 MB or more',
                            style: style(13, 460, context.ink.muted),
                          ),
                        ),
                    ],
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
          Padding(
            padding: gutter,
            child: GroupCard([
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
            ]),
          ),
          gap,
          GroupTile(photos, s, title: 'Recent photos'),
          GroupTile(
            photos,
            s,
            title: 'Random photos',
            onTap: () =>
                begin(context, s, 'Random photos', photos.toList()..shuffle()),
          ),
          GroupTile(s.memories, s, title: 'Forgotten memories'),
          GroupTile(
            large,
            s,
            title: largeFeed,
            onTap: () => begin(context, s, largeFeed, large, feed: largeFeed),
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
        leading: backControl(context),
        title: Text(widget.yearly ? 'Years' : 'Months'),
        actions: [
          RoundButton(
            tooltip: oldest ? 'Newest first' : 'Oldest first',
            icon: Icon(oldest ? LucideIcons.arrowUp : LucideIcons.arrowDown),
            onPressed: () => setState(() => oldest = !oldest),
          ),
          RoundButton(
            dot: filter != 0,
            tooltip: 'Filter progress',
            icon: Icon(
              LucideIcons.slidersHorizontal,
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
                padding: const EdgeInsets.symmetric(vertical: 10),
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
      appBar: AppBar(
        leading: backControl(context),
        title: const Text('Statistics'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            Padding(
              padding: gutter,
              child: Panel(
                radius: 26,
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Roll(
                      s.recovered,
                      bytes,
                      intro: true,
                      duration: Motion.storage,
                      style: style(44, 740, context.ink.lime),
                    ),
                    Text(
                      '${s.deleted} confirmed deletions',
                      style: style(16, 530),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Original file sizes. System trash or shared copies may delay free space.',
                      style: style(13, 460, context.ink.muted),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Pill('${s.marked.weight} pending', danger: true),
                        if (s.milestone > 0)
                          Pill(
                            '${milestoneLabel(s.milestone)} milestone',
                            lime: true,
                            icon: LucideIcons.award,
                          ),
                      ],
                    ),
                    gap,
                    Meter(s.media.isEmpty ? 0 : s.reviewed / s.media.length),
                    const SizedBox(height: 8),
                    Text(
                      '${s.reviews.length} media reviewed',
                      style: style(15, 620),
                    ),
                    Text(
                      '${s.reviewed} of ${s.media.length} in the current gallery',
                      style: style(13, 470, context.ink.muted),
                    ),
                  ],
                ),
              ),
            ),
            const Heading('Reviewed by month'),
            Padding(
              padding: gutter,
              child: Panel(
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
                            TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: e.value / peak),
                              duration: context.time(Motion.progress),
                              curve: Curves.easeOutCubic,
                              builder: (context, v, _) => Container(
                                height: 3 + 92 * v,
                                width: 24,
                                decoration: BoxDecoration(
                                  color: e.value == 0
                                      ? context.ink.line
                                      : context.ink.lime,
                                  borderRadius: BorderRadius.circular(5),
                                ),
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
            ),
            const Heading('Previous sessions'),
            if (s.rounds.isEmpty)
              const Padding(
                padding: gutter,
                child: Text('Your first session will appear here.'),
              ),
            if (s.rounds.isNotEmpty)
              Padding(
                padding: gutter,
                child: GroupCard([
                  for (final r in s.rounds)
                    ListTile(
                      title: Text(r.label),
                      subtitle: Text(
                        '${DateFormat.yMMMd().format(DateTime.fromMillisecondsSinceEpoch(r.started))}  ·  ${r.count} reviewed',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(clock(r.elapsed)),
                          const SizedBox(width: 6),
                          const Icon(LucideIcons.chevronRight, size: 18),
                        ],
                      ),
                      onTap: r.count == 0
                          ? null
                          : () => showSession(context, r),
                    ),
                ]),
              ),
          ],
        ),
      ),
    );
  }
}
