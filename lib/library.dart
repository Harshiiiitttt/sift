import 'package:flutter/scheduler.dart' show Ticker;
import 'package:intl/intl.dart';
import 'package:photo_manager/photo_manager.dart' show AssetPathEntity;
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'design.dart';
import 'filters.dart';
import 'gallery.dart';
import 'icons.dart';
import 'media.dart';
import 'navigation.dart';
import 'scrubber.dart';
import 'store.dart';
import 'totals.dart';

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});
  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

// One way to arrange the library: true proportions, or even cells.
typedef _Plan = ({bool free, int columns});
// Part way between two arrangements, for a pinch or a change of layout.
typedef _Blend = ({_Plan from, _Plan to, double t});

// Where every photo goes. Neither its top edge nor [reach], the lowest edge up
// to and including it, ever moves up from one photo to the next.
abstract class _Places {
  Rect rect(int i);
  double reach(int i);
}

// Even cells. Two columns show taller, wider-spaced photos.
class _Cells implements _Places {
  _Cells(double width, this.columns) : gap = columns == 2 ? 4 : 3 {
    step = (width + gap) / columns;
    row = (step - gap) / (columns == 2 ? .8 : 1) + gap;
  }
  final int columns;
  final double gap;
  late final double step, row;
  @override
  Rect rect(int i) => Rect.fromLTWH(
    i % columns * step,
    i ~/ columns * row,
    step - gap,
    row - gap,
  );
  @override
  double reach(int i) => (i ~/ columns + 1) * row - gap;
}

// Each photo in its own proportions, in whichever column is shortest. Worked
// out once, so scrolling through thousands only searches the result.
class _Masonry implements _Places {
  _Masonry(List<Media> items, double width, int columns)
    : cell = (width - 2 * inset - gap * (columns - 1)) / columns,
      _column = Uint8List(items.length),
      _top = Float64List(items.length),
      _height = Float64List(items.length),
      _reach = Float64List(items.length) {
    final ends = List.filled(columns, 0.0);
    double lowest = 0;
    for (int i = 0; i < items.length; i++) {
      int at = 0;
      for (int k = 1; k < columns; k++) {
        if (ends[k] < ends[at]) at = k;
      }
      final a = items[i].asset;
      final w = a.orientatedWidth, h = a.orientatedHeight;
      // Very long or wide pictures are cropped a little to keep the rhythm.
      final ratio = w > 0 && h > 0 ? (w / h).clamp(.62, 1.68) : 1.0;
      _column[i] = at;
      _top[i] = ends[at];
      _height[i] = cell / ratio;
      lowest = math.max(lowest, _top[i] + _height[i]);
      _reach[i] = lowest;
      ends[at] = _top[i] + _height[i] + gap;
    }
  }
  static const gap = 6.0, inset = 14.0;
  final double cell;
  final Uint8List _column;
  final Float64List _top, _height, _reach;
  @override
  Rect rect(int i) => Rect.fromLTWH(
    inset + _column[i] * (cell + gap),
    _top[i],
    cell,
    _height[i],
  );
  @override
  double reach(int i) => _reach[i];
}

// Between two arrangements every photo is on a straight path from its place in
// one to its place in the other.
class _Layout extends SliverGridLayout {
  const _Layout(this.from, this.to, this.t, this.count);
  final _Places from, to;
  final double t;
  final int count;
  Rect rect(int i) =>
      t == 0 ? from.rect(i) : Rect.lerp(from.rect(i), to.rect(i), t)!;
  double reach(int i) =>
      t == 0 ? from.reach(i) : from.reach(i) * (1 - t) + to.reach(i) * t;

  // How many photos come before the first that fails [before].
  int _count(bool Function(int i) before) {
    int low = 0, high = count;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      before(mid) ? low = mid + 1 : high = mid;
    }
    return low;
  }

  @override
  int getMinChildIndexForScrollOffset(double offset) =>
      math.max(0, math.min(count - 1, _count((i) => reach(i) <= offset)));
  @override
  int getMaxChildIndexForScrollOffset(double offset) =>
      math.max(0, _count((i) => rect(i).top < offset) - 1);
  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    final r = rect(index);
    return SliverGridGeometry(
      scrollOffset: r.top,
      crossAxisOffset: r.left,
      mainAxisExtent: r.height,
      crossAxisExtent: r.width,
    );
  }

  @override
  double computeMaxScrollOffset(int childCount) =>
      childCount == 0 ? 0 : reach(math.min(childCount, count) - 1);

  // The photo at a point, or the nearest one to it.
  int at(Offset point) {
    int best = getMinChildIndexForScrollOffset(point.dy);
    double nearest = double.infinity;
    final last = getMaxChildIndexForScrollOffset(point.dy + 1);
    for (int i = best; i <= last; i++) {
      final r = rect(i);
      final dx = math.max(0.0, math.max(r.left - point.dx, point.dx - r.right));
      final dy = math.max(0.0, math.max(r.top - point.dy, point.dy - r.bottom));
      if (dx + dy < nearest) {
        nearest = dx + dy;
        best = i;
      }
    }
    return best;
  }
}

class _LayoutDelegate extends SliverGridDelegate {
  const _LayoutDelegate(this.blend, this.source, this.make);
  final _Blend blend;
  // Changes whenever the photos do.
  final Object source;
  final _Layout Function(double width) make;
  @override
  SliverGridLayout getLayout(SliverConstraints constraints) =>
      make(constraints.crossAxisExtent);
  @override
  bool shouldRelayout(_LayoutDelegate old) =>
      old.blend != blend || old.source != source;
}

