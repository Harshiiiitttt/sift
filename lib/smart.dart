import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'design.dart';
import 'discovery.dart';
import 'gallery.dart';
import 'icons.dart';
import 'media.dart';
import 'review.dart';
import 'session.dart';
import 'store.dart';
import 'totals.dart';
export 'discovery.dart' show SmartMode;

// Keep category counts in sync with the media shown in each review.
Iterable<Media> visibleMatches(Sift s, Iterable<Media> items) => items.where(
  (m) =>
      s.byKey[m.key]?.scanKey == m.scanKey &&
      s.states[m.key] != Decision.trash &&
      !s.isProtected(m) &&
      (!m.video || s.flag('videos', true)),
);

// Below this a photo is strongly blurred. The rest of the matches are soft.
const _strongBlur = 35.0;
const _categories = ['Conversations', 'Notes', 'Receipts', 'Documents'];

// Copies or lookalikes, or one text category of screenshots.
class _Set {
  _Set(this.id, this.items);
  final String id;
  final List<Media> items;
  late final int size = items.fold(0, (n, m) => n + m.size);
  late final Set<String> keys = {for (final m in items) m.key};
}

class SmartPage extends ConsumerStatefulWidget {
  const SmartPage(this.mode, {super.key});
  final SmartMode mode;
  @override
  ConsumerState<SmartPage> createState() => _SmartPageState();
}

class _SmartPageState extends ConsumerState<SmartPage> {
  late final Discovery scan;
  SmartMode get mode => widget.mode;
  bool get exact => mode == SmartMode.duplicates;
  bool get paired => exact || mode == SmartMode.similar;
  final selection = <String>{};
  // Sets with more than three photos that have been opened out.
  final opened = <String>{};
  bool saving = false;
  // Screenshots open on tap until Select is chosen. Elsewhere a tap marks.
  bool picking = false;
  bool everything = false;
  int pill = 0;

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

  // Marking photos rebuilds the page, so matches are gathered only when the
  // gallery or the scan has changed.
  Object? gathered;
  List<_Set> sets = const [];
  Map<String, String> category = const {};
  void gather(Sift s) {
    final now = (s, s.version, scan.version);
    if (gathered == now) return;
    gathered = now;
    category = {
      for (final e in scan.groups[mode]!.entries)
        for (final m in e.value) m.key: e.key,
    };
    sets = [
      if (mode != SmartMode.screenshots)
        for (final e in scan.groups[mode]!.entries)
          if (visibleMatches(s, e.value).toList() case final items
              when items.length >= (paired ? 2 : 1))
            _Set(e.key, paired ? leadFirst(s, items) : items),
      // Every shot is there from the start, while their text is still read.
      if (mode == SmartMode.screenshots)
        if (visibleMatches(s, scan.screens).toList() case final items
            when items.isNotEmpty)
          _Set(mode.name, items),
    ];
    if (!paired && sets.isNotEmpty) {
      sets = [
        _Set(
          mode.name,
          [for (final e in sets) ...e.items]
            ..sort((a, b) => b.date.compareTo(a.date)),
        ),
      ];
    }
    final here = {for (final e in sets) ...e.keys};
    selection.removeWhere((k) => !here.contains(k));
  }

  // Prefer a favourite or explicitly kept photo, then the oldest copy or the
  // sharpest lookalike.
  int rank(Sift s, Media m) => s.favourites.contains(m.key)
      ? 2
      : s.states[m.key] == Decision.keep
      ? 1
      : 0;
  List<Media> leadFirst(Sift s, List<Media> group) {
    final lead = group.reduce((a, b) {
      final x = rank(s, a), y = rank(s, b);
      if (x != y) return y > x ? b : a;
      if (exact) return b.date.isBefore(a.date) ? b : a;
      final p = scan.sharpness(a) ?? 0, q = scan.sharpness(b) ?? 0;
      return q > p || q == p && b.size > a.size ? b : a;
    });
    return [
      lead,
      for (final m in group)
        if (m != lead) m,
    ];
  }

