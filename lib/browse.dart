import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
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
import 'navigation.dart' show SettingsButton, StatsButton, backSteps;
import 'session.dart';
import 'smart.dart';
import 'discovery.dart' show largeFeed;
import 'store.dart';
import 'refresh.dart';

// Waits for the gallery even when it was already being read.
Future<void> reload(Sift s) async {
  await s.refresh();
  await s.indexReady;
}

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
        child: SiftRefresh(
          onRefresh: () => reload(s),
          photos: s.media.take(3).where(s.isOpen).toList(),
          haptics: s.flag('haptic', true),
          builder: (context, physics) => ListView(
            key: const PageStorageKey('home'),
            physics: physics,
            padding: EdgeInsets.only(bottom: context.navClearance),
            children: [
              Receding(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 16, 10),
                  child: Row(
                    children: [
                      const Mark(size: 26),
                      const SizedBox(width: 8),
                      Text(
                        'Sift',
                        style: style(
                          23,
                          680,
                          colors.text,
                        ).copyWith(letterSpacing: -.7),
                      ),
                      const Spacer(),
                      StatsButton(
                        haptics: s.flag('haptic', true),
                        // An achievement is waiting to be seen.
                        dot: s.newBadges.isNotEmpty,
                      ),
                      SettingsButton(haptics: s.flag('haptic', true)),
                    ],
                  ),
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
                )
              else ...[
                Receding(child: _Storage(s)),
                _LivingStage(s),
                if (s.months.length > 1) Receding(child: HomeMonths(s)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// Steps back as a photo beside it is lifted into a session, and comes forward
// again as the photo returns. The page opening fades it.
class Receding extends StatelessWidget {
  const Receding({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: dealMotion,
    child: RepaintBoundary(child: child),
    builder: (_, child) {
      final t = const Interval(
        0,
        .42,
        curve: Curves.easeOut,
      ).transform(dealMotion.value.clamp(0.0, 1.0));
      return Opacity(
        // Nothing to draw once it is covered.
        opacity: t < 1 ? 1 : 0,
        child: Transform.scale(scale: 1 - .06 * t, child: child),
      );
    },
  );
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
    // Sweeps in once, when there is first something to show.
    final ready = s.totalBytes > 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            // As tall as the pill, so its arrival moves nothing.
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Roll(
                      s.totalBytes,
                      (n) => opening
                          ? '…'
                          : '${bytes(n)}${s.unknownSizes > 0 || s.loading ? "+" : ""}',
                      intro: true,
                      style: style(
                        38,
                        600,
                        c.text,
                      ).copyWith(letterSpacing: -.045 * 38, height: 1.12),
                      duration: Motion.storage,
                    ),
                  ),
                ),
                if (pending.count > 0) ...[
                  space,
                  QueueButton(
                    pending,
                    () => context.push('/pending'),
                    soft: true,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          TweenAnimationBuilder<double>(
            key: ValueKey(ready),
            tween: Tween(begin: ready ? 0 : 1, end: 1),
            duration: context.time(const Duration(milliseconds: 650)),
            curve: Curves.easeOutCubic,
            builder: (_, v, _) => SplitBar(
              ready
                  ? (real.photos * rest, real.videos * rest, marked)
                  : (0, 0, 0),
              (c.lime, c.sand, c.danger),
              height: 4,
              reveal: v,
              label:
                  'Storage: photos ${percent(real.photos)}, videos ${percent(real.videos)}, marked ${percent(real.marked)}',
            ),
          ),
          const SizedBox(height: 8),
          Text(
            opening
                ? 'Opening gallery…'
                : '${tally(s.media.length - s.videos, 'photo')} · ${tally(s.videos, 'video')}${s.loading ? " · Updating" : ""}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style(13, 450, c.muted).tabular,
          ),
        ],
      ),
    );
  }
}

// The years a list covers, newest first, such as '2021–24'.
String? _years(List<Media> items) {
  if (items.isEmpty) return null;
  final first = items.last.date.year, last = items.first.date.year;
  return first == last
      ? '$first'
      : first ~/ 100 == last ~/ 100
      ? '$first–${(last % 100).toString().padLeft(2, '0')}'
      : '$first–$last';
}

enum _Act { now, past, month }

// One thing Home can offer to sift, ready to show.
class _Slot {
  const _Slot({
    required this.act,
    required this.tab,
    required this.title,
    required this.detail,
    required this.cards,
    required this.progress,
    required this.action,
    required this.open,
  });
  final _Act act;
  final String tab, title, detail, action;
  final List<Media> cards;
  final double progress;
  // Given the photo on top, for it to lead the way.
  final void Function(Media? from)? open;
}

// The next photos to sift, dealt as a hand of three. The tabs above choose
// between the current session, this day in the past, and the latest month.
class _LivingStage extends StatefulWidget {
  const _LivingStage(this.s);
  final Sift s;
  @override
  State<_LivingStage> createState() => _LivingStageState();
}

class _LivingStageState extends State<_LivingStage>
    with SingleTickerProviderStateMixin {
  _Act act = _Act.now;
  late final AnimationController deal;
  late final hands = _Dealer(deal, act);
  // The tab shown, for the photo on top to lead the way into its session.
  late final leading = ValueNotifier(act);
  Sift get s => widget.s;

  @override
  void initState() {
    super.initState();
    deal = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
    backSteps[0] = back;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.still) deal.value = 1;
    prepare();
  }

  @override
  void didUpdateWidget(_LivingStage old) {
    super.didUpdateWidget(old);
    prepare();
  }

  // Everything the stage can show, worked out once for each change to the
  // gallery. Choosing a tab only reads it.
  List<_Slot> all = const [];
  Round? random;
  Object? prepared;
  void prepare() {
    final now = (s, s.version, dayKey(DateTime.now()));
    if (prepared == now) return;
    prepared = now;
    all = offers();
    // Offered here for as long as something else leads the page.
    random = s.unfinished.where((r) => r.label == 'Random').firstOrNull;
    if (random == s.current) random = null;
    hold();
    lay();
  }

  // Every tab's photos, decoded and kept that way for as long as they are on
  // offer. A hand is only ever dealt with its pictures ready.
  final prints = <Thumbnail, _Print>{};
  void hold() {
    final wanted = {
      for (final slot in all)
        for (final (i, m) in slot.cards.indexed) Thumbnail(m, _Hand.side(i)),
      for (final cards in shown.values)
        for (final (i, m) in cards.indexed) Thumbnail(m, _Hand.side(i)),
    };
    prints.removeWhere((image, print) {
      if (wanted.contains(image)) return false;
      print.release();
      return true;
    });
    final config = createLocalImageConfiguration(context);
    for (final image in wanted) {
      prints[image] ??= _Print(image.resolve(config), arrived);
    }
  }

  bool ready(List<Media> cards) => cards.indexed.every(
    (e) => prints[Thumbnail(e.$2, _Hand.side(e.$1))]?.done ?? false,
  );

  void arrived() {
    if (!mounted) return;
    if (lay()) setState(() {});
    if (awaiting case final next? when ready(shown[next] ?? const [])) {
      start(next);
    }
  }

  // The photos on the table for each tab. New ones take over once decoded, so
  // the last are not replaced by an empty card.
  final shown = <_Act, List<Media>>{};
  bool lay() {
    bool changed = false;
    shown.removeWhere((act, _) {
      final gone = all.every((e) => e.act != act);
      changed |= gone;
      return gone;
    });
    for (final slot in all) {
      final old = shown[slot.act];
      if (old != null &&
          listEquals(
            [for (final m in old) m.scanKey],
            [for (final m in slot.cards) m.scanKey],
          )) {
        continue;
      }
      if (old == null ||
          old.isEmpty ||
          ready(slot.cards) ||
          // On its way back from a session, already decoded there.
          dealing != null && dealing!.key == slot.cards.firstOrNull?.key ||
          !old.every((m) => s.byKey.containsKey(m.key))) {
        shown[slot.act] = slot.cards;
        changed = true;
      }
    }
    if (changed) table = null;
    return changed;
  }

  // Built again only for other photos or another size, so that neither choosing
  // a tab nor an update elsewhere goes through every card.
  _Hand? table;
  _Hand cards(Size size) => table?.size == size
      ? table!
      : table = _Hand(hands, Map.of(shown), leading, size: size);

  @override
  void dispose() {
    backSteps.remove(0);
    patience?.cancel();
    for (final print in prints.values) {
      print.release();
    }
    leading.dispose();
    deal.dispose();
    super.dispose();
  }

  bool back() {
    if (act == _Act.now) return false;
    choose(_Act.now);
    return true;
  }

  // A hand chosen before its pictures were ready. The last one stays meanwhile.
  _Act? awaiting;
  Timer? patience;

  void choose(_Act next) {
    if (next == act) return;
    if (s.flag('haptic', true)) HapticFeedback.selectionClick();
    setState(() => act = next);
    if (ready(shown[next] ?? const [])) {
      start(next);
    } else {
      awaiting = next;
      patience?.cancel();
      patience = Timer(const Duration(milliseconds: 600), () => start(next));
    }
  }

  void start(_Act next) {
    patience?.cancel();
    awaiting = null;
    if (!mounted) return;
    leading.value = next;
    hands.turn(next);
    if (context.still) {
      deal.value = 1;
    } else {
      deal.forward(from: 0);
    }
  }

  List<Media> front(Iterable<Media> items) {
    final next = items.where(s.isOpen).take(3).toList();
    return next.isEmpty ? items.take(3).toList() : next;
  }

  // With nothing left to sift, offers the next useful place instead.
  _Slot slot(
    _Act act, {
    required String tab,
    required String title,
    required List<Media> items,
    required String Function(int left) action,
    required void Function(Media? from) open,
    String? label,
    String? years,
    bool left = false,
  }) {
    final (:done, :total) = s.progress(items);
    final rest = total - done;
    final marked = s.marked.count;
    final number = NumberFormat.decimalPattern();
    return _Slot(
      act: act,
      tab: tab,
      title: title,
      detail: rest == 0
          ? 'Done · ${number.format(total)} reviewed'
          : [
              '${number.format(done)} of ${number.format(total)} reviewed',
              if (left) '${number.format(rest)} left',
              ?years,
            ].join(' · '),
      cards: front(items),
      progress: total == 0 ? 1 : done / total,
      action: rest > 0
          ? action(rest)
          : marked > 0
          ? 'Review $marked marked'
          : 'Browse in Library',
      open: rest > 0
          ? open
          : marked > 0
          ? (_) => context.push('/pending')
          : (_) => context.go('/library'),
    );
  }

  List<_Slot> slots() {
    final result = <_Slot>[];
    final r = s.current;
    if (r != null) {
      result.add(
        _Slot(
          act: _Act.now,
          tab: 'Continue',
          title: r.label,
          detail:
              '${r.count} of ${r.keys.length} reviewed · ${r.keys.length - r.count} left',
          cards: s.upcoming(r).take(3).toList(),
          progress: r.count / r.keys.length,
          action: 'Resume session',
          open: (from) => openSession(context, s, r, from: from),
        ),
      );
    } else {
      result.add(
        slot(
          _Act.now,
          tab: 'Recent',
          title: 'Recent',
          items: s.media,
          action: (_) => 'Start sifting',
          open: (from) => begin(context, s, 'Recent', s.media, from: from),
        ),
      );
    }

    // This day in earlier years, then anything old, then anything large. The
    // first with something left wins.
    final now = DateTime.now();
    final date = DateFormat.MMMd().format(now);
    final past = [
      (
        name: 'On this day',
        items: s.anniversaries,
        action: (int n) => 'Sift $n ${n == 1 ? "memory" : "memories"}',
        // Dated, so an unfinished session is not resumed on another day.
        open: (Media? from) => begin(
          context,
          s,
          'On this day · $date',
          s.anniversaries,
          from: from,
        ),
      ),
      (
        name: 'Memories',
        items: s.memories,
        action: (int _) => 'Sift memories',
        open: (Media? from) =>
            begin(context, s, 'Forgotten memories', s.memories, from: from),
      ),
      (
        name: 'Large files',
        items: s.large,
        action: (int _) => 'Sift large files',
        open: (Media? from) =>
            begin(context, s, largeFeed, s.large, feed: largeFeed, from: from),
      ),
    ].where((e) => e.items.isNotEmpty);
    final choice =
        past.where((e) => e.items.any(s.isOpen)).firstOrNull ??
        past.firstOrNull;
    if (choice != null) {
      result.add(
        slot(
          _Act.past,
          tab: choice.name,
          title: choice.name,
          items: choice.items,
          years: choice.name == 'Large files' ? null : _years(choice.items),
          action: choice.action,
          open: choice.open,
        ),
      );
    }

    final months = s.months.values.where((g) => g.isNotEmpty);
    final group =
        months.where((g) => g.any(s.isOpen)).firstOrNull ?? months.firstOrNull;
    if (group != null) {
      final month = group.first.date;
      final name = DateFormat.yMMMM().format(month);
      result.add(
        slot(
          _Act.month,
          tab: month.year == now.year && month.month == now.month
              ? 'This month'
              : 'Latest',
          title: name,
          items: group,
          left: true,
          action: (_) => 'Sift ${DateFormat.MMMM().format(month)}',
          open: (from) => begin(context, s, name, group, from: from),
        ),
      );
    }
    return result;
  }

  List<_Slot> offers() {
    final empty = s.media.isEmpty;
    final finished = !empty && s.unfinished.isEmpty && !s.media.any(s.isOpen);
    final marked = s.marked.count;
    return empty
        ? const [
            _Slot(
              act: _Act.now,
              tab: 'Recent',
              title: 'Recent',
              detail: 'Opening gallery…',
              cards: [],
              progress: 0,
              action: 'Start sifting',
              open: null,
            ),
          ]
        : finished
        ? [
            _Slot(
              act: _Act.now,
              tab: 'Recent',
              title: 'All caught up',
              detail: '${tally(s.media.length, 'item')} sorted',
              cards: s.media.take(3).toList(),
              progress: 1,
              action: marked > 0 ? 'Review $marked marked' : 'Open Clean',
              open: marked > 0
                  ? (_) => context.push('/pending')
                  : (_) => context.go('/clean'),
            ),
          ]
        : slots();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final empty = s.media.isEmpty;
    final now = all.where((e) => e.act == act).firstOrNull ?? all.first;
    // A tab can go away while it is chosen, when the gallery changes.
    if (act != now.act) {
      act = now.act;
      hands.turn(act);
      deal.value = 1;
      scheduleMicrotask(() {
        if (mounted) leading.value = act;
      });
    }
    if (now.cards.isNotEmpty && deal.isDismissed) deal.forward();
    final start = now.open;
    final open = start == null ? null : () => start(now.cards.firstOrNull);
    final random = this.random;
    void shuffle() => begin(context, s, 'Random', s.media.toList()..shuffle());
    final width = MediaQuery.sizeOf(context).width - 44;
    // Gives way on short screens, so the button below stays in reach.
    final height =
        (MediaQuery.sizeOf(context).height -
                MediaQuery.viewPaddingOf(context).top -
                455)
            .clamp(180.0, 300.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (all.length > 1)
          Receding(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: SlideSwitch(
                [for (final e in all) e.tab],
                all.indexOf(now),
                (i) => choose(all[i].act),
              ),
            ),
          ),
        Semantics(
          button: true,
          label: '${now.action}, ${now.title}',
          onTap: open,
          excludeSemantics: true,
          child: Press(
            enabled: open != null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: open,
              child: Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 16),
                child: SizedBox(
                  height: height,
                  child: Center(
                    // Moving cards must not redraw the text around them.
                    child: RepaintBoundary(
                      child: cards(
                        Size(math.min(width * .82, height * .96), height),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Receding(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
            child: Row(
              children: [
                Expanded(
                  child: AnimatedSwitcher(
                    duration: context.time(const Duration(milliseconds: 220)),
                    // Without a key of its own, so that a title can come back
                    // while it is still fading out.
                    transitionBuilder: (child, animation) =>
                        FadeTransition(opacity: animation, child: child),
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.centerLeft,
                      children: [...previous, ?current],
                    ),
                    child: Column(
                      key: ValueKey(now.title),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          now.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style(
                            18,
                            650,
                            c.text,
                          ).copyWith(letterSpacing: -.35),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          now.detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style(13, 450, c.muted).tabular,
                        ),
                      ],
                    ),
                  ),
                ),
                space,
                RepaintBoundary(child: _Ring(now.progress)),
              ],
            ),
          ),
        ),
        Receding(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Row(
              children: [
                Expanded(child: _Go(now.action, open)),
                const SizedBox(width: 12),
                Press(
                  enabled: !empty,
                  child: IconButton(
                    tooltip: random == null
                        ? 'Random shuffle'
                        : 'Resume Random',
                    onPressed: empty ? null : shuffle,
                    style: IconButton.styleFrom(
                      fixedSize: const Size.square(50),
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
        ),
        if (random != null)
          Receding(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Well(
                radius: 25,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                onTap: () => openSession(context, s, random),
                child: SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Resume Random',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style(14, 600, c.text),
                        ),
                      ),
                      Text(
                        '${random.count} of ${random.keys.length}',
                        style: style(13, 500, c.muted).tabular,
                      ),
                      const SizedBox(width: 6),
                      Icon(LucideIcons.chevronRight, size: 16, color: c.muted),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// The latest months, below the way to all of them. Apart from the stage above,
// so choosing a tab there leaves them alone.
class HomeMonths extends StatelessWidget {
  const HomeMonths(this.s, {super.key});
  final Sift s;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final groups = s.months.values.where((g) => g.isNotEmpty).take(6).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            children: [
              const Divider(),
              Semantics(
                button: true,
                child: InkWell(
                  onTap: () => context.push('/months'),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'All months',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style(14, 600, c.text),
                          ),
                        ),
                        Text(
                          tally(s.months.length, 'month'),
                          style: style(13, 500, c.muted).tabular,
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          LucideIcons.chevronRight,
                          size: 16,
                          color: c.muted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        GridView.builder(
          shrinkWrap: true,
          primary: false,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
          ),
          itemCount: groups.length,
          itemBuilder: (context, i) =>
              MonthThumb(groups[i], s, key: ValueKey(groups[i].first.month)),
        ),
      ],
    );
  }
}

class MonthThumb extends StatelessWidget {
  const MonthThumb(this.group, this.s, {super.key});
  final List<Media> group;
  final Sift s;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final date = group.first.date;
    final name = DateFormat.yMMMM().format(date);
    final done = s.reviewedIn(group), total = group.length;
    final complete = done == total && done > 0;
    final corners = BorderRadius.circular(14);
    void open() => begin(context, s, name, group);
    return Semantics(
      button: true,
      label: '$name, $done of $total reviewed',
      onTap: open,
      excludeSemantics: true,
      child: Press(
        child: GestureDetector(
          onTap: open,
          child: Container(
            foregroundDecoration: c == InkSet.dark
                ? BoxDecoration(
                    borderRadius: corners,
                    border: Border.all(color: c.line),
                  )
                : null,
            child: ClipRRect(
              borderRadius: corners,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MediaTile(group.first, size: 280, duration: false),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [.4, 1],
                        colors: [
                          Colors.black.withValues(alpha: 0),
                          Colors.black.withValues(alpha: .78),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 9,
                    right: 6,
                    bottom: 7,
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              DateFormat.yMMM().format(date),
                              maxLines: 1,
                              style: style(12.5, 650, c.pick).tabular,
                            ),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              complete ? 'Done' : '$done / $total',
                              maxLines: 1,
                              style: style(
                                10.5,
                                500,
                                c.pick.withValues(alpha: .82),
                              ).tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    top: 7,
                    right: 7,
                    child: Container(
                      width: 22,
                      height: 22,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c.onMedia.bg.withValues(alpha: .52),
                      ),
                      // The light lime in both themes, to show on the disc.
                      child: complete
                          ? Icon(
                              LucideIcons.check,
                              size: 14,
                              color: c.onMedia.lime,
                            )
                          : CustomPaint(
                              painter: _RingPainter(
                                done / total,
                                c.pick.withValues(alpha: .3),
                                c.onMedia.lime,
                                width: 2,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Keeps one decoded photo in memory, and says when it is there.
class _Print {
  _Print(this.stream, VoidCallback arrived) {
    listener = ImageStreamListener(
      (info, already) {
        info.dispose();
        if (done) return;
        done = true;
        if (!already) arrived();
      },
      // A photo that cannot be read must not hold up the hand it is in.
      onError: (_, _) {
        done = true;
        scheduleMicrotask(arrived);
      },
    );
    stream.addListener(listener);
  }
  final ImageStream stream;
  late final ImageStreamListener listener;
  bool done = false;
  void release() => stream.removeListener(listener);
}

// Where one hand is: how solid its front card is, how far it has risen into
// place, and how far the two behind it have fanned out.
typedef _Pose = ({double solid, double risen, double fan});

// Moves the hands. The chosen one rises over the last and then fans out, while
// the last folds back into its stack underneath. Choosing again in between
// carries on from wherever every card is.
class _Dealer {
  _Dealer(this.deal, _Act first) : chosen = first, order = [first] {
    // The first hand fans out from behind its front card.
    from[first] = (solid: 1, risen: 1, fan: 0);
  }
  final Animation<double> deal;
  _Act chosen;
  // From the bottom up.
  List<_Act> order;
  Map<_Act, _Pose> from = {};
  static const _away = (solid: 0.0, risen: 0.0, fan: 0.0);

  static double _part(double t, double begin, double end, Curve curve) =>
      curve.transform(((t - begin) / (end - begin)).clamp(0.0, 1.0));
  static const _out = Curves.easeOutCubic;
  // Opens a touch too far, then settles.
  static const _open = Cubic(.24, 1.22, .42, 1);

  _Pose pose(_Act act) {
    final was = from[act] ?? _away;
    final t = deal.value;
    double to(double begin, double end, double t) => begin + (end - begin) * t;
    if (act == chosen) {
      return (
        solid: to(was.solid, 1, _part(t, 0, .32, Curves.linear)),
        risen: to(was.risen, 1, _part(t, 0, .8, _out)),
        fan: to(was.fan, 1, _part(t, was.solid < 1 ? .3 : 0, 1, _open)),
      );
    }
    // Under the chosen card it stays solid until it is out of sight. Above it,
    // after a quick change of mind, it gives way instead.
    final above = order.indexOf(act) > order.indexOf(chosen);
    return (
      solid: above
          ? was.solid * (1 - _part(t, 0, .32, Curves.linear))
          : t < .62
          ? was.solid
          : 0,
      risen: to(was.risen, 0, _part(t, .1, .62, _out)),
      fan: to(was.fan, 0, _part(t, 0, .5, _out)),
    );
  }

  void turn(_Act next) {
    from = {for (final act in _Act.values) act: pose(act)};
    order = [
      for (final act in order)
        if (from[act]!.solid > 0) act,
    ];
    if (!order.contains(next)) order.add(next);
    chosen = next;
  }
}

// The tabs' photos, each three held like a hand of cards. Every hand stays
// mounted, and a deal only moves finished layers: nothing is built, laid out or
// decoded for it, and at most the arriving front card is blended.
class _Hand extends StatelessWidget {
  const _Hand(this.hands, this.cards, this.leading, {required this.size});
  final _Dealer hands;
  final Map<_Act, List<Media>> cards;
  final ValueListenable<_Act> leading;
  final Size size;
  // Pixels a photo is decoded at. The two tucked behind show little of
  // themselves.
  static int side(int place) => place == 0 ? 512 : 320;

  Widget card(BuildContext context, Widget? photo) {
    final c = context.ink;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: c.well,
        boxShadow: c == InkSet.dark
            ? null
            : [
                BoxShadow(
                  color: c.scrim.withValues(alpha: .1),
                  offset: const Offset(0, 6),
                  blurRadius: 18,
                ),
              ],
      ),
      // Keeps dark photos apart where they overlap.
      child: c == InkSet.dark
          ? DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: c.line),
              ),
              child: photo,
            )
          : photo,
    );
  }

  Widget tile(BuildContext context, Media m, int place) {
    final photo = MediaTile(
      m,
      size: side(place),
      radius: 22,
      duration: false,
      soft: place == 0,
    );
    if (place == 0) return photo;
    // The two behind sink towards the page, darker or paler with the theme.
    // It is part of the card's own picture, so a deal does not pay for it.
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: context.ink.veil,
      ),
      child: photo,
    );
  }

  @override
  Widget build(BuildContext context) {
    final places = <(_Act, int)>[];
    final children = <Widget>[];
    for (final MapEntry(key: act, value: photos) in cards.entries) {
      for (final (i, m) in photos.take(3).indexed) {
        places.add((act, i));
        children.add(
          KeyedSubtree(
            key: ValueKey('${act.name}-${m.scanKey}'),
            child: i > 0
                ? card(context, tile(context, m, i))
                : ValueListenableBuilder(
                    valueListenable: leading,
                    // Leaves with its edge, so no empty card stays behind.
                    child: card(context, tile(context, m, i)),
                    // The same photo can lead more than one hand.
                    builder: (_, lead, child) => MediaHero(
                      m,
                      dealt: lead == act,
                      origin: Origin.home,
                      viewed: false,
                      corner: 22,
                      flying: MediaTile(
                        m,
                        size: side(0),
                        duration: false,
                        soft: true,
                      ),
                      child: child!,
                    ),
                  ),
          ),
        );
      }
    }
    if (children.isEmpty) {
      return SizedBox.fromSize(size: size, child: card(context, null));
    }
    return SizedBox.fromSize(
      size: size,
      child: Flow(
        clipBehavior: Clip.none,
        delegate: _Dealt(hands, places),
        children: children,
      ),
    );
  }
}

class _Dealt extends FlowDelegate {
  _Dealt(this.hands, this.places)
    : super(repaint: Listenable.merge([hands.deal, dealMotion]));
  final _Dealer hands;
  final List<(_Act, int)> places;

  static Matrix4 _at(
    Offset pivot, {
    double x = 0,
    double y = 0,
    double degrees = 0,
    double scale = 1,
  }) => Matrix4.translationValues(pivot.dx + x, pivot.dy + y, 0)
    ..rotateZ(degrees * math.pi / 180)
    ..scaleByDouble(scale, scale, 1, 1)
    ..translateByDouble(-pivot.dx, -pivot.dy, 0, 1);

  @override
  void paintChildren(FlowPaintingContext context) {
    final size = context.size;
    // The two behind close up as they would in the deck, a little further away.
    final away = const Interval(
      0,
      .5,
      curve: Curves.easeOut,
    ).transform(dealMotion.value.clamp(0.0, 1.0));
    for (final act in hands.order) {
      final (:solid, :risen, :fan) = hands.pose(act);
      if (solid <= 0) continue;
      // Small enough while away to be covered by the card in place.
      final base = _at(
        size.center(Offset.zero),
        y: size.height * .025 * (1 - risen),
        degrees: 2 * (1 - risen),
        scale: .9 + .1 * risen,
      );
      for (final i in const [1, 2, 0]) {
        final child = places.indexOf((act, i));
        if (child < 0 || i > 0 && fan <= 0) continue;
        // Behind the page that is opening, which covers everything by now.
        if (i > 0 && dealMotion.value > .5) continue;
        final way = i == 1 ? -1 : 1;
        context.paintChild(
          child,
          opacity: solid,
          transform: i == 0
              ? base
              : base.multiplied(
                  _at(
                    size.bottomCenter(Offset.zero),
                    x: way * (34 - 14 * away) * fan,
                    degrees: way * (5.1 - 1.9 * away) * fan,
                    scale: .9 - .06 * away,
                  ),
                ),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Dealt old) =>
      old.hands != hands || !listEquals(old.places, places);
}

// How much has been reviewed, as a dial.
class _Ring extends StatelessWidget {
  const _Ring(this.value);
  final double value;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    // Nothing reads as finished until it is.
    int percent(double v) => v >= 1 ? 100 : math.min(99, (v * 100).round());
    return Semantics(
      label: '${percent(value)} percent reviewed',
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.clamp(0, 1)),
        duration: context.time(const Duration(milliseconds: 380)),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => CustomPaint(
          painter: _RingPainter(v, c.line, c.lime),
          child: SizedBox.square(
            dimension: 40,
            child: Center(
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.2,
                child: Text(
                  '${percent(v)}',
                  style: style(11, 650, c.text).tabular,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.value, this.track, this.color, {this.width = 2.8});
  final double value, width;
  final Color track, color;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    final area = (Offset.zero & size).deflate(width / 2);
    canvas.drawOval(area, pen..color = track);
    if (value > 0) {
      canvas.drawArc(
        area,
        -math.pi / 2,
        2 * math.pi * value,
        false,
        pen..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.track != track || old.color != color;
}

// The stage's main button. Its arrow leans forward while it is held.
class _Go extends StatefulWidget {
  const _Go(this.label, this.onTap);
  final String label;
  final VoidCallback? onTap;
  @override
  State<_Go> createState() => _GoState();
}

class _GoState extends State<_Go> {
  bool held = false;
  void hold(bool value) {
    if (held != value) setState(() => held = value);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final on = widget.onTap != null;
    return Listener(
      onPointerDown: (_) => hold(true),
      onPointerUp: (_) => hold(false),
      onPointerCancel: (_) => hold(false),
      child: Press(
        enabled: on,
        child: FilledButton(
          onPressed: widget.onTap,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            backgroundColor: c.lime,
            foregroundColor: c.contrast,
            disabledBackgroundColor: c.well,
            disabledForegroundColor: c.muted,
            textStyle: style(15, 600),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.label, maxLines: 1),
                const SizedBox(width: 9),
                AnimatedSlide(
                  offset: Offset(held && on ? 4 / 17 : 0, 0),
                  duration: context.time(Motion.press),
                  child: const Icon(LucideIcons.arrowRight, size: 17),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// A month or year as a square photo, with how much of it has been reviewed.
class GroupTile extends StatelessWidget {
  const GroupTile(this.items, this.s, {super.key, required this.title});
  final List<Media> items;
  final Sift s;
  final String title;

  // Room under the photo for the name and its progress.
  static double below(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return 8 +
        ((scaler.scale(15) + scaler.scale(13)) * 1.28 + 4).ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final n = s.reviewedIn(items);
    final number = NumberFormat.decimalPattern();
    // Sessions are named in full, so one started from Home is found again.
    final name = title.length == 4
        ? title
        : DateFormat.yMMMM().format(items.first.date);
    final resume = s.unfinished.any((r) => r.label == name);
    final done = n == items.length;
    final progress =
        '${resume ? "Resume · " : ""}${number.format(n)} of ${number.format(items.length)}';
    void open() => begin(context, s, name, items);
    return Semantics(
      button: true,
      label: '$name, $progress reviewed',
      onTap: open,
      excludeSemantics: true,
      child: Press(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: open,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Container(
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: c.line),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      MediaTile(
                        items.first,
                        size: 560,
                        radius: 16,
                        duration: false,
                      ),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: ReviewedRing(n, items.length),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style(15, 620, c.text),
              ),
              const SizedBox(height: 2),
              Text(
                done ? 'All reviewed' : progress,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style(13, 450, c.muted).tabular,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Reviewed photos as a thin ring on a dark disc, readable over any picture.
class ReviewedRing extends StatelessWidget {
  const ReviewedRing(this.reviewed, this.total, {super.key});
  final int reviewed, total;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final done = total > 0 && reviewed >= total;
    return DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle, color: c.scrim),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: total == 0 ? 0 : reviewed / total),
          duration: context.time(Motion.progress),
          curve: Curves.easeOutCubic,
          builder: (context, v, child) => CustomPaint(
            painter: _RingPainter(
              v,
              c.pick.withValues(alpha: .28),
              c.onMedia.lime,
            ),
            child: child,
          ),
          child: SizedBox.square(
            dimension: 34,
            child: Center(
              child: done
                  ? Icon(LucideIcons.check, size: 17, color: c.onMedia.lime)
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          NumberFormat.compact().format(reviewed),
                          textScaler: TextScaler.noScaling,
                          style: style(12, 650, c.pick).tabular,
                        ),
                      ),
                    ),
            ),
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

typedef _Matches = ({int count, int sets, int size, bool partial, bool busy});
String _found(_Matches m, String unit) {
  final n = unit.endsWith('set') ? m.sets : m.count;
  if (n == 0 && !m.busy) return m.partial ? 'None found so far' : 'None found';
  if (!m.partial) return tally(n, unit);
  return n == 0
      ? 'Scanning…'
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
  // Screenshots are known at once. A scan only reads what is on them.
  final groups = mode == SmartMode.screenshots
      ? [s.discovery.screens]
      : s.discovery.groups[mode]!.values;
  for (final group in groups) {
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
    busy: scan.busy(mode),
    partial: scan.busy(mode) || scan.error != null || scan.failed(mode) > 0,
  );
}

// One line of the savings ledger. Sizes line up down the right-hand side.
class _ModeRow extends StatelessWidget {
  const _ModeRow(this.s, this.mode);
  final Sift s;
  final SmartMode mode;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final found = _matches(s, mode);
    final scan = s.discovery;
    final checked = scan.progress(mode);
    final percent = checked == null || checked.total == 0
        ? null
        : math.min(99, 100 * checked.done ~/ checked.total);
    final missed = scan.failed(mode);
    final unit = switch (mode) {
      SmartMode.duplicates => 'exact set',
      SmartMode.similar => 'lookalike set',
      SmartMode.screenshots => 'item',
      SmartMode.blur => 'photo',
    };
    // Shots are all counted already, and only being sorted.
    final counted = mode == SmartMode.screenshots && found.count > 0;
    final status = !s.access
        ? 'Needs gallery access'
        : scan.error != null
        ? 'Scan stopped · Tap to try again'
        : found.busy
        ? [
            if (counted)
              tally(found.count, unit)
            else if (found.count > 0)
              _found(found, unit)
            else
              'Scanning…',
            if (percent != null) '$percent%',
          ].join(found.count > 0 ? ' · ' : ' ')
        : !found.partial || counted
        ? _found((
            count: found.count,
            sets: found.sets,
            size: found.size,
            partial: false,
            busy: false,
          ), unit)
        : checked != null && missed >= checked.total
        ? 'Could not be analysed'
        : '${_found((count: found.count, sets: found.sets, size: found.size, partial: false, busy: false), unit)} · ${tally(missed, 'file')} skipped';
    return Semantics(
      button: true,
      child: Press(
        child: InkWell(
          onTap: () => context.push('/smart', extra: mode),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.well,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(mode.icon, size: 17, color: c.text),
                  ),
                  space,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _name(mode),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style(15, 600, c.text),
                        ),
                        Text(
                          status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style(12.5, 450, c.muted).tabular,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _Savings(found.size, waiting: found.busy),
                  const SizedBox(width: 6),
                  _Scanning(
                    found.busy && scan.error == null && s.access
                        ? (percent ?? 0) / 100
                        : null,
                  ),
                  Icon(LucideIcons.chevronRight, size: 16, color: c.muted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// A photograph that opens the session it names.
class _Cover extends StatelessWidget {
  const _Cover({
    required this.title,
    required this.label,
    required this.detail,
    required this.none,
    required this.icon,
    required this.item,
    required this.open,
  });
  final String title, label, detail, none;
  final IconData icon;
  final Media? item;
  final VoidCallback open;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final photo = item;
    const radius = 18.0;
    if (photo == null) {
      return Well(
        radius: radius,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icon, size: 20, color: c.muted),
            Text(
              none,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: style(13.5, 500, c.muted),
            ),
          ],
        ),
      );
    }
    final seconds = photo.video ? photo.asset.duration : 0;
    return Semantics(
      button: true,
      label: '$label, $detail',
      onTap: open,
      excludeSemantics: true,
      child: Press(
        child: GestureDetector(
          onTap: open,
          child: Container(
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: c.line),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MediaTile(photo, size: 640, duration: false),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [.42, 1],
                        colors: [
                          Colors.black.withValues(alpha: 0),
                          Colors.black.withValues(alpha: .78),
                        ],
                      ),
                    ),
                  ),
                  if (seconds > 0)
                    Positioned(
                      top: 9,
                      right: 9,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          shape: const StadiumBorder(),
                          color: c.scrim,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          child: Text(
                            clock(seconds),
                            style: style(11.5, 650, c.pick).tabular,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 13,
                    right: 10,
                    bottom: 11,
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.4,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: style(15, 650, c.pick).copyWith(height: 1.2),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            detail,
                            // Counts matter here, so they take a second line
                            // rather than lose their end.
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: style(
                              12,
                              500,
                              c.pick.withValues(alpha: .86),
                            ).tabular,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuietHead extends StatelessWidget {
  const _QuietHead(this.title);
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
    child: Semantics(
      header: true,
      child: Text(title, style: style(13.5, 600, context.ink.muted)),
    ),
  );
}

// A small dial that fills as a category is scanned, and folds away after.
class _Scanning extends StatelessWidget {
  const _Scanning(this.share);
  final double? share;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    return Reveal(
      visible: share != null,
      sideways: true,
      child: Padding(
        padding: const EdgeInsets.only(right: 6),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: share ?? 1),
          duration: context.time(Motion.progress),
          curve: Curves.easeOutCubic,
          builder: (_, v, _) => CustomPaint(
            size: const Size.square(15),
            painter: _RingPainter(v, c.line, c.lime, width: 2),
          ),
        ),
      ),
    );
  }
}

// Waits quietly while a scan runs. The first result rises in and counts up, and
// later ones carry on from there.
class _Savings extends StatefulWidget {
  const _Savings(this.size, {this.waiting = false});
  final int size;
  // A dash would read as an answer while there is still none.
  final bool waiting;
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
              widget.waiting ? '' : '—',
              key: const ValueKey('none'),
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

// The label is never cut short. Where there is no room beside the control, it
// goes above.
class _SessionSize extends StatelessWidget {
  const _SessionSize(this.s);
  final Sift s;
  @override
  Widget build(BuildContext context) {
    final label = Text(
      'Session size',
      softWrap: false,
      style: style(14, 500, context.ink.muted),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final control = math.min(212.0, box.maxWidth * .62);
        final words = MediaQuery.textScalerOf(context).scale(88);
        if (words + 12 + control > box.maxWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [label, _SizePicker(s)],
          );
        }
        return Row(
          children: [
            Expanded(child: label),
            SizedBox(width: control, child: _SizePicker(s)),
          ],
        );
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
    const options = [25, 50, 100, 0];
    // A size from elsewhere shows as the nearest one below it.
    final index = s.limit == 0
        ? 3
        : options.lastIndexWhere((n) => n > 0 && n <= s.limit);
    // Keep the visual track slim inside a full-height touch target.
    return SizedBox(
      height: 48,
      child: Stack(
        children: [
          Positioned.fill(
            top: 7,
            bottom: 7,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: c.well,
              ),
              child: Padding(
                padding: const EdgeInsets.all(3),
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
                        // The sliding pill is the only answer to a tap.
                        splashFactory: NoSplash.splashFactory,
                        splashColor: Colors.transparent,
                        highlightColor: Colors.transparent,
                        hoverColor: Colors.transparent,
                        focusColor: Colors.transparent,
                        onTap: () {
                          if (s.flag('haptic', true)) {
                            HapticFeedback.selectionClick();
                          }
                          s.set('limit', n);
                        },
                        child: SizedBox(
                          height: 48,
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

const _featured = {
  'Recent',
  'Recent photos',
  'Large videos',
  'Recent · Today',
  'Recent · Last 7 days',
  'Recent · Last 30 days',
};

const _ranges = {1: 'Today', 7: 'Last 7 days', 30: 'Last 30 days'};

// Room for larger text, on top of a height made for the usual size.
double _extra(BuildContext context, double text) => math.max(
  0,
  MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4).scale(text) -
      text,
);

// The newest photos side by side, dealt out as they come. The first of them
// leads the way into the session.
class RecentPhotos extends StatefulWidget {
  const RecentPhotos(this.s, {super.key});
  final Sift s;
  @override
  State<RecentPhotos> createState() => _RecentPhotosState();
}

class _RecentPhotosState extends State<RecentPhotos>
    with SingleTickerProviderStateMixin {
  late final deal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  Sift get s => widget.s;
  int get days =>
      _ranges.containsKey(s.prefs['recentDays']) ? s.prefs['recentDays'] : 7;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.still) {
      deal.value = 1;
    } else if (deal.isDismissed && TickerMode.of(context)) {
      deal.forward();
    }
  }

  @override
  void dispose() {
    deal.dispose();
    super.dispose();
  }

  Future<void> pick() async {
    final now = days;
    final chosen = await choose(context, 'Recent photos', {
      for (final e in _ranges.entries)
        e.key:
            '${e.value} · ${NumberFormat.decimalPattern().format(s.recent(e.key).length)}',
    }, current: now);
    if (chosen == null || chosen == now || !mounted) return;
    if (s.flag('haptic', true)) HapticFeedback.selectionClick();
    await s.set('recentDays', chosen);
    if (mounted && !context.still) deal.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    const radius = 18.0;
    final range = _ranges[days]!;
    final label = 'Recent · $range';
    final under = s.unfinished.where((r) => r.label == label).firstOrNull;
    final items = under == null ? s.recent(days) : s.upcoming(under).toList();
    // With nothing left to sift it still shows what is newest.
    final strip = (items.isEmpty ? s.media : items).take(4).toList();
    final detail = under != null
        ? 'Resume · ${NumberFormat.decimalPattern().format(items.length)} left'
        : items.isNotEmpty
        ? '${tally(items.length, 'item')} to sift'
        : s.media.isEmpty
        ? 'No photos yet'
        : days == 1
        ? 'Nothing new to sift today'
        : 'Nothing new in the ${range.toLowerCase()}';
    void open() => items.isEmpty
        ? pick()
        : begin(
            context,
            s,
            label,
            items,
            from: items.first,
            origin: Origin.recent,
          );
    return SizedBox(
      height: 132 + _extra(context, 48),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Semantics(
            button: true,
            label: 'Sift recent photos, $range, $detail',
            onTap: s.media.isEmpty ? null : open,
            excludeSemantics: true,
            child: Press(
              enabled: s.media.isNotEmpty,
              child: GestureDetector(
                onTap: s.media.isEmpty ? null : open,
                child: Container(
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    border: Border.all(color: c.line),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(radius),
                    child: ColoredBox(
                      color: c.night,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final (i, m) in strip.indexed) ...[
                                if (i > 0) const SizedBox(width: 2),
                                Expanded(
                                  child: _dealt(
                                    i,
                                    MediaHero(
                                      m,
                                      key: ValueKey(m.key),
                                      dealt: i == 0 && items.isNotEmpty,
                                      origin: Origin.recent,
                                      viewed: false,
                                      child: MediaTile(
                                        m,
                                        size: 320,
                                        duration: false,
                                        soft: true,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [.25, 1],
                                colors: [
                                  Colors.black.withValues(alpha: 0),
                                  Colors.black.withValues(alpha: .8),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            left: 13,
                            right: 13,
                            bottom: 11,
                            child: MediaQuery.withClampedTextScaling(
                              maxScaleFactor: 1.4,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Sift recent photos',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: style(15, 650, c.pick),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    detail,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: style(
                                      12.5,
                                      500,
                                      c.pick.withValues(alpha: .86),
                                    ).tabular,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (s.media.isNotEmpty)
            Positioned(
              top: 0,
              right: 0,
              child: Semantics(
                button: true,
                label: 'Photos from: $range',
                onTap: pick,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: pick,
                  // Drawn 28 high inside a 48 high target.
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.fromLTRB(16, 9, 9, 9),
                    alignment: Alignment.topRight,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        shape: const StadiumBorder(),
                        color: c.scrim,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(11, 5, 8, 5),
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.4,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(range, style: style(12.5, 600, c.pick)),
                              const SizedBox(width: 4),
                              Icon(
                                LucideIcons.chevronDown,
                                size: 14,
                                color: c.pick,
                              ),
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
    );
  }

  // Slides into its place from the right, one after another.
  Widget _dealt(int i, Widget photo) => AnimatedBuilder(
    animation: deal,
    child: photo,
    builder: (_, child) => FractionalTranslation(
      translation: Offset(
        (1.1 + .5 * i) *
            (1 -
                Interval(
                  .09 * i,
                  .7 + .1 * i,
                  curve: Curves.easeOutCubic,
                ).transform(deal.value)),
        0,
      ),
      child: child,
    ),
  );
}

class CleanPage extends ConsumerWidget {
  const CleanPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = TickerMode.of(context)
        ? ref.watch(siftProvider)
        : ref.read(siftProvider);
    final c = context.ink;
    // Recent and Large videos already lead Home and this page.
    final started = s.unfinished
        .where((r) => !_featured.contains(r.label))
        .toList();
    final videos = s.large.where((m) => m.video).toList();
    final years = _years(s.memories);
    return SafeArea(
      bottom: false,
      child: SiftRefresh(
        onRefresh: () => reload(s),
        photos: s.media.take(3).where(s.isOpen).toList(),
        haptics: s.flag('haptic', true),
        builder: (context, physics) => ListView(
          key: const PageStorageKey('clean'),
          physics: physics,
          padding: EdgeInsets.only(bottom: context.navClearance),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Clean',
                        style: style(
                          28,
                          650,
                          c.text,
                        ).copyWith(letterSpacing: -.035 * 28),
                      ),
                    ),
                  ),
                  QueueButton(
                    s.marked,
                    () => context.push('/pending'),
                    weight: false,
                    soft: true,
                  ),
                  SettingsButton(haptics: s.flag('haptic', true)),
                ],
              ),
            ),
            ListenableBuilder(
              listenable: _whileVisible(context, s.discovery),
              builder: (context, _) => _Reclaimable(
                _savings(s),
                busy: SmartMode.values.any(s.discovery.busy),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: _SessionSize(s),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: SizedBox(
                height: 158 + _extra(context, 44),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _Cover(
                        title: 'Large videos',
                        label: 'Large videos',
                        detail:
                            '${bytes(videos.fold<int>(0, (n, m) => n + m.size))} · ${tally(videos.length, 'video')}',
                        none: 'No videos 50 MB+',
                        icon: LucideIcons.film,
                        item: videos.firstOrNull,
                        open: () => begin(context, s, 'Large videos', videos),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _Cover(
                        title: 'Forgotten\nmemories',
                        label: 'Forgotten memories',
                        detail: [
                          tally(s.memories.length, 'photo'),
                          ?years,
                        ].join(' · '),
                        none: 'No older memories yet',
                        icon: LucideIcons.clock,
                        item: s.memories.firstOrNull,
                        open: () =>
                            begin(context, s, 'Forgotten memories', s.memories),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: RecentPhotos(s),
            ),
            const _QuietHead('Smart clean'),
            Padding(
              padding: gutter,
              child: ListenableBuilder(
                listenable: _whileVisible(context, s.discovery),
                builder: (context, _) => Column(
                  children: [
                    const Divider(),
                    for (final mode in const [
                      SmartMode.duplicates,
                      SmartMode.similar,
                      SmartMode.screenshots,
                      SmartMode.blur,
                    ]) ...[_ModeRow(s, mode), const Divider()],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (started.isNotEmpty) ...[
              const _QuietHead('In progress'),
              _Index([
                for (final r in started)
                  (
                    icon: LucideIcons.play,
                    label: r.label,
                    value: '${r.count} / ${r.keys.length}',
                    open: () => openSession(context, s, r),
                  ),
              ]),
              const SizedBox(height: 20),
            ],
            const _QuietHead('Browse'),
            Padding(
              padding: gutter,
              child: Row(
                children: [
                  for (final (i, (icon, label, open)) in [
                    (
                      LucideIcons.calendarDays,
                      'Monthly',
                      () => context.push('/months', extra: false),
                    ),
                    (
                      LucideIcons.calendarRange,
                      'Yearly',
                      () => context.push('/months', extra: true),
                    ),
                  ].indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: Well(
                        radius: 13,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        onTap: open,
                        child: SizedBox(
                          height: 46,
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(icon, size: 16, color: c.text),
                                  const SizedBox(width: 7),
                                  Text(label, style: style(14, 600, c.text)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Leads the page with what a clean could free, rising as scans report.
class _Reclaimable extends StatelessWidget {
  const _Reclaimable(this.total, {required this.busy});
  final int total;
  final bool busy;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final big = style(
      34,
      600,
      c.text,
    ).copyWith(letterSpacing: -.04 * 34, height: 1.2).tabular;
    return Container(
      padding: gutter,
      alignment: Alignment.centerLeft,
      constraints: BoxConstraints(
        minHeight: MediaQuery.textScalerOf(context).scale(34) * 1.2,
      ),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: total.toDouble()),
        duration: context.time(Motion.storage),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => AnimatedSwitcher(
          duration: context.time(Motion.filter),
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.centerLeft,
            children: [...previous, ?current],
          ),
          child: v >= 1
              ? FittedBox(
                  key: const ValueKey('total'),
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    TextSpan(
                      text: bytes(v.round(), total < 1000000000 ? 1 : 2),
                      children: [
                        TextSpan(
                          text: '  reclaimable',
                          style: style(
                            14,
                            450,
                            c.muted,
                          ).copyWith(letterSpacing: 0),
                        ),
                      ],
                    ),
                    semanticsLabel: '${bytes(total, 1)} reclaimable',
                    maxLines: 1,
                    style: big,
                  ),
                )
              : Text(
                  busy ? 'Scanning gallery…' : 'Ready to clean',
                  key: ValueKey(busy),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style(18, 500, c.muted),
                ),
        ),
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
        leading: backControl(context, quiet: true),
        title: Text(widget.yearly ? 'Years' : 'Months'),
        actions: [
          RoundButton(
            quiet: true,
            tooltip: oldest ? 'Newest first' : 'Oldest first',
            icon: Icon(oldest ? LucideIcons.arrowUp : LucideIcons.arrowDown),
            onPressed: () => setState(() => oldest = !oldest),
          ),
          RoundButton(
            quiet: true,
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
            : LayoutBuilder(
                builder: (context, box) {
                  final columns = math.max(2, box.maxWidth ~/ 240);
                  final cell =
                      (box.maxWidth - 40 - 12 * (columns - 1)) / columns;
                  final years = <String, List<String>>{};
                  for (final k in keys) {
                    (years[widget.yearly ? '' : k.substring(0, 4)] ??= []).add(
                      k,
                    );
                  }
                  return CustomScrollView(
                    slivers: [
                      for (final MapEntry(key: year, value: list)
                          in years.entries) ...[
                        SliverToBoxAdapter(
                          child: year.isEmpty
                              ? const SizedBox(height: 12)
                              : Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    20,
                                    8,
                                    20,
                                    8,
                                  ),
                                  child: Semantics(
                                    header: true,
                                    child: Text(
                                      year,
                                      style: style(
                                        16,
                                        650,
                                        context.ink.text,
                                      ).tabular,
                                    ),
                                  ),
                                ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                          sliver: SliverGrid.builder(
                            itemCount: list.length,
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  crossAxisSpacing: 12,
                                  mainAxisSpacing: 16,
                                  mainAxisExtent:
                                      cell + GroupTile.below(context),
                                ),
                            itemBuilder: (context, i) {
                              final items = groups[list[i]]!;
                              return GroupTile(
                                items,
                                s,
                                key: ValueKey(list[i]),
                                title: widget.yearly
                                    ? list[i]
                                    : DateFormat.MMMM().format(
                                        items.first.date,
                                      ),
                              );
                            },
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
      ),
    );
  }
}
