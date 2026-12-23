import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
                padding: const EdgeInsets.fromLTRB(20, 10, 12, 8),
                child: Row(
                  children: [
                    const Mark(size: 28),
                    const SizedBox(width: 10),
                    Text('Sift', style: style(24, 650, colors.text)),
                    const Spacer(),
                    RoundButton(
                      quiet: true,
                      tooltip: 'Statistics',
                      onPressed: () => context.push('/stats'),
                      icon: const Icon(LucideIcons.chartColumn),
                    ),
                  ],
                ),
              ),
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
              _Storage(s),
              _Continue(s),
              SectionHead(
                'Quick clean',
                link: 'All modes',
                onTap: () => context.go('/clean'),
              ),
              _QuickClean(s),
              const SizedBox(height: 8),
              if (s.months.isNotEmpty) ...[
                SectionHead(
                  'By month',
                  link: 'See all',
                  onTap: () => context.push('/months'),
                ),
                _Months(s),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Storage extends StatelessWidget {
  const _Storage(this.s);
  final Sift s;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final opening = s.loading && s.media.isEmpty;
    final pending = s.marked;
    final real = s.storage;
    // A small queue would vanish beside gigabytes of photos.
    final marked = pending.count == 0
        ? 0.0
        : real.marked >= 1
        ? 1.0
        : math.max(.06, real.marked);
    final rest = real.marked >= 1 ? 0.0 : (1 - marked) / (1 - real.marked);
    String percent(double v) => '${(v * 100).round()} percent';
    return Padding(
      padding: gutter,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Roll(
              s.totalBytes,
              (n) => opening
                  ? '…'
                  : '${bytes(n)}${s.unknownSizes > 0 || s.loading ? "+" : ""}',
              style: style(
                48,
                600,
                c.text,
              ).copyWith(letterSpacing: -.045 * 48, height: 1.12),
              duration: Motion.storage,
            ),
          ),
          const SizedBox(height: 12),
          SplitBar(
            s.totalBytes == 0
                ? (0, 0, 0)
                : (real.photos * rest, real.videos * rest, marked),
            (c.lime, c.sand, c.danger),
            label:
                'Storage: photos ${percent(real.photos)}, videos ${percent(real.videos)}, marked ${percent(real.marked)}',
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    opening
                        ? 'Opening gallery…'
                        : '${tally(s.media.length - s.videos, 'photo')} · ${tally(s.videos, 'video')}${s.loading ? " · Updating" : ""}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style(13, 500, c.muted).tabular,
                  ),
                ),
                if (pending.count == 0)
                  Text(
                    '${s.photos} reviewed',
                    style: style(13, 500, c.muted).tabular,
                  )
                else
                  Semantics(
                    button: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => context.push('/pending'),
                      child: Container(
                        constraints: BoxConstraints(
                          minHeight: 44,
                          maxWidth: MediaQuery.sizeOf(context).width * .52,
                        ),
                        padding: const EdgeInsets.only(left: 12),
                        alignment: Alignment.centerRight,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${pending.count} marked · ${pending.weight} ›',
                            semanticsLabel:
                                'Review ${pending.count} marked, ${pending.weight}',
                            style: style(13, 550, c.dangerText).tabular,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Continue extends StatelessWidget {
  const _Continue(this.s);
  final Sift s;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final r = s.unfinished.firstOrNull;
    final strip = (r == null ? s.media : s.upcoming(r)).take(4).toList();
    final action = r != null ? 'Resume session' : 'Start sifting';
    void open() => r != null
        ? context.push('/session', extra: r)
        : begin(context, s, 'Recent', s.media);
    return Column(
      children: [
        SectionHead(
          r == null ? 'Start sifting' : 'Continue sifting',
          note: r == null ? 'Today ${s.today} / ${s.goal}' : r.label,
          tail: r == null ? null : ' · ${r.count} / ${r.keys.length}',
        ),
        if (strip.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Semantics(
              button: true,
              label: '$action, next photos',
              onTap: open,
              excludeSemantics: true,
              child: Press(
                child: GestureDetector(
                  onTap: open,
                  child: SizedBox(
                    height: 122,
                    child: Row(
                      children: [
                        for (int i = 0; i < 4; i++) ...[
                          if (i > 0) const SizedBox(width: 6),
                          Expanded(
                            child: i >= strip.length
                                ? const SizedBox.expand()
                                : Container(
                                    height: double.infinity,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      boxShadow: c.shadow,
                                    ),
                                    foregroundDecoration: c == InkSet.dark
                                        ? BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                            border: Border.all(color: c.line),
                                          )
                                        : null,
                                    child: MediaTile(
                                      strip[i],
                                      radius: 12,
                                      duration: false,
                                    ),
                                  ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Row(
            children: [
              Expanded(
                child: MainButton(
                  action,
                  s.media.isEmpty ? null : open,
                  height: 48,
                ),
              ),
              const SizedBox(width: 8),
              Press(
                enabled: s.media.isNotEmpty,
                child: IconButton(
                  tooltip: 'Random shuffle',
                  onPressed: s.media.isEmpty
                      ? null
                      : () => begin(
                          context,
                          s,
                          'Random',
                          s.media.toList()..shuffle(),
                        ),
                  style: IconButton.styleFrom(
                    fixedSize: const Size.square(48),
                    backgroundColor: c.well,
                    disabledBackgroundColor: c.well,
                    foregroundColor: c.text,
                  ),
                  icon: const Icon(LucideIcons.shuffle, size: 20),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _QuickClean extends StatelessWidget {
  const _QuickClean(this.s);
  final Sift s;
  @override
  Widget build(BuildContext context) => Padding(
    padding: gutter,
    child: ListenableBuilder(
      listenable: _whileVisible(context, s.discovery),
      builder: (context, _) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 118, child: _feature(context)),
            const SizedBox(width: 8),
            Expanded(
              flex: 100,
              child: Column(
                children: [
                  for (final mode in [
                    SmartMode.screenshots,
                    SmartMode.duplicates,
                  ]) ...[
                    if (mode == SmartMode.duplicates) const SizedBox(height: 8),
                    Expanded(child: _small(context, mode)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _small(BuildContext context, SmartMode mode) {
    final c = context.ink;
    return Well(
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      onTap: () => context.push('/smart', extra: mode),
      child: Row(
        children: [
          Icon(mode.icon, size: 20, color: c.text),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Both names have the same room, so they stay close in size.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(_name(mode), style: style(15, 550, c.text)),
                ),
                Text(
                  _found(
                    _matches(s, mode),
                    mode == SmartMode.duplicates ? 'set' : 'item',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style(13, 480, c.muted).tabular,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Today's memories, or the next most useful thing when there are none.
  Widget _feature(BuildContext context) {
    final c = context.ink;
    final today = s.onThisDay;
    final Widget cover;
    final String title, detail;
    String? years;
    final VoidCallback open;
    Widget photo(Media m) => SizedBox.square(
      dimension: 48,
      child: MediaTile(m, radius: 10, duration: false),
    );
    if (today.isNotEmpty) {
      final all = today.map((m) => m.date.year);
      final first = all.reduce(math.min), last = all.reduce(math.max);
      years = first == last
          ? '$first'
          : first ~/ 100 == last ~/ 100
          ? '$first–${(last % 100).toString().padLeft(2, '0')}'
          : '$first–$last';
      cover = photo(today.first);
      title = 'On this day';
      detail = '${today.length} ${today.length == 1 ? "memory" : "memories"}';
      // Dated, so an unfinished session is not resumed on another day.
      final date = DateFormat.MMMd().format(DateTime.now());
      open = () => begin(context, s, 'On this day · $date', today);
    } else if (s.memories.isNotEmpty) {
      cover = photo(s.memories.first);
      title = 'Forgotten memories';
      detail = tally(s.memories.length, 'photo');
      open = () => begin(context, s, title, s.memories);
    } else {
      cover = Icon(SmartMode.blur.icon, size: 21, color: c.text);
      title = 'Blurry photos';
      detail = _found(_matches(s, SmartMode.blur), 'photo');
      open = () => context.push('/smart', extra: SmartMode.blur);
    }
    return Well(
      onTap: open,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              cover,
              const SizedBox(width: 8),
              if (years != null)
                Expanded(
                  child: Text(
                    years,
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style(13, 500, c.muted).tabular,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style(15, 600, c.text),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style(13, 480, c.muted).tabular,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Months extends StatelessWidget {
  const _Months(this.s);
  final Sift s;
  @override
  Widget build(BuildContext context) {
    final groups = s.months.values.take(6).toList();
    final width = math.max(
      106.0,
      (MediaQuery.sizeOf(context).width - 40 - 16) / 3,
    );
    return SizedBox(
      height: 132,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: gutter,
        itemCount: groups.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) =>
            SizedBox(width: width, child: _card(context, groups[i])),
      ),
    );
  }

  Widget _card(BuildContext context, List<Media> group) {
    final c = context.ink.onMedia;
    final date = group.first.date;
    final name = DateFormat.yMMMM().format(date);
    final n = s.reviewedIn(group);
    final done = n == group.length && n > 0;
    void open() => begin(context, s, name, group);
    return Semantics(
      button: true,
      label: '$name, ${done ? "done" : "$n of ${group.length} reviewed"}',
      onTap: open,
      excludeSemantics: true,
      child: Press(
        child: GestureDetector(
          onTap: open,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              fit: StackFit.expand,
              children: [
                MediaTile(group.first, duration: false),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [.38, 1],
                      colors: [
                        Colors.black.withValues(alpha: 0),
                        Colors.black.withValues(alpha: .78),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 11,
                  right: 8,
                  bottom: 9,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        DateFormat.yMMM().format(date),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style(15, 600, c.pick),
                      ),
                      Text(
                        done ? 'Done' : '$n / ${group.length}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style(
                          13,
                          500,
                          c.pick.withValues(alpha: .86),
                        ).tabular,
                      ),
                    ],
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c.bg.withValues(alpha: .48),
                    ),
                    child: done
                        ? Icon(LucideIcons.check, size: 16, color: c.lime)
                        : SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(
                              value: n / group.length,
                              strokeWidth: 2,
                              color: c.lime,
                              backgroundColor: c.pick.withValues(alpha: .3),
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

String _name(SmartMode mode) => switch (mode) {
  SmartMode.duplicates => 'Duplicates',
  SmartMode.similar => 'Similar',
  SmartMode.screenshots => 'Screenshots',
  SmartMode.blur => 'Blurry',
};

typedef _Matches = ({int count, int sets, int size, bool partial});
String _found(_Matches m, String unit) {
  final n = unit.endsWith('set') ? m.sets : m.count;
  if (!m.partial) return tally(n, unit);
  return n == 0
      ? 'Scan'
      : '${NumberFormat.decimalPattern().format(n)}+ ${unit}s';
}

// Several cards show the same totals, so count each set of results once.
final _known = Expando<Map<SmartMode?, ((int, int), Object)>>();
T _once<T extends Object>(Sift s, SmartMode? key, T Function() count) {
  final now = (s.version, s.discovery.version);
  final saved = _known[s] ??= {};
  final last = saved[key];
  if (last != null && last.$1 == now) return last.$2 as T;
  final result = count();
  saved[key] = (now, result);
  return result;
}

_Matches _matches(Sift s, SmartMode mode) =>
    _once(s, mode, () => _countMatches(s, mode));

// The most that Smart clean could free. An item found by several modes counts
// once.
int _savings(Sift s) => _once(s, null, () {
  final extra = <String, int>{};
  for (final mode in SmartMode.values) {
    for (final items in _sets(s, mode)) {
      Media? largest;
      if (_paired(mode)) {
        largest = items.reduce((a, b) => b.size > a.size ? b : a);
      }
      for (final m in items) {
        if (!identical(m, largest)) extra[m.key] = m.size;
      }
    }
  }
  return extra.values.fold<int>(0, (n, size) => n + size);
});

// Hidden tabs and covered pages catch up when they are shown again.
Listenable _whileVisible(BuildContext context, Listenable source) =>
    TickerMode.of(context) ? source : const AlwaysStoppedAnimation(0);

bool _paired(SmartMode mode) =>
    mode == SmartMode.duplicates || mode == SmartMode.similar;

Iterable<List<Media>> _sets(Sift s, SmartMode mode) sync* {
  final least = _paired(mode) ? 2 : 1;
  for (final group in s.discovery.groups[mode]!.values) {
    if (group.length < least) continue;
    final items = visibleMatches(s, group).toList();
    if (items.length >= least) yield items;
  }
}

_Matches _countMatches(Sift s, SmartMode mode) {
  final scan = s.discovery;
  int count = 0, sets = 0, size = 0;
  for (final items in _sets(s, mode)) {
    sets++;
    count += items.length;
    size += items.fold(0, (n, m) => n + m.size);
    // One of each set stays, so leave the largest out of the estimate.
    if (_paired(mode)) size -= items.map((m) => m.size).reduce(math.max);
  }
  return (
    count: count,
    sets: sets,
    size: size,
    partial: scan.busy(mode) || scan.error != null || scan.failed(mode) > 0,
  );
}

class _ModeTile extends StatelessWidget {
  const _ModeTile(this.s, this.mode);
  final Sift s;
  final SmartMode mode;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final found = _matches(s, mode);
    return Well(
      padding: const EdgeInsets.fromLTRB(14, 15, 14, 15),
      onTap: () => context.push('/smart', extra: mode),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(mode.icon, size: 21, color: c.text),
              const SizedBox(width: 8),
              Expanded(
                child: _Savings(found.size, busy: s.discovery.busy(mode)),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            _name(mode),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style(16, 600, c.text),
          ),
          const SizedBox(height: 2),
          Text(
            _found(found, switch (mode) {
              SmartMode.duplicates => 'exact set',
              SmartMode.similar => 'lookalike set',
              SmartMode.screenshots => 'item',
              SmartMode.blur => 'photo',
            }),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style(13, 480, c.muted).tabular,
          ),
        ],
      ),
    );
  }
}

// Waits quietly while a scan runs. The first result rises in and counts up, and
// later ones carry on from there.
class _Savings extends StatefulWidget {
  const _Savings(this.size, {required this.busy});
  final int size;
  final bool busy;
  @override
  State<_Savings> createState() => _SavingsState();
}

class _SavingsState extends State<_Savings> {
  // Results that were already here do not make an entrance.
  bool arrived = false;
  @override
  void didUpdateWidget(_Savings old) {
    super.didUpdateWidget(old);
    if (old.size == 0 && widget.size > 0) arrived = true;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final found = widget.size > 0;
    return AnimatedSwitcher(
      duration: context.time(const Duration(milliseconds: 280)),
      reverseDuration: context.time(const Duration(milliseconds: 140)),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.centerRight,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (_, child) => Transform.translate(
            offset: Offset(0, 8 * (1 - animation.value)),
            child: child,
          ),
        ),
      ),
      child: found
          ? Roll(
              widget.size,
              bytes,
              key: const ValueKey('found'),
              intro: arrived,
              duration: Motion.storage,
              maxLines: 1,
              textAlign: TextAlign.end,
              style: style(14, 600, c.lime),
            )
          : Text(
              widget.busy ? 'Checking…' : '—',
              key: ValueKey(widget.busy),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: style(14, 600, c.muted),
            ),
    );
  }
}

// The selected size's pill. Its leading edge sets off first and the trailing
// edge catches up, so it stretches across and settles.
class _StretchPill extends StatefulWidget {
  const _StretchPill(this.index, this.count, this.color);
  final int index, count;
  final Color color;
  @override
  State<_StretchPill> createState() => _StretchPillState();
}

class _StretchPillState extends State<_StretchPill>
    with SingleTickerProviderStateMixin {
  late final motion = AnimationController(
    vsync: this,
    duration: Motion.progress,
    value: 1,
  );
  // Edges as shares of the control's width.
  late (double, double) from = target, to = target;
  (double, double) get target =>
      (widget.index / widget.count, (widget.index + 1) / widget.count);

  (double, double) get edges {
    final t = motion.value;
    final lead = const Cubic(
      .25,
      .66,
      .37,
      1.13,
    ).transform((t / .72).clamp(0.0, 1.0));
    final trail = Curves.easeInOutCubic.transform(
      ((t - .1) / .9).clamp(0.0, 1.0),
    );
    final right = to.$1 + to.$2 >= from.$1 + from.$2;
    double at(double a, double b, double t) => (a + (b - a) * t).clamp(0, 1);
    return (
      at(from.$1, to.$1, right ? trail : lead),
      at(from.$2, to.$2, right ? lead : trail),
    );
  }

  @override
  void didUpdateWidget(_StretchPill old) {
    super.didUpdateWidget(old);
    if (target == to) return;
    from = edges;
    to = target;
    if (context.still) {
      motion.value = 1;
    } else {
      motion.forward(from: 0);
    }
  }

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _PillPainter(motion, () => edges, widget.color));
}

class _PillPainter extends CustomPainter {
  const _PillPainter(Animation<double> motion, this.edges, this.color)
    : super(repaint: motion);
  final (double, double) Function() edges;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final (left, right) = edges();
    canvas.drawRRect(
      RRect.fromLTRBR(
        left * size.width,
        0,
        right * size.width,
        size.height,
        Radius.circular(size.height / 2),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_PillPainter old) => true;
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
    // Drawn 34 high inside a 44 high target.
    return SizedBox(
      height: 44,
      child: Stack(
        children: [
          Positioned.fill(
            top: 5,
            bottom: 5,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: c.well,
              ),
              child: Padding(
                padding: const EdgeInsets.all(3),
                // Width follows too, for when the 10/20-item preset is dropped.
                child: _StretchPill(index, options.length, c.lime),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Row(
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
                                  14,
                                  600,
                                  n == s.limit ? c.contrast : c.muted,
                                ).tabular,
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
          ),
        ],
      ),
    );
  }
}

// Rows on the canvas, separated by hairlines.
class _Index extends StatelessWidget {
  const _Index(this.rows);
  final List<({IconData icon, String label, String? value, VoidCallback open})>
  rows;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    return Padding(
      padding: gutter,
      child: Column(
        children: [
          Divider(color: c.line),
          for (final row in rows) ...[
            Semantics(
              button: true,
              child: InkWell(
                onTap: row.open,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      const SizedBox(width: 4),
                      Icon(row.icon, size: 20, color: c.muted),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          row.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style(15, 550, c.text),
                        ),
                      ),
                      if (row.value != null)
                        Text(
                          row.value!,
                          style: style(14, 500, c.muted).tabular,
                        ),
                      const SizedBox(width: 8),
                      Icon(LucideIcons.chevronRight, size: 18, color: c.muted),
                    ],
                  ),
                ),
              ),
            ),
            Divider(color: c.line),
          ],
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
    final c = context.ink;
    final photos = s.images;
    final large = s.large;
    final videos = large.where((m) => m.video).toList();
    final number = NumberFormat.decimalPattern();
    void playLarge() => begin(context, s, 'Large videos', videos);
    return SafeArea(
      bottom: false,
      child: ListView(
        key: const PageStorageKey('clean'),
        padding: EdgeInsets.only(bottom: context.navClearance),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text('Clean', style: style(32, 650, c.text)),
                  ),
                ),
                QueueButton(
                  s.marked,
                  () => context.push('/pending'),
                  weight: false,
                ),
              ],
            ),
          ),
          Padding(
            padding: gutter,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Session size',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style(14, 500, c.muted),
                  ),
                ),
                space,
                SizedBox(
                  width: math.min(226, MediaQuery.sizeOf(context).width * .6),
                  child: _SizePicker(s),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          ListenableBuilder(
            listenable: _whileVisible(context, s.discovery),
            builder: (context, _) {
              final total = _savings(s);
              return Column(
                children: [
                  // Rises with the tiles as each scan reports.
                  TweenAnimationBuilder<double>(
                    tween: Tween(end: total.toDouble()),
                    duration: context.time(Motion.storage),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, _) => SectionHead(
                      'Smart clean',
                      note: v >= 1
                          ? '${bytes(v.round(), total < 1000000000 ? 1 : 2)} est.'
                          : null,
                    ),
                  ),
                  Padding(
                    padding: gutter,
                    child: Column(
                      children: [
                        for (final (i, pair) in const [
                          (SmartMode.duplicates, SmartMode.similar),
                          (SmartMode.screenshots, SmartMode.blur),
                        ].indexed) ...[
                          if (i > 0) const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(child: _ModeTile(s, pair.$1)),
                              const SizedBox(width: 8),
                              Expanded(child: _ModeTile(s, pair.$2)),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          SectionHead(
            'Large videos',
            link: videos.isEmpty
                ? null
                : '${bytes(videos.fold<int>(0, (n, m) => n + m.size))} ›',
            quiet: true,
            onTap: playLarge,
          ),
          Padding(
            padding: gutter,
            child: videos.isEmpty
                ? Text(
                    'No videos of 50 MB or more',
                    style: style(14, 480, c.muted),
                  )
                : Semantics(
                    button: true,
                    label: 'Sift large videos',
                    onTap: playLarge,
                    excludeSemantics: true,
                    child: Press(
                      child: GestureDetector(
                        onTap: playLarge,
                        child: SizedBox(
                          height: 82,
                          child: Row(
                            children: [
                              for (int i = 0; i < 3; i++) ...[
                                if (i > 0) const SizedBox(width: 7),
                                Expanded(
                                  child: i < videos.length
                                      ? MediaTile(videos[i], radius: 12)
                                      : const SizedBox.expand(),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 8),
          if (s.unfinished.isNotEmpty) ...[
            const SectionHead('In progress'),
            _Index([
              for (final r in s.unfinished)
                (
                  icon: LucideIcons.play,
                  label: r.label,
                  value: '${r.count} / ${r.keys.length}',
                  open: () => context.push('/session', extra: r),
                ),
            ]),
            const SizedBox(height: 8),
          ],
          const SectionHead('Browse'),
          _Index([
            (
              icon: LucideIcons.calendarDays,
              label: 'Monthly cleanup',
              value: null,
              open: () => context.push('/months', extra: false),
            ),
            (
              icon: LucideIcons.calendarRange,
              label: 'Yearly cleanup',
              value: null,
              open: () => context.push('/months', extra: true),
            ),
            (
              icon: LucideIcons.clock,
              label: 'Forgotten memories',
              value: number.format(s.memories.length),
              open: () => begin(context, s, 'Forgotten memories', s.memories),
            ),
            (
              icon: LucideIcons.images,
              label: 'Recent photos',
              value: number.format(photos.length),
              open: () => begin(context, s, 'Recent photos', photos),
            ),
            // Large videos have their own strip above.
            if (large.length > videos.length)
              (
                icon: LucideIcons.hardDrive,
                label: largeFeed,
                value: number.format(large.length),
                open: () =>
                    begin(context, s, largeFeed, large, feed: largeFeed),
              ),
          ]),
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
            Padding(padding: gutter, child: _MonthChart(s, monthly)),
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

// Items reviewed in each of the last months. Tapping a month shows its figures.
class _MonthChart extends StatefulWidget {
  const _MonthChart(this.s, this.months);
  final Sift s;
  final Map<DateTime, int> months;
  @override
  State<_MonthChart> createState() => _MonthChartState();
}

class _MonthChartState extends State<_MonthChart>
    with SingleTickerProviderStateMixin {
  static const _height = 104.0;
  late final grow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final removed = widget.s.removedByMonth();
  DateTime? selected;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.still) {
      grow.value = 1;
    } else if (grow.isDismissed) {
      grow.forward();
    }
  }

  @override
  void dispose() {
    grow.dispose();
    super.dispose();
  }

  void select(DateTime month) {
    if (widget.s.flag('haptic', true)) HapticFeedback.selectionClick();
    setState(() => selected = selected == month ? null : month);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final peak = widget.months.values.fold(1, math.max);
    return Panel(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (final (i, e) in widget.months.entries.indexed)
                Expanded(child: _bar(c, i, e.key, e.value, e.value / peak)),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(),
          const SizedBox(height: 12),
          FutureBuilder(
            future: removed,
            builder: (context, snap) => _details(c, snap.data ?? const {}),
          ),
        ],
      ),
    );
  }

  Widget _bar(InkSet c, int i, DateTime month, int count, double share) {
    final active = selected == month;
    // Bars leave the baseline 45 ms apart, once the page is in view.
    final from = (160 + 45 * i) / 900;
    final rise = grow.drive(
      CurveTween(curve: Interval(from, from + .55, curve: Curves.easeOutCubic)),
    );
    return Semantics(
      button: true,
      selected: active,
      label:
          '${DateFormat.yMMMM().format(month)}, ${tally(count, 'item')} reviewed',
      onTap: () => select(month),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => select(month),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: active ? 1 : 0),
          duration: context.time(Motion.filter),
          curve: Curves.easeOutCubic,
          builder: (context, lift, _) => Column(
            children: [
              SizedBox(
                height: _height + 26,
                child: AnimatedBuilder(
                  animation: rise,
                  builder: (context, _) {
                    final tall = 3 + (_height - 3) * share * rise.value;
                    return Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        CustomPaint(
                          size: const Size(double.infinity, _height + 6),
                          painter: _BarPainter(
                            tall + 4 * lift,
                            24 + 8 * lift,
                            count == 0
                                ? c.line
                                : c.lime.withValues(
                                    alpha: selected == null
                                        ? 1
                                        : .45 + .55 * lift,
                                  ),
                          ),
                        ),
                        Transform.translate(
                          offset: Offset(0, -tall - 4 * lift - 5),
                          child: Opacity(
                            opacity: rise.value,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                NumberFormat.compact().format(count),
                                style: style(
                                  12,
                                  600,
                                  active ? c.text : c.muted,
                                ).tabular.copyWith(height: 1.1),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 6),
              Text(
                DateFormat.MMM().format(month),
                maxLines: 1,
                style: style(12, active ? 650 : 500, active ? c.text : c.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Always takes the same room, so choosing a month moves nothing below.
  Widget _details(InkSet c, Map<String, ({int count, int size})> removed) {
    final month = selected;
    final title = style(15, 600, c.text);
    final line = style(13, 480, c.muted).tabular;
    Widget rows(List<Widget> children) => Column(
      key: ValueKey(month),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
    Widget text(String value, TextStyle style) =>
        Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    final Widget child;
    if (month == null) {
      child = rows([text('Tap a month for details', style(15, 480, c.muted))]);
    } else {
      final key = DateFormat('yyyy-MM').format(month);
      final days = [
        for (final e in widget.s.activity.entries)
          if (e.key.startsWith(key) && e.value > 0) e,
      ];
      final best = days.isEmpty
          ? null
          : days.reduce((a, b) => b.value > a.value ? b : a);
      final gone = removed[key];
      child = rows([
        text(
          '${DateFormat.yMMMM().format(month)} · ${NumberFormat.decimalPattern().format(widget.months[month] ?? 0)} reviewed',
          title,
        ),
        text(
          best == null
              ? 'No activity this month'
              : 'Active on ${tally(days.length, 'day')} · Most on ${DateFormat.MMMd().format(DateTime.parse(best.key))} (${best.value})',
          line,
        ),
        text(
          gone == null
              ? 'Nothing deleted'
              : '${tally(gone.count, 'item')} deleted · ${bytes(gone.size)}',
          line,
        ),
      ]);
    }
    final scale = MediaQuery.textScalerOf(context);
    return Container(
      height: (scale.scale(15) + 2 * scale.scale(13)) * 1.28 + 6,
      alignment: Alignment.topLeft,
      child: Semantics(
        liveRegion: true,
        child: AnimatedSwitcher(
          duration: context.time(Motion.filter),
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topLeft,
            children: [...previous, ?current],
          ),
          child: child,
        ),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  const _BarPainter(this.height, this.width, this.color);
  final double height, width;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    RRect.fromRectAndCorners(
      Rect.fromLTWH(
        (size.width - width) / 2,
        size.height - height,
        width,
        height,
      ),
      topLeft: const Radius.circular(6),
      topRight: const Radius.circular(6),
      bottomLeft: const Radius.circular(2),
      bottomRight: const Radius.circular(2),
    ),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.height != height || old.width != width || old.color != color;
}