  // Copies safe to suggest. Favourites and earlier keeps are never included.
  List<Media> extras(Sift s, _Set set) => [
    for (final m in set.items.skip(1))
      if (rank(s, m) == 0) m,
  ];

  bool fresh(Sift s, Media m) => !s.states.containsKey(m.key);
  bool strong(Media m) {
    final sharp = scan.sharpness(m);
    return sharp != null && sharp < _strongBlur;
  }

  String kind(Media m) {
    final name = category[m.key];
    return _categories.contains(name) ? name! : 'Other';
  }

  List<String> get pills => switch (mode) {
    SmartMode.duplicates => const ['All', 'Photos', 'Videos', 'Largest'],
    SmartMode.similar => const ['All', 'Bursts', 'Pairs', 'Largest'],
    SmartMode.blur => const ['All', 'Strong blur', 'Soft focus'],
    SmartMode.screenshots => const ['All', ..._categories, 'Other'],
  };
  bool fits(String pill, _Set set) => switch (pill) {
    'Photos' => !set.items.first.video,
    'Videos' => set.items.first.video,
    'Bursts' => set.items.length > 2,
    'Pairs' => set.items.length == 2,
    _ => true,
  };
  bool holds(String pill, Media m) => switch (pill) {
    'All' => true,
    'Strong blur' => strong(m),
    'Soft focus' => !strong(m),
    _ => kind(m) == pill,
  };

  void tap(Sift s, VoidCallback change) {
    if (saving) return;
    if (s.flag('haptic', true)) HapticFeedback.selectionClick();
    setState(change);
  }

  void pick(Sift s, Media m) => tap(s, () {
    if (!selection.remove(m.key)) selection.add(m.key);
  });
  // Marks all of them, or none when all are marked already.
  void pickAll(Sift s, Iterable<String> keys) => tap(
    s,
    () => keys.every(selection.contains)
        ? selection.removeAll(keys)
        : selection.addAll(keys),
  );
  void keepOne(Sift s, Iterable<_Set> sets) => tap(s, () {
    for (final set in sets) {
      selection
        ..removeAll(set.keys)
        ..addAll(extras(s, set).map((m) => m.key));
    }
  });