class _LibraryPageState extends ConsumerState<LibraryPage>
    with TickerProviderStateMixin {
  // Showing the albums, or what is inside one of them.
  bool shelves = false;
  final filters = LibraryFilters();
  Set<String>? album;
  String title = '', search = '', order = 'Newest';
  final grid = GlobalKey();
  late final Ticker edge;
  @override
  void initState() {
    super.initState();
    edge = createTicker(autoScroll);
    backSteps[2] = back;
    (tabTops[2] ??= {}).add(scroll);
    settling = AnimationController(vsync: this)..addListener(resettle);
    regroup = AnimationController(vsync: this, value: 1);
  }

  // The arrangement at rest, and the one on the way to another, if any.
  _Plan plan = (free: true, columns: 2);
  _Blend? moving;
  _Blend get blend => moving ?? (from: plan, to: plan, t: 0);
  late final AnimationController settling;
  // The photos coming back into view after the filters change.
  late final AnimationController regroup;
  _Blend Function(double t) path = (_) => throw StateError('Not moving');
  final touches = <int, Offset>{};
  bool pinching = false;
  double pinchStart = 1, pinchColumns = 3;
  // The photo kept in place, and where on it and on the grid.
  int heldItem = 0;
  double heldShare = 0, heldAt = 0;

  // Placing thousands of photos is quick but not free, so keep the results
  // until the photos or the width change.
  Object source = const ();
  // Where each photo is in the list, worked out when the list has changed.
  Object? indexed;
  Map<String, int> _indexes = const {};
  Map<String, int> get indexes {
    if (indexed != source) {
      indexed = source;
      _indexes = {for (final (i, m) in visible.indexed) m.key: i};
    }
    return _indexes;
  }

  double placedWidth = 0;
  Object? placedFrom;
  final placed = <_Plan, _Places>{};
  _Places places(_Plan plan, double width) {
    if (placedFrom != source || placedWidth != width) {
      placed.clear();
      placedFrom = source;
      placedWidth = width;
    }
    return placed[plan] ??= plan.free
        ? _Masonry(visible, width, plan.columns)
        : _Cells(width, plan.columns);
  }

  _Layout layout(double width, [_Blend? at]) {
    final b = at ?? blend;
    return _Layout(
      places(b.from, width),
      places(b.to, width),
      b.t,
      visible.length,
    );
  }

  // Columns as one number, which a pinch can leave between two.
  double get columnsNow {
    final b = blend;
    return b.from.columns + (b.to.columns - b.from.columns) * b.t;
  }

  _Blend between(double columns) => (
    from: (free: plan.free, columns: columns.floor()),
    to: (free: plan.free, columns: columns.ceil()),
    t: columns - columns.floor(),
  );
  double get most => plan.free ? 3 : 5;

  void hold(Offset point) {
    final cells = layout(box!.size.width);
    final y = scroll.offset + point.dy;
    heldItem = cells.at(Offset(point.dx, y));
    final at = cells.rect(heldItem);
    heldShare = ((y - at.top) / at.height).clamp(0.0, 1.0);
    heldAt = point.dy;
  }

  void moveTo(_Blend next) {
    final b = box;
    if (b == null || !scroll.hasClients || visible.isEmpty) return;
    final cells = layout(b.size.width, next);
    final at = cells.rect(heldItem.clamp(0, visible.length - 1));
    final end =
        cells.computeMaxScrollOffset(visible.length) +
        context.navClearance -
        b.size.height;
    // Applied by the layout this rebuild causes, in the same frame.
    scroll.position.correctPixels(
      (at.top + heldShare * at.height - heldAt).clamp(0.0, math.max(0.0, end)),
    );
    setState(() => moving = next);
  }

  void resettle() =>
      moveTo(path(Curves.easeOutCubic.transform(settling.value)));

  // Runs along [path], then saves the arrangement it ends on.
  Future<void> settle(
    Sift s,
    _Plan end,
    int milliseconds,
    _Blend Function(double t) along,
  ) async {
    path = along;
    if (s.flag('haptic', true) && end != plan) HapticFeedback.selectionClick();
    settling.duration = context.time(Duration(milliseconds: milliseconds));
    try {
      await settling.forward(from: 0).orCancel;
      if (end.free == plan.free && end.columns != plan.columns) {
        await s.set(end.free ? 'libraryColumns' : 'grid', end.columns);
      }
      if (end.free != plan.free) {
        await s.set('libraryLayout', end.free ? 'dynamic' : 'square');
      }
    } on TickerCanceled {
      return;
    }
    // A new pinch owns the grid by now.
    if (mounted && !pinching && !settling.isAnimating) {
      setState(() => moving = null);
    }
  }

  void settleOn(Sift s, int columns) {
    final from = columnsNow;
    settle(
      s,
      (free: plan.free, columns: columns),
      180 + 80 * (columns - from).abs().round(),
      (t) => between(from + (columns - from) * t),
    );
  }

  // Changes the layout, or the number of columns when it is already in use.
  void arrange(Sift s, bool free) {
    if (moving != null || box == null || visible.isEmpty) return;
    hold(Offset.zero);
    if (free == plan.free) {
      settleOn(s, plan.columns >= most ? 2 : plan.columns + 1);
      return;
    }
    final from = plan;
    final to = (free: free, columns: _columns(s, free));
    settle(s, to, 360, (t) => (from: from, to: to, t: t));
  }

  static int _columns(Sift s, bool free) => free
      ? (s.prefs['libraryColumns'] as int? ?? 2).clamp(2, 3)
      : s.prefs['grid'] as int? ?? 3;

  void touch(PointerDownEvent e) {
    touches[e.pointer] = e.position;
    if (touches.length != 2 || finger != null || box == null) return;
    settling.stop();
    final [a, b] = touches.values.toList();
    pinching = true;
    pinchStart = math.max(24, (a - b).distance);
    pinchColumns = columnsNow;
    hold(box!.globalToLocal((a + b) / 2));
  }

  void pinch(PointerMoveEvent e) {
    if (!touches.containsKey(e.pointer)) return;
    touches[e.pointer] = e.position;
    if (!pinching || touches.length != 2) return;
    final [a, b] = touches.values.toList();
    heldAt = box!.globalToLocal((a + b) / 2).dy;
    moveTo(
      between(
        (pinchColumns * pinchStart / math.max(24, (a - b).distance)).clamp(
          2.0,
          most,
        ),
      ),
    );
  }

  void release(Sift s, PointerEvent e) {
    final had = touches.length;
    touches.remove(e.pointer);
    if (!pinching) return;
    if (had == 2) settleOn(s, columnsNow.round());
    // Taps and scrolls from these fingers are still being decided.
    if (touches.isEmpty) scheduleMicrotask(() => pinching = false);
  }

  // Tells the photos on screen, the bar above and the actions below apart from
  // the page, which does not change with each photo picked.
  final picks = Picks();
  void buzz() {
    if (ref.read(siftProvider).flag('haptic', true)) {
      HapticFeedback.selectionClick();
    }
  }

  Offset? finger;
  int? anchor, last;
  bool adding = true;
  List<Media> visible = const [];
  final original = <String>{};
  MediaTotals totals = MediaTotals();
  Duration? tick;
  // A long press is under way. Every tap ends one that never began.
  bool pressing = false;
  void stop() {
    if (!pressing) return;
    pressing = false;
    finger = null;
    anchor = last = null;
    original.clear();
    edge.stop();
    tick = null;
    if (mounted && picking) {
      // Also folds the header away, now that nothing is under the finger.
      setState(() {
        if (selected.isEmpty && !choosing) picking = false;
      });
    }
  }

  RenderBox? get box => grid.currentContext?.findRenderObject() as RenderBox?;
  void autoScroll(Duration time) {
    final b = box;
    if (finger == null || b == null || !scroll.hasClients) {
      stop();
      return;
    }
    final y = b.globalToLocal(finger!).dy;
    final bottom = b.size.height - context.navClearance;
    final speed = y < 60
        ? y - 60
        : y > bottom
        ? y - bottom
        : 0.0;
    final dt = (time - (tick ?? time)).inMicroseconds.clamp(0, 32000) / 1e6;
    tick = time;
    if (speed == 0) {
      edge.stop();
      tick = null;
      return;
    }
    final to = (scroll.offset + speed.clamp(-60, 60) * dt * 15).clamp(
      0.0,
      scroll.position.maxScrollExtent,
    );
    if (to != scroll.offset) {
      scroll.jumpTo(to);
      drag(finger!);
    }
  }

  void select(Media m, bool value) {
    if (value ? selected.add(m.key) : selected.remove(m.key)) {
      totals.change(m, value ? 1 : -1);
    }
  }

  void drag(Offset point, {bool start = false}) {
    final b = box;
    if (pinching || moving != null) return;
    if (b == null || !scroll.hasClients || visible.isEmpty) return;
    finger = point;
    final p = b.globalToLocal(point);
    final i = layout(
      b.size.width,
    ).at(Offset(p.dx, scroll.offset + p.dy.clamp(0.0, b.size.height - 1)));
    if (start) {
      pressing = true;
      anchor = i;
      last = null;
      original
        ..clear()
        ..addAll(selected);
      adding = !selected.contains(visible[i].key);
      // The only one of the whole gesture, however far the finger goes.
      buzz();
    }
    if (anchor == null) return;
    if (last != i) {
      final a = anchor!, old = last ?? a;
      for (int k = old < i ? old : i; k <= (old > i ? old : i); k++) {
        final m = visible[k];
        select(m, (k - a) * (k - i) <= 0 ? adding : original.contains(m.key));
      }
      last = i;
      start || !picking ? setState(() => picking = true) : picks.changed();
    }
    if (!edge.isActive &&
        (p.dy < 60 || p.dy > b.size.height - context.navClearance)) {
      edge.start();
    }
  }

  int revision = -1;
  final selected = <String>{};
  bool loading = false;
  bool _picking = false;
  // Picking was asked for, so it lasts with nothing picked.
  bool choosing = false;
  // The search field is open.
  bool searching = false;
  bool get picking => _picking;
  // The tab bar makes way for this page's own actions.
  set picking(bool value) {
    _picking = value;
    if (!value) choosing = false;
    selecting.value = value;
  }

  final input = TextEditingController();
  final scroll = ScrollController();
  final scrubbed = Stopwatch();
  // Undoes the latest way this page was narrowed, if there is one.
  bool back() {
    if (picking) {
      clear();
    } else if (album != null) {
      openShelves();
    } else if (searching) {
      closeSearch();
    } else if (!filters.isEmpty) {
      toggleFilter(filters.on.last);
    } else if (shelves) {
      showAll();
    } else {
      return false;
    }
    return true;
  }

  void openSearch() {
    setState(() => searching = true);
    // Once the field is there to take it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) typing.requestFocus();
    });
  }

  void closeSearch() {
    typing.unfocus();
    setState(() {
      if (search.isNotEmpty) reset();
      searching = false;
      search = '';
      input.clear();
    });
  }

  final typing = FocusNode();
  @override
  void dispose() {
    backSteps.remove(2);
    tabTops[2]?.remove(scroll);
    typing.dispose();
    if (picking) {
      // The tab bar cannot rebuild while this page is being removed.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => selecting.value = false,
      );
    }
    settling.dispose();
    regroup.dispose();
    picks.dispose();
    edge.dispose();
    input.dispose();
    strip.dispose();
    scroll.dispose();
    super.dispose();
  }

  void reset() {
    totals = MediaTotals();
    selected.clear();
    picking = false;
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  final strip = ScrollController();
  void rewind() {
    if (!strip.hasClients || strip.offset == 0) return;
    if (context.still) {
      strip.jumpTo(0);
    } else {
      strip.animateTo(0, duration: Motion.filter, curve: Curves.easeOutCubic);
    }
  }

  void leave(bool toShelves) {
    setState(() {
      reset();
      shelves = toShelves;
      filters.clear();
      album = null;
      searching = false;
      search = '';
      input.clear();
    });
    rewind();
  }

  void showAll() => leave(false);
  void openShelves() {
    leave(true);
    openAlbums();
  }

  void toggleFilter(LibraryFilter f) => refilter(() {
    // The covers have nothing to filter, so look through the photos instead.
    if (shelves && album == null) shelves = false;
    filters.toggle(f);
  });

  // Changes what is shown, and stays with the photo at the top when it is still
  // there, or with the next one that is.
  void refilter(VoidCallback change) {
    final s = ref.read(siftProvider);
    final b = box;
    final old = visible;
    final away = scroll.hasClients && old.isNotEmpty && b != null
        ? scroll.offset
        : 0.0;
    int top = 0;
    double into = 0;
    if (away > 0) {
      final cells = layout(b!.size.width);
      top = cells.at(Offset(1, away));
      into = away - cells.rect(top).top;
    }
    setState(change);
    rewind();
    if (!context.still) {
      regroup
        ..duration = Motion.regroup
        ..forward(from: 0);
    }
    if (away <= 0) return;
    final next = current(s);
    if (next.isEmpty) return;
    final places = {for (final (i, m) in next.indexed) m.key: i};
    int? at;
    for (int i = top; i < old.length && at == null; i++) {
      at = places[old[i].key];
    }
    visible = next;
    source = (next, next.length, s.revision);
    final cells = layout(b!.size.width);
    final end =
        cells.computeMaxScrollOffset(next.length) +
        context.navClearance -
        b.size.height;
    // Applied by the layout this rebuild causes, in the same frame.
    scroll.position.correctPixels(
      at == null
          ? 0
          : (cells.rect(at).top + into).clamp(0.0, math.max(0.0, end)),
    );
  }

  Future<void> openAlbums() async {
    setState(() => loading = true);
    try {
      await ref.read(siftProvider).loadAlbums();
    } catch (_) {
      if (mounted) say(context, 'Could not load albums.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  // The same list until something about it changes, so its places are kept too.
  Object? listed;
  List<Media> list = const [];
  List<Media> current(Sift s) {
    final now = (s, s.version, album, search, filters.on.join(), order);
    if (listed != now) {
      listed = now;
      list = filtered(s);
    }
    return list;
  }

  List<Media> filtered(Sift s) {
    if (album == null &&
        search.isEmpty &&
        filters.isEmpty &&
        order == 'Newest') {
      return s.media;
    }
    final fits = filters.test(s);
    final items = [
      for (final m in s.media)
        if ((album == null || album!.contains(m.key)) &&
            fits(m) &&
            (search.isEmpty || m.searchText.contains(search)))
          m,
    ];
    if (order == 'Largest') items.sort((a, b) => b.size.compareTo(a.size));
    if (order == 'Oldest') return items.reversed.toList();
    if (filters.has(LibraryFilter.reviewed) && order == 'Newest') {
      items.sort((a, b) => s.reviews[b.key]!.compareTo(s.reviews[a.key]!));
    }
    return items;
  }

  void clear() => setState(() {
    picking = false;
    totals = MediaTotals();
    selected.clear();
  });

  // Album lists are replaced when the gallery changes, and their cards reload.
  final faces = Map<AssetPathEntity, Future<_Face>>.identity();
  Future<_Face> face(Sift s, AssetPathEntity path) => faces[path] ??= () async {
    try {
      final (:cover, :count) = await s.gallery.face(path);
      return (
        cover: cover == null
            ? null
            : s.byKey[version(cover)] ?? Media(cover, 0),
        count: count,
      );
    } catch (_) {
      return (cover: null, count: null);
    }
  }();

  Future<void> openAlbum(Sift s, AssetPathEntity path) async {
    setState(() => loading = true);
    try {
      final keys = await s.gallery.album(path);
      if (mounted && shelves) {
        setState(() {
          album = keys;
          title = path.name;
          searching = false;
          search = '';
          input.clear();
        });
      }
    } catch (_) {
      if (mounted) say(context, 'This album is unavailable.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> lock(Sift s, AssetPathEntity path) async {
    final locked = s.protectedAlbums.contains(path.id);
    if (s.flag('haptic', true)) HapticFeedback.selectionClick();
    try {
      await s.protect(path, !locked);
      if (mounted) {
        say(
          context,
          locked
              ? '${path.name} is no longer protected.'
              : '${path.name} is protected and stays out of cleanup.',
        );
      }
    } catch (_) {
      if (mounted) say(context, 'This album is unavailable.');
    }
  }

  void manageLocks() => showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    sheetAnimationStyle: context.transition,
    builder: (_) => Consumer(
      builder: (context, ref, _) {
        final s = ref.watch(siftProvider);
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: gutter,
                child: Text('Protected albums', style: style(21, 650)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Text(
                  'Photos in a protected album stay out of every cleanup.',
                  style: style(14, 480, context.ink.muted),
                ),
              ),
              for (final path in s.albums)
                ListTile(title: Text(path.name), trailing: AlbumLock(s, path)),
            ],
          ),
        );
      },
    ),
  );

  Future<void> pickSort() async {
    final result = await choose(context, 'Sort by', {
      'Newest': filters.has(LibraryFilter.reviewed)
          ? 'Recently reviewed'
          : 'Newest first',
      'Oldest': 'Oldest first',
      'Largest': 'Largest first',
    }, current: order);
    if (mounted && result != null) {
      setState(() {
        reset();
        order = result;
      });
    }
  }

  void toggle(Media m) {
    buzz();
    select(m, !selected.contains(m.key));
    final now = selected.isNotEmpty || choosing;
    now != picking ? setState(() => picking = now) : picks.changed();
  }

  Future<void> act(Sift s, Decision action) async {
    final removeStars =
        action == Decision.star && selected.every(s.favourites.contains);
    if (action == Decision.star) {
      await s.favourite(
        selected.map((k) => s.byKey[k]).whereType<Media>(),
        !removeStars,
      );
    } else {
      await s.decide({
        for (final k in selected)
          if (s.byKey[k] != null) s.byKey[k]!: action,
      });
    }
    if (!mounted) return;
    clear();
    say(context, switch (action) {
      Decision.star =>
        removeStars ? 'Removed from favourites.' : 'Saved to Sift favourites.',
      Decision.keep => 'Kept in your gallery.',
      Decision.trash => 'Marked for review. No files deleted.',
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = TickerMode.of(context)
        ? ref.watch(siftProvider)
        : ref.read(siftProvider);
    final albums = shelves && album == null;
    final items = albums
        ? <Media>[]
        : finger != null && revision == s.revision
        ? visible
        : current(s);
    final free = s.prefs['libraryLayout'] != 'square';
    if (revision != s.revision) {
      revision = s.revision;
      if (finger != null) {
        finger = null;
        anchor = last = null;
        edge.stop();
        tick = null;
      }
      selected.removeWhere((key) => !s.byKey.containsKey(key));
      totals = MediaTotals(selected.map((k) => s.byKey[k]).whereType<Media>());
    }
    visible = items;
    plan = (free: free, columns: _columns(s, free));
    source = (items, items.length, s.revision);
    final folders = s.albums
        .where((p) => p.name.toLowerCase().contains(search))
        .toList();
    // The header stays while a finger is selecting, so photos do not move from
    // under it. It folds away once the finger lifts.
    final folded = picking && finger == null;
    return Stack(
      fit: StackFit.expand,
      children: [
        SafeArea(
          bottom: false,
          child: Column(
            children: [
              Stack(
                alignment: Alignment.topCenter,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(end: folded ? 0 : 1),
                    duration: context.time(Motion.filter),
                    curve: Curves.easeOutCubic,
                    child: chrome(s, albums, folders, items),
                    builder: (_, v, child) => v == 0
                        ? const SizedBox.shrink()
                        : ClipRect(
                            child: Align(
                              alignment: Alignment.topCenter,
                              heightFactor: v,
                              child: Opacity(opacity: v, child: child),
                            ),
                          ),
                  ),
                  if (picking)
                    ListenableBuilder(
                      listenable: picks,
                      builder: (_, _) => selectionBar(items),
                    ),
                ],
              ),
              if (items.isNotEmpty) month(s, items),
              if (s.loading || loading) const LinearProgressIndicator(),
              Expanded(
                child: albums
                    ? covers(s, folders)
                    : items.isEmpty
                    ? SingleChildScrollView(
                        child: Message(
                          'No matches',
                          filters.on.length == 1 &&
                                  filters.has(LibraryFilter.stars)
                              ? 'Favourite items by swiping up in a session.'
                              : filters.on.length > 1
                              ? 'Nothing here fits every filter.'
                              : 'Try another search or filter.',
                          action: filters.isEmpty
                              ? null
                              : TextButton(
                                  onPressed: () => refilter(filters.clear),
                                  child: Text(
                                    filters.on.length > 1
                                        ? 'Clear all filters'
                                        : 'Clear filter',
                                  ),
                                ),
                        ),
                      )
                    : AnimatedBuilder(
                        animation: regroup,
                        child: photos(s, items),
                        builder: (_, child) {
                          final t = Curves.easeOutCubic.transform(
                            regroup.value,
                          );
                          // The photos that stay never quite leave.
                          return Opacity(
                            opacity: .45 + .55 * t,
                            child: Transform.translate(
                              offset: Offset(0, 8 * (1 - t)),
                              child: child,
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: IgnorePointer(
            ignoring: !picking,
            child: AnimatedSwitcher(
              duration: context.time(Motion.sheet),
              reverseDuration: context.time(Motion.filter),
              // Springs up from the edge in place of the tab bar.
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: animation.drive(
                    Tween(
                      begin: const Offset(0, .5),
                      end: Offset.zero,
                    ).chain(CurveTween(curve: Curves.easeOutBack)),
                  ),
                  child: child,
                ),
              ),
              child: picking
                  ? ListenableBuilder(
                      listenable: picks,
                      builder: (_, _) => _Actions(
                        removeStars:
                            selected.isNotEmpty &&
                            selected.every(s.favourites.contains),
                        act: selected.isEmpty ? null : (d) => act(s, d),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ],
    );
  }

  Widget chrome(
    Sift s,
    bool albums,
    List<AssetPathEntity> folders,
    List<Media> items,
  ) {
    final c = context.ink;
    final locked = folders.where((p) => s.protectedAlbums.contains(p.id));
    return Column(
      children: [
        Visibility(
          visible: !picking,
          maintainState: true,
          maintainAnimation: true,
          maintainSize: true,
          child: Padding(
            padding: EdgeInsets.fromLTRB(album == null ? 20 : 8, 8, 12, 4),
            child: Row(
              children: [
                if (album != null)
                  RoundButton(
                    quiet: true,
                    tooltip: 'Albums',
                    icon: const SiftIcon(Glyph.back),
                    onPressed: openShelves,
                  ),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: album == null
                        ? FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'Library',
                              style: style(28, 650, c.text),
                            ),
                          )
                        : Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style(22, 650, c.text),
                          ),
                  ),
                ),
                RoundButton(
                  quiet: true,
                  tooltip: searching ? 'Close search' : 'Search',
                  icon: Icon(searching ? LucideIcons.x : LucideIcons.search),
                  onPressed: searching ? closeSearch : openSearch,
                ),
                if (albums)
                  RoundButton(
                    quiet: true,
                    tooltip: 'Protected albums',
                    icon: const Icon(LucideIcons.shield),
                    onPressed: folders.isEmpty ? null : manageLocks,
                  )
                else ...[
                  RoundButton(
                    quiet: true,
                    dot: order != 'Newest',
                    tooltip: 'Sort',
                    icon: const Icon(LucideIcons.arrowUpDown),
                    onPressed: pickSort,
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: c.lime,
                      disabledForegroundColor: c.muted,
                      minimumSize: const Size(44, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      textStyle: style(14, 600),
                    ),
                    onPressed: items.isEmpty
                        ? null
                        : () => setState(() {
                            picking = true;
                            choosing = true;
                          }),
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.4,
                      child: const Text('Select', maxLines: 1),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        // Out of reach while a drag is selecting photos below.
        IgnorePointer(
          ignoring: picking,
          child: ExcludeSemantics(
            excluding: picking,
            child: Opacity(
              opacity: picking ? .4 : 1,
              child: Column(
                children: [
                  Reveal(
                    visible: searching,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                      child: searchField(albums),
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    controller: strip,
                    padding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
                    child: chips(s),
                  ),
                  if (albums)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${tally(folders.length, 'album')}${locked.isEmpty ? "" : " · ${locked.length} protected"}',
                          style: style(13, 500, c.muted).tabular,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // What is on comes straight after All, where it can always be seen.
  Widget chips(Sift s) {
    void tick() {
      if (s.flag('haptic', true)) HapticFeedback.selectionClick();
    }

    final on = filters.on;
    final none = on.isEmpty && !shelves;
    Widget chip(LibraryFilter f) => LibraryChip(
      key: ValueKey(f),
      f.label,
      selected: filters.has(f),
      onTap: () {
        tick();
        toggleFilter(f);
      },
    );
    final shelf = LibraryChip(
      key: const ValueKey('albums'),
      'Albums',
      selected: shelves,
      onTap: () {
        tick();
        shelves ? showAll() : openShelves();
      },
    );
    return GlidingRow(
      children: [
        LibraryChip(
          key: const ValueKey('all'),
          'All',
          selected: none,
          removable: false,
          onTap: () {
            if (none) return;
            tick();
            shelves ? showAll() : refilter(filters.clear);
          },
        ),
        if (shelves) shelf,
        for (final f in on) chip(f),
        // Always in the row, so that it can fold in and out.
        _ClearAll(
          key: const ValueKey('clear'),
          shown: on.length > 1,
          onTap: () {
            tick();
            refilter(filters.clear);
          },
        ),
        for (final f in LibraryFilter.values)
          if (!filters.has(f)) chip(f),
        if (!shelves) shelf,
      ],
    );
  }

  Widget searchField(bool albums) {
    final c = context.ink;
    OutlineInputBorder edge(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(30),
      borderSide: BorderSide(color: color, width: 1.5),
    );
    return TextField(
      controller: input,
      focusNode: typing,
      onChanged: (value) => setState(() {
        reset();
        search = value.trim().toLowerCase();
      }),
      style: style(15, 500, c.text),
      decoration: InputDecoration(
        filled: true,
        fillColor: c.well,
        enabledBorder: edge(Colors.transparent),
        focusedBorder: edge(c.lime),
        prefixIcon: Icon(LucideIcons.search, size: 18, color: c.muted),
        hintText: albums
            ? 'Search albums'
            : filters.on.length == 1
            ? 'Search ${filters.on.single.label.toLowerCase()}'
            : !filters.isEmpty
            ? 'Search filtered items'
            : 'Search photos & albums',
        hintStyle: style(15, 480, c.muted),
        isDense: true,
        constraints: const BoxConstraints(minHeight: 44),
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
      ),
    );
  }

  Widget selectionBar(List<Media> items) {
    final c = context.ink;
    return Container(
      constraints: const BoxConstraints(minHeight: 54),
      padding: const EdgeInsets.only(left: 8, right: 12),
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          RoundButton(
            quiet: true,
            tooltip: 'Cancel',
            icon: const Icon(LucideIcons.x),
            onPressed: clear,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${selected.length} selected',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style(16, 650, c.text).tabular,
                ),
                Text(
                  selected.isEmpty
                      ? 'Tap photos, or hold and drag'
                      : '${totals.types} · ${totals.weight}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style(13, 480, c.muted).tabular,
                ),
              ],
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: c.lime,
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              textStyle: style(14, 600),
            ),
            onPressed: () => setState(() {
              for (final m in items) {
                select(m, true);
              }
            }),
            child: const Text('Select all'),
          ),
        ],
      ),
    );
  }

  Widget month(Sift s, List<Media> items) {
    final c = context.ink;
    final narrow = MediaQuery.sizeOf(context).width < 360;
    final name = narrow ? DateFormat.yMMM() : DateFormat.yMMMM();
    return LayoutBuilder(
      builder: (context, page) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 14, 4),
        child: Row(
          children: [
            Expanded(
              child: ListenableBuilder(
                listenable: scroll,
                builder: (context, _) {
                  final at = scroll.hasClients && scroll.position.hasPixels
                      ? layout(
                          page.maxWidth,
                        ).getMinChildIndexForScrollOffset(scroll.offset)
                      : 0;
                  return Row(
                    children: [
                      Flexible(
                        child: Text(
                          name.format(
                            items[at.clamp(0, items.length - 1)].date,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style(15.5, 650, c.text),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        NumberFormat.decimalPattern().format(items.length),
                        semanticsLabel: tally(items.length, 'item'),
                        style: style(13, 500, c.muted).tabular,
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 88,
              child: SlideSwitch(
                const ['Dynamic masonry layout', 'Square grid layout'],
                // Moves at once, ahead of the photos.
                (moving == null ? plan : blend.to).free ? 0 : 1,
                (i) => arrange(s, i == 0),
                icons: const [
                  SiftIcon(Glyph.bento),
                  Icon(LucideIcons.layoutGrid),
                ],
                height: 32,
                size: 15,
                iconsOnly: true,
                hint: 'Tap again to change the number of columns',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget covers(Sift s, List<AssetPathEntity> folders) {
    if (folders.isEmpty) {
      return loading
          ? const SizedBox.shrink()
          : SingleChildScrollView(
              child: Message(
                search.isEmpty ? 'No albums' : 'No matches',
                search.isEmpty
                    ? 'Albums on this device will appear here.'
                    : 'Try another search.',
              ),
            );
    }
    final scaler = MediaQuery.textScalerOf(context);
    final names = 8 + (scaler.scale(15) + scaler.scale(13)) * 1.3 + 2;
    final locked = s.protectedAlbums;
    return LayoutBuilder(
      builder: (context, box) => GridView.builder(
        padding: EdgeInsets.fromLTRB(20, 4, 20, context.navClearance),
        itemCount: folders.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 10,
          mainAxisSpacing: 14,
          mainAxisExtent: (box.maxWidth - 50) / 2 + names,
        ),
        itemBuilder: (context, i) {
          final path = folders[i];
          return _AlbumCard(
            path.name,
            face(s, path),
            key: ValueKey(path.id),
            locked: locked.contains(path.id),
            open: loading ? null : () => openAlbum(s, path),
            lock: () => lock(s, path),
          );
        },
      ),
    );
  }

  Widget photos(Sift s, List<Media> items) {
    final c = context.ink;
    final side = plan.columns == 2 ? 560 : 320;
    final now = blend;
    double corner(_Plan p) => p.free
        ? 14
        : p.columns == 2
        ? 11
        : 7;
    final radius =
        corner(now.from) + (corner(now.to) - corner(now.from)) * now.t;
    // Edges keep dark photos apart where they sit close in their own shapes.
    final edged = (now.from.free ? 1 - now.t : 0.0) + (now.to.free ? now.t : 0);
    return DateScrubber(
      controller: scroll,
      moving: scrubbed,
      enabled: items.length >= 60,
      bottom: context.navClearance,
      label: (offset, width) {
        final at = layout(width).getMinChildIndexForScrollOffset(offset);
        final m = items[at.clamp(0, items.length - 1)];
        return order == 'Largest' ? m.weight : DateFormat.yMMM().format(m.date);
      },
      child: Listener(
        onPointerDown: touch,
        onPointerMove: pinch,
        onPointerUp: (e) => release(s, e),
        onPointerCancel: (e) => release(s, e),
        child: GestureDetector(
          key: grid,
          onLongPressStart: (d) => drag(d.globalPosition, start: true),
          onLongPressMoveUpdate: (d) => drag(d.globalPosition),
          onLongPressEnd: (_) => stop(),
          onLongPressCancel: stop,
          child: GridView.builder(
            padding: EdgeInsets.only(bottom: context.navClearance),
            controller: scroll,
            physics: ScrubPhysics(scrubbed, held: () => pinching),
            itemCount: items.length,
            // Photos that stay keep their picture when others come and go.
            findChildIndexCallback: (key) =>
                indexes[(key as ValueKey<String>).value],
            gridDelegate: _LayoutDelegate(now, source, layout),
            itemBuilder: (context, i) {
              final m = items[i];
              final trash = s.states[m.key] == Decision.trash;
              // The same widget for as long as the photo is, whether or not it
              // is picked.
              final photo = MediaHero(
                m,
                child: MediaTile(m, radius: radius, size: side),
              );
              return Pickable(
                key: ValueKey(m.key),
                picks: picks,
                picked: () => selected.contains(m.key),
                builder: (context, active, flipped) => Semantics(
                  label: m.title,
                  onLongPress: () => toggle(m),
                  selected: active,
                  button: true,
                  child: GestureDetector(
                    onTap: () => pinching
                        ? null
                        : picking
                        ? toggle(m)
                        : preview(
                            context,
                            m,
                            size: side,
                            items: items,
                            initialIndex: i,
                          ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Shows around a selected photo as it shrinks.
                        DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(radius),
                            color: c.mat,
                          ),
                        ),
                        AnimatedScale(
                          scale: active ? pickedScale : 1,
                          duration: context.time(Motion.pick),
                          curve: Curves.easeOutCubic,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              photo,
                              if (edged > 0)
                                IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(
                                        radius,
                                      ),
                                      border: Border.all(
                                        color: c.line.withValues(alpha: edged),
                                      ),
                                    ),
                                  ),
                                ),
                              PickEdge(active, color: c.lime, radius: radius),
                            ],
                          ),
                        ),
                        if (!picking && (trash || s.favourites.contains(m.key)))
                          Positioned(
                            right: 5,
                            top: 5,
                            child: CircleAvatar(
                              radius: 12,
                              backgroundColor: c.scrim,
                              child: Icon(
                                trash ? LucideIcons.trash2 : Icons.favorite,
                                size: 15,
                                color: trash ? c.onMedia.coral : c.onMedia.gold,
                              ),
                            ),
                          ),
                        if (!picking && s.isProtected(m))
                          const Positioned(left: 5, top: 5, child: LockBadge()),
                        if (picking)
                          Positioned(
                            right: 5,
                            top: 5,
                            child: PickMark(active, pop: flipped),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

typedef _Face = ({Media? cover, int? count});

class _ClearAll extends StatelessWidget {
  const _ClearAll({super.key, required this.shown, required this.onTap});
  final bool shown;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: shown ? 1 : 0),
    duration: context.time(Motion.chip),
    curve: Curves.easeOutCubic,
    child: QuietAction('Clear all', onTap, size: 13.5),
    builder: (_, t, child) => t == 0
        ? const SizedBox.shrink()
        : ClipRect(
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: t,
              child: Opacity(opacity: t, child: child),
            ),
          ),
  );
}

// Takes the tab bar's place while photos are picked.
class _Actions extends StatelessWidget {
  const _Actions({required this.removeStars, required this.act});
  final bool removeStars;
  final ValueChanged<Decision>? act;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        6,
        16,
        MediaQuery.viewPaddingOf(context).bottom.clamp(12, double.infinity),
      ),
      child: Center(
        heightFactor: 1,
        child: NavCapsule(
          child: Material(
            type: MaterialType.transparency,
            child: Row(
              children: [
                for (final (action, name, label, icon, color) in [
                  (Decision.keep, 'Keep', 'Keep', LucideIcons.check, c.lime),
                  (
                    Decision.star,
                    removeStars ? 'Unfavourite' : 'Favourite',
                    removeStars ? 'Unfav' : 'Fav',
                    removeStars ? Icons.favorite : LucideIcons.heart,
                    c.text,
                  ),
                  (
                    Decision.trash,
                    'Mark for deletion',
                    'Mark',
                    LucideIcons.trash2,
                    c.dangerText,
                  ),
                ])
                  Expanded(
                    child: Tooltip(
                      message: name,
                      excludeFromSemantics: true,
                      child: Semantics(
                        button: true,
                        enabled: act != null,
                        label: name,
                        excludeSemantics: true,
                        onTap: act == null ? null : () => act!(action),
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: act == null ? null : () => act!(action),
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(icon, size: 19, color: color),
                                  const SizedBox(width: 8),
                                  Text(label, style: style(15, 600, color)),
                                ],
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
      ),
    );
  }
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard(
    this.name,
    this.face, {
    super.key,
    required this.locked,
    required this.open,
    required this.lock,
  });
  final String name;
  final Future<_Face> face;
  final bool locked;
  final VoidCallback? open;
  final VoidCallback lock;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    return FutureBuilder<_Face>(
      future: face,
      builder: (context, snap) {
        final cover = snap.data?.cover, count = snap.data?.count;
        final items = count == null ? '' : tally(count, 'item');
        return Semantics(
          button: true,
          label: [name, items, if (locked) 'protected'].join(', '),
          onTap: open,
          onLongPress: lock,
          onLongPressHint: locked ? 'stop protecting' : 'protect',
          excludeSemantics: true,
          child: Press(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: open,
              onLongPress: lock,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(
                    aspectRatio: 1,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (cover != null)
                          MediaTile(
                            cover,
                            size: 560,
                            radius: 14,
                            duration: false,
                          )
                        else
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: c.well,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: snap.hasData
                                ? Icon(
                                    LucideIcons.images,
                                    size: 28,
                                    color: c.muted,
                                  )
                                : null,
                          ),
                        if (locked)
                          Positioned(
                            top: 8,
                            right: 8,
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                shape: const StadiumBorder(),
                                color: c.scrim,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      LucideIcons.lock,
                                      size: 12,
                                      color: c.onMedia.text,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      'Locked',
                                      style: style(11.5, 600, c.onMedia.text),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style(15, 600, c.text),
                  ),
                  Text(
                    items,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style(13, 480, c.muted).tabular,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class AlbumLock extends StatefulWidget {
  const AlbumLock(this.s, this.album, {super.key});
  final Sift s;
  final AssetPathEntity album;
  @override
  State<AlbumLock> createState() => _AlbumLockState();
}

class _AlbumLockState extends State<AlbumLock> {
  bool busy = false;
  @override
  Widget build(BuildContext context) {
    final locked = widget.s.protectedAlbums.contains(widget.album.id);
    return IconButton(
      tooltip: locked ? 'Stop protecting album' : 'Protect album',
      isSelected: locked,
      icon: Icon(
        locked ? LucideIcons.lock : LucideIcons.lockOpen,
        size: 19,
        color: locked
            ? context.ink.lime
            : context.ink.muted.withValues(alpha: .7),
      ),
      onPressed: busy
          ? null
          : () async {
              setState(() => busy = true);
              try {
                await widget.s.protect(widget.album, !locked);
              } catch (_) {
                if (context.mounted) say(context, 'This album is unavailable.');
              } finally {
                if (mounted) setState(() => busy = false);
              }
            },
    );
  }
}