  // Queues the marked photos and opens the review. Originals stay in the
  // gallery until the deletion is confirmed there.
  Future<void> delete(Sift s) async {
    if (saving || selection.isEmpty) return;
    setState(() => saving = true);
    final keys = {...selection};
    try {
      await s.decide({
        for (final key in keys)
          if (s.byKey[key] != null) s.byKey[key]!: Decision.trash,
      });
      selection.clear();
      picking = false;
      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => PendingPage(only: keys)),
        );
      }
    } catch (_) {
      if (mounted) say(context, 'Could not save your choices.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  String get name => switch (mode) {
    SmartMode.duplicates => 'Duplicates',
    SmartMode.similar => 'Similar',
    SmartMode.blur => 'Blurry',
    SmartMode.screenshots => 'Screenshots',
  };

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(siftProvider);
    return ListenableBuilder(
      listenable: scan,
      builder: (context, _) {
        gather(s);
        return page(context, s);
      },
    );
  }

  Widget page(BuildContext context, Sift s) {
    final c = context.ink;
    final number = NumberFormat.decimalPattern();
    final busy = scan.busy(mode);
    final checked = busy ? scan.progress(mode) : null;
    // Without a figure until there is something to measure against.
    final share = checked == null || checked.total == 0
        ? null
        : checked.done / checked.total;
    final chosen = pills[pill];
    // What the capsule lets through, and then the pill.
    final open = everything
        ? sets
        : exact
        ? [
            for (final e in sets)
              if (extras(s, e).isNotEmpty) e,
          ]
        : [
            for (final e in sets)
              if (e.items.any((m) => fresh(s, m))) e,
          ];
    final flat = paired || open.isEmpty
        ? const <Media>[]
        : [
            for (final m in open.single.items)
              if (everything || fresh(s, m)) m,
          ];
    final shown = [
      for (final e in open)
        if (fits(chosen, e)) e,
    ];
    if (chosen == 'Largest') shown.sort((a, b) => b.size.compareTo(a.size));
    final sheet = [
      for (final m in flat)
        if (holds(chosen, m)) m,
    ];
    final keys = paired
        ? {for (final e in shown) ...e.keys}
        : {for (final m in sheet) m.key};
    int count(String pill) => paired
        ? open.where((e) => fits(pill, e)).length
        : flat.where((m) => holds(pill, m)).length;

    final total = sets.fold(0, (n, e) {
      if (!paired) return n + e.size;
      // One of each set could stay, as on the Clean page.
      final most = e.items.fold(0, (n, m) => m.size > n ? m.size : n);
      return n + e.size - most;
    });
    final items = sets.fold(0, (n, e) => n + e.items.length);
    final detail = switch (mode) {
      SmartMode.duplicates =>
        '${tally(sets.length, 'set')} · ${tally(sets.fold(0, (n, e) => n + extras(s, e).length), 'extra')}',
      SmartMode.similar => tally(sets.length, 'set'),
      SmartMode.blur => tally(items, 'blurry shot'),
      SmartMode.screenshots =>
        '${tally(items, 'item')} · ${number.format(sets.fold(0, (n, e) => n + s.reviewedIn(e.items)))} reviewed',
    };
    // Nothing left to decide, and nothing went wrong finding that out.
    final done =
        mode != SmartMode.screenshots &&
        open.isEmpty &&
        !busy &&
        scan.error == null;

    final marking = mode != SmartMode.screenshots || picking || picked;
    final clears = mode == SmartMode.blur
        ? keys.isNotEmpty && keys.every(selection.contains)
        : picked;
    final (action, onAction) = mode == SmartMode.screenshots
        ? marking
              ? (
                  'Cancel',
                  () => setState(() {
                    picking = false;
                    selection.clear();
                  }),
                )
              : ('Select', () => setState(() => picking = true))
        : clears
        ? ('Clear', () => setState(selection.clear))
        : ('Select all', () => pickAll(s, keys));

    return Scaffold(
      extendBody: true,
      appBar: quietBar(
        context,
        name,
        action: keys.isEmpty && !picked ? null : action,
        onAction: saving ? null : onAction,
      ),
      bottomNavigationBar: dock(s, shown, sheet, chosen),
      body: Builder(
        // Inside the scaffold, where padding includes the floating pills.
        builder: (context) => CustomScrollView(
          key: PageStorageKey(mode),
          slivers: [
            SliverToBoxAdapter(
              child: SizedBox(
                height: 2,
                child: busy
                    ? LinearProgressIndicator(
                        minHeight: 2,
                        value: share,
                        semanticsLabel: 'Scanning on this device',
                      )
                    : null,
              ),
            ),
            if (!done || sets.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            BigFigure(
                              sets.isEmpty && busy ? '…' : bytes(total),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: style(13, 450, c.muted).tabular,
                            ),
                          ],
                        ),
                      ),
                      space,
                      MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.3,
                        child: Segments(
                          [exact ? 'Extras' : 'Unreviewed', 'All'],
                          everything ? 1 : 0,
                          (i) => setState(() => everything = i == 1),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (scan.error case final error?)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.blush,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              error,
                              style: style(13, 500, c.dangerText),
                            ),
                          ),
                          QuietAction(
                            'Try again',
                            () => scan.watch(this, mode),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (!done)
              SliverToBoxAdapter(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(20, 8, 12, 4),
                  child: Row(
                    children: [
                      for (final (i, label) in pills.indexed) ...[
                        FilterPill(
                          label,
                          count: label == 'Largest' ? null : count(label),
                          strong: true,
                          selected: i == pill,
                          onTap: () => setState(() => pill = i),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
              ),
            if (done)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _AllDone(
                  mode,
                  missed: scan.failed(mode),
                  sift: () => s.media.isEmpty
                      ? context.go('/home')
                      : begin(context, s, 'Recent', s.media),
                  back: () => Navigator.maybePop(context),
                ),
              )
            else if (keys.isEmpty)
              SliverToBoxAdapter(
                child: busy && sets.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          [
                            if (checked != null && checked.total > 0)
                              'Checked ${number.format(checked.done)} of ${tally(checked.total, 'file')}.',
                            'Matches will appear here as they’re found.',
                          ].join(' '),
                          style: style(14, 450, c.muted).tabular,
                        ),
                      )
                    : sets.isEmpty
                    ? const Message(
                        'No matches',
                        'No more suggestions in the accessible gallery.',
                        icon: LucideIcons.check,
                      )
                    : Message(
                        'Nothing here',
                        everything
                            ? 'Try another filter.'
                            : 'Choose All to see items you have already reviewed.',
                        icon: LucideIcons.check,
                      ),
              )
            else if (paired)
              SliverList.builder(
                itemCount: shown.length,
                itemBuilder: (context, i) =>
                    group(context, s, shown[i], i, divided: i > 0),
              )
            else
              ...months(context, s, sheet, marking),
            SliverToBoxAdapter(
              child: done
                  ? null
                  : SizedBox(
                      height: math.max(
                        104,
                        MediaQuery.paddingOf(context).bottom + 28,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  bool get picked => selection.isNotEmpty;

  Widget? dock(Sift s, List<_Set> shown, List<Media> sheet, String chosen) {
    final Widget row;
    final ready = !saving;
    final unseen = sheet.where((m) => fresh(s, m)).toList();
    // Takes everything it names, whatever the usual session size is.
    void sift() {
      final all = chosen == 'All';
      final (label, feed) = mode == SmartMode.blur
          ? (all ? blurFeed : chosen, all ? blurFeed : null)
          : (all ? 'Screenshots' : chosen, all ? null : chosen);
      begin(context, s, label, unseen, limit: 0, feed: feed);
    }

    void compare() => battle(
      s,
      shown.where((e) => !e.keys.any(selection.contains)).firstOrNull ??
          shown.first,
    );
    if (picked) {
      final totals = MediaTotals(
        selection.map((k) => s.byKey[k]).whereType<Media>(),
      );
      final count = NumberFormat.decimalPattern().format(totals.count);
      final (side, onSide) = switch (mode) {
        SmartMode.duplicates => ('Keep 1 each', () => keepOne(s, shown)),
        SmartMode.similar => ('Compare', compare),
        _ => ('Sift', sift),
      };
      final able = ready && (paired ? shown.isNotEmpty : unseen.isNotEmpty);
      row = Row(
        key: const ValueKey('marked'),
        children: [
          if (mode != SmartMode.screenshots) ...[
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .38,
              ),
              child: DockPill(side, able ? onSide : null, tone: PillTone.plain),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: DockPill(
              totals.size == 0
                  ? 'Delete $count'
                  : 'Delete $count · ${bytes(totals.size)}',
              ready ? () => delete(s) : null,
              tone: PillTone.danger,
            ),
          ),
        ],
      );
    } else {
      final more = NumberFormat.decimalPattern().format(unseen.length);
      final plural = unseen.length == 1 ? '' : 's';
      final (label, onTap, arrow) = switch (mode) {
        SmartMode.duplicates when shown.any((e) => extras(s, e).isNotEmpty) => (
          'Keep 1 each',
          () => keepOne(s, shown),
          false,
        ),
        SmartMode.similar when shown.isNotEmpty => ('Compare', compare, false),
        SmartMode.blur when unseen.isNotEmpty => (
          'Sift $more photo$plural',
          sift,
          true,
        ),
        SmartMode.screenshots when unseen.isNotEmpty => (
          'Sift $more screenshot$plural',
          sift,
          true,
        ),
        _ => (null, null, false),
      };
      if (label == null) return null;
      row = Center(
        key: const ValueKey('next'),
        heightFactor: 1,
        child: DockPill(label, ready ? onTap : null, arrow: arrow),
      );
    }
    return FloatingDock(
      child: AnimatedSwitcher(
        duration: context.time(Motion.filter),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: row,
      ),
    );
  }

  // Copies or lookalikes on the open page: a pair side by side, or threes.
  Widget group(
    BuildContext context,
    Sift s,
    _Set set,
    int index, {
    required bool divided,
  }) {
    final c = context.ink;
    final items = set.items;
    final all = set.keys.every(selection.contains);
    final pair = items.length == 2;
    final folded = items.length > 3 && !opened.contains(set.id);
    final visible = folded ? items.take(3).toList() : items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (divided) const Divider(),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Row(
            children: [
              Expanded(
                child: _RowTitle(
                  'Set ${index + 1} · ${items.length}',
                  set.size > 0 ? bytes(set.size) : null,
                  label:
                      'Set ${index + 1}, ${items.length} ${exact ? "identical" : "similar"}, ${bytes(set.size)}',
                ),
              ),
              if (exact)
                QuietAction(
                  'Keep 1',
                  saving || extras(s, set).isEmpty
                      ? null
                      : () => keepOne(s, [set]),
                  size: 13.5,
                )
              else
                QuietAction(
                  'Compare',
                  saving ? null : () => battle(s, set),
                  size: 13.5,
                ),
              ExcludeSemantics(
                child: Text('·', style: style(13, 500, c.muted)),
              ),
              const SizedBox(width: 4),
              _AllPill(
                all,
                saving ? null : () => pickAll(s, set.keys),
                key: ValueKey('all-${set.id}'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
          child: LayoutBuilder(
            builder: (context, box) {
              final columns = pair ? 2 : 3;
              const between = 10.0;
              final width = (box.maxWidth - between * (columns - 1)) / columns;
              return Wrap(
                spacing: between,
                runSpacing: between,
                children: [
                  for (final (i, m) in visible.indexed)
                    SizedBox(
                      width: width,
                      height: pair ? width : width / .75,
                      child: _Shot(
                        m,
                        key: ValueKey('shot-${m.key}'),
                        picked: selection.contains(m.key),
                        size: pair ? 560 : 320,
                        tag: tag(s, m, i),
                        more: folded && i == 2 ? items.length - 3 : 0,
                        onTap: folded && i == 2
                            ? () => setState(() => opened.add(set.id))
                            : () => pick(s, m),
                        onZoom: () => preview(
                          context,
                          m,
                          size: pair ? 560 : 320,
                          items: items,
                          initialIndex: i,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  String? tag(Sift s, Media m, int i) => s.favourites.contains(m.key)
      ? 'Favourite'
      : i > 0 && rank(s, m) > 0
      ? 'Kept'
      : m.video
      ? clock(m.asset.duration)
      : exact
      ? (i == 0 ? 'Original' : 'Copy')
      : i == 0
      ? 'Best'
      : null;

  // A contact sheet of tall thumbnails under each month.
  List<Widget> months(
    BuildContext context,
    Sift s,
    List<Media> sheet,
    bool marking,
  ) {
    final result = <Widget>[];
    for (int start = 0; start < sheet.length;) {
      final month = sheet[start].month;
      int end = start;
      while (end < sheet.length && sheet[end].month == month) {
        end++;
      }
      final from = start, items = sheet.sublist(start, end);
      final keys = [for (final m in items) m.key];
      result
        ..add(
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: _RowTitle(
                      DateFormat.yMMMM().format(items.first.date),
                      NumberFormat.decimalPattern().format(items.length),
                    ),
                  ),
                  QuietAction(
                    keys.every(selection.contains)
                        ? 'Deselect'
                        : 'Select month',
                    saving ? null : () => pickAll(s, keys),
                    size: 13.5,
                  ),
                ],
              ),
            ),
          ),
        )
        ..add(
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
            sliver: SliverGrid.builder(
              itemCount: items.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: mode == SmartMode.blur ? .66 : .62,
              ),
              itemBuilder: (context, i) {
                final m = items[i];
                void zoom() =>
                    preview(context, m, items: sheet, initialIndex: from + i);
                return _Shot(
                  m,
                  key: ValueKey('shot-${m.key}'),
                  picked: selection.contains(m.key),
                  marking: marking,
                  tag: s.favourites.contains(m.key) ? 'Favourite' : null,
                  onTap: marking ? () => pick(s, m) : zoom,
                  onHold: () => pick(s, m),
                  onZoom: marking ? zoom : null,
                );
              },
            ),
          ),
        );
      start = end;
    }
    return result;
  }

  // Side by side, two at a time. Choosing one marks the other here, so nothing
  // is queued until Delete.
  Future<void> battle(Sift s, _Set set) async {
    final group = set.items;
    var winner = group.first;
    for (final challenger in group.skip(1)) {
      if (!mounted) return;
      final pair = [winner, challenger];
      final choice = await showModalBottomSheet<int>(
        context: context,
        useRootNavigator: true,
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
                  'Tap a photo to zoom. Choosing one marks the other.',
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
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              GestureDetector(
                                onTap: () => preview(
                                  c,
                                  pair[i],
                                  size: 740,
                                  items: pair,
                                  initialIndex: i,
                                ),
                                child: AspectRatio(
                                  aspectRatio: .8,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      MediaTile(pair[i], size: 740, radius: 14),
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
      if (!mounted) return;
      if (choice == 2) {
        setState(() => selection.removeAll(pair.map((m) => m.key)));
        await s.decide({for (final m in pair) m: Decision.keep});
      } else {
        setState(() {
          selection
            ..remove(pair[choice].key)
            ..add(pair[1 - choice].key);
        });
      }
      if (choice == 1) winner = challenger;
    }
  }
}

// A set or month with a quiet figure after it, always on one line. The name
// gives way before the figure does.
class _RowTitle extends StatelessWidget {
  const _RowTitle(this.title, this.note, {this.label});
  final String title;
  final String? note, label;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    return Semantics(
      header: true,
      label: label,
      excludeSemantics: label != null,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: LayoutBuilder(
          builder: (context, box) => Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style(15.5, 620, c.text).tabular,
                ),
              ),
              // Very large text on a narrow screen has room for the name only.
              if (note != null &&
                  box.maxWidth >=
                      MediaQuery.textScalerOf(context).scale(124)) ...[
                const SizedBox(width: 8),
                Text(
                  note!,
                  maxLines: 1,
                  softWrap: false,
                  style: style(13, 450, c.muted).tabular,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// Nothing left here, and somewhere to go while it is going well.
class _AllDone extends StatelessWidget {
  const _AllDone(
    this.mode, {
    required this.sift,
    required this.back,
    this.missed = 0,
  });
  final SmartMode mode;
  // Files that could not be read, so nobody is told they were checked.
  final int missed;
  final VoidCallback sift, back;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final (title, line) = switch (mode) {
      SmartMode.duplicates => (
        'Zero duplicates left',
        'Your gallery is clean and duplicate-free. Ready to sift your recent photos?',
      ),
      SmartMode.similar => (
        'All lookalikes sorted',
        'Every burst is down to the keeper. Keep the streak going with your recent photos.',
      ),
      _ => (
        'Blurry shots cleared',
        'Only sharp memories left. You’re doing great — tackle your recent photos next.',
      ),
    };
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 56),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 72,
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, color: c.leaf),
              child: SiftIcon(Glyph.keep, size: 32, color: c.lime),
            ),
            const SizedBox(height: 24),
            Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: style(24, 650, c.text),
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: Text(
                line,
                textAlign: TextAlign.center,
                style: style(15, 450, c.muted).copyWith(height: 1.45),
              ),
            ),
            if (missed > 0) ...[
              const SizedBox(height: 10),
              Text(
                '${tally(missed, 'file')} could not be checked.',
                textAlign: TextAlign.center,
                style: style(13, 450, c.muted),
              ),
            ],
            const SizedBox(height: 28),
            DockPill('Sift recent photos', sift, arrow: true),
            const SizedBox(height: 8),
            QuietAction('Back to Clean', back),
          ],
        ),
      ),
    );
  }
}

// Marks a whole set, and says so once it has.
class _AllPill extends StatelessWidget {
  const _AllPill(this.active, this.onTap, {super.key});
  final bool active;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final ink = active ? c.dangerText : c.text;
    return Semantics(
      button: true,
      selected: active,
      label: 'Mark all in this set',
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.4,
              child: AnimatedContainer(
                duration: context.time(Motion.filter),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: ShapeDecoration(
                  shape: const StadiumBorder(),
                  color: active ? c.blush : c.well,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (active) ...[
                      Icon(LucideIcons.check, size: 13, color: ink),
                      const SizedBox(width: 4),
                    ],
                    Text('All', maxLines: 1, style: style(13, 620, ink)),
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

// A thumbnail that marks on tap: it draws in by five percent and takes a white
// check. The corner button looks closer without changing the mark.
class _Shot extends StatelessWidget {
  const _Shot(
    this.item, {
    super.key,
    required this.picked,
    required this.onTap,
    this.onHold,
    this.onZoom,
    this.marking = true,
    this.tag,
    this.more = 0,
    this.size = 320,
  });
  final Media item;
  final bool picked, marking;
  final VoidCallback onTap;
  final VoidCallback? onHold, onZoom;
  final String? tag;
  // How many of the set are hidden behind this one.
  final int more, size;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final corners = BorderRadius.circular(12);
    return Semantics(
      button: true,
      selected: marking ? picked : null,
      label: more > 0 ? 'Show $more more' : [?tag, item.title].join(', '),
      onTap: onTap,
      onLongPress: onHold,
      container: true,
      explicitChildNodes: true,
      child: DecoratedBox(
        decoration: BoxDecoration(color: c.mat, borderRadius: corners),
        child: AnimatedScale(
          scale: picked ? .95 : 1,
          duration: context.time(Motion.filter),
          curve: Curves.easeOutCubic,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                excludeFromSemantics: true,
                onTap: onTap,
                onLongPress: onHold,
                child: MediaHero(
                  item,
                  child: MediaTile(
                    item,
                    size: size,
                    radius: 12,
                    duration: false,
                  ),
                ),
              ),
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: corners,
                    border: Border.all(color: c.line),
                    color: more > 0 ? c.scrim : null,
                  ),
                ),
              ),
              if (more > 0)
                IgnorePointer(
                  child: Center(
                    child: Text(
                      '+$more',
                      textScaler: TextScaler.noScaling,
                      style: style(18, 650, c.pick).tabular,
                    ),
                  ),
                ),
              if (tag != null && more == 0)
                Positioned(
                  left: 8,
                  right: 38,
                  bottom: 8,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        heightFactor: 1,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: DecoratedBox(
                            // Stands clear of any text in the photo.
                            decoration: ShapeDecoration(
                              shape: StadiumBorder(
                                side: BorderSide(
                                  color: c.pick.withValues(alpha: .14),
                                ),
                              ),
                              color: Colors.black.withValues(alpha: .72),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2.5,
                              ),
                              child: Text(
                                tag!,
                                maxLines: 1,
                                textScaler: TextScaler.noScaling,
                                style: style(10.5, 600, c.pick).tabular,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (marking)
                Positioned(
                  top: 7,
                  right: 7,
                  child: IgnorePointer(child: PickMark(picked)),
                ),
              if (onZoom != null && more == 0)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Semantics(
                    button: true,
                    label: 'View ${item.title} full screen',
                    onTap: onZoom,
                    child: GestureDetector(
                      key: ValueKey('zoom-${item.key}'),
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: onZoom,
                      child: SizedBox.square(
                        dimension: 44,
                        child: Align(
                          alignment: const Alignment(.6, .6),
                          child: CircleAvatar(
                            radius: 12,
                            backgroundColor: c.scrim,
                            child: Icon(
                              LucideIcons.maximize2,
                              size: 12,
                              color: c.pick,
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
      ),
    );
  }
}
