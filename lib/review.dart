import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/gestures.dart'
    show DeviceGestureSettings, DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'achievements.dart' show showUnlocks;
import 'design.dart';
import 'effects.dart';
import 'gallery.dart';
import 'icons.dart';
import 'media.dart';
import 'navigation.dart' show toTop;
import 'store.dart';
import 'totals.dart';

// Everything waiting to be deleted. Sliding the bar hands it to the system,
// and the photos only leave once the system has said that they are gone.
class PendingPage extends ConsumerStatefulWidget {
  const PendingPage({super.key, this.only});
  // Keys to select and show first. Otherwise everything waiting is selected.
  final Set<String>? only;
  @override
  ConsumerState<PendingPage> createState() => _PendingPageState();
}

class _PendingPageState extends ConsumerState<PendingPage>
    with SingleTickerProviderStateMixin {
  static const _side = 22.0, _gap = 7.0, _corner = 14.0, _columns = 3;
  // Photos that fly into the check. More would only hide one another.
  static const _most = 12;

  late Set<String> selected = ref
      .read(siftProvider)
      .pending
      .where((m) => widget.only?.contains(m.key) ?? true)
      // Marks made before an album was protected need a deliberate choice.
      .where((m) => !ref.read(siftProvider).isProtected(m))
      .map((m) => m.key)
      .toSet();
  List<Media> waiting(Sift s) {
    final only = widget.only;
    if (only == null) return s.pending;
    return [
      ...s.pending.where((m) => only.contains(m.key)),
      ...s.pending.where((m) => !only.contains(m.key)),
    ];
  }

  // What has been handed to the system, from the end of the slide until the
  // result is dismissed.
  List<Media>? operation;
  // The queue as it was then, so nothing closes up part way.
  List<Media> display = const [];
  MediaTotals confirmed = MediaTotals();
  final gone = <String>{};
  int before = 0;
  int? delta;
  bool showSummary = false;
  List<Flight> flights = const [];
  Rect window = Rect.zero;
  bool get asking => operation != null && !showSummary;

  // Leaving the grid. Excluded from the selection straight away.
  final restoring = <String>{};

  // One photo fills the page at 1, and the grid is all there is at 0.
  late final large = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  bool get focused => large.isForwardOrCompleted && !large.isDismissed;
  int page = 0;
  PageController pages = PageController();
  final scroll = ScrollController();
  final gridKey = GlobalKey(), queueKey = GlobalKey();

  @override
  void dispose() {
    large.dispose();
    picks.dispose();
    pages.dispose();
    scroll.dispose();
    super.dispose();
  }

  bool get haptics => ref.read(siftProvider).flag('haptic', true);
  // Redraws the photo picked, the totals and the slider, and not the grid.
  final picks = Picks();

  Size cell(double width) {
    final w = (width - 2 * _side - (_columns - 1) * _gap) / _columns;
    return Size(w, w * 1.42);
  }

  // Where a photo sits in the grid's own box, however far it is scrolled.
  Rect place(int i, double width) {
    final size = cell(width);
    return Offset(
          _side + i % _columns * (size.width + _gap),
          _top +
              i ~/ _columns * (size.height + _gap) -
              (scroll.hasClients ? scroll.offset : 0),
        ) &
        size;
  }

  static const _top = 4.0, _strip = 52.0;
  Rect frame(Size area) => Rect.fromLTRB(
    _side,
    _top,
    area.width - _side,
    math.max(_top + 80, area.height - _strip - 24),
  );

  void open(int i) {
    page = i;
    pages.dispose();
    pages = PageController(initialPage: i);
    setState(() {});
    context.still ? large.value = 1 : large.forward();
  }

  // Goes back to the grid, with the photo last looked at in view.
  void close() {
    if (scroll.hasClients && gridKey.currentContext != null) {
      final box = gridKey.currentContext!.findRenderObject()! as RenderBox;
      final rect = place(page, box.size.width);
      if (rect.top < 0 || rect.bottom > box.size.height) {
        scroll.jumpTo(
          (scroll.offset + rect.center.dy - box.size.height / 2).clamp(
            0.0,
            scroll.position.maxScrollExtent,
          ),
        );
      }
    }
    context.still ? large.value = 0 : large.reverse();
  }

  void toggle(Media m) {
    if (haptics) HapticFeedback.selectionClick();
    if (!selected.remove(m.key)) selected.add(m.key);
    picks.changed();
  }

  Future<void> restore(Sift s, Media m) async {
    if (!restoring.add(m.key)) return;
    final messenger = ScaffoldMessenger.of(context);
    final motion = context.still ? AnimationStyle.noAnimation : null;
    setState(() {});
    bool saved = false;
    try {
      // The tile's own exit runs meanwhile. Leaving the page still commits.
      if (motion == null) await Future<void>.delayed(_ReviewTile.exit);
      await s.decide({m: Decision.keep});
      saved = s.states[m.key] == Decision.keep;
    } catch (_) {
      // Reported below. The item stays in the queue.
    } finally {
      restoring.remove(m.key);
      if (mounted) setState(() {});
    }
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          persist: false,
          duration: const Duration(seconds: 4),
          content: Text(
            saved ? 'Restored to kept.' : 'Could not restore this item.',
          ),
          action: saved
              ? SnackBarAction(
                  label: 'Undo',
                  onPressed: () {
                    // Skip if the item changed or was decided again since.
                    if (s.byKey.containsKey(m.key) &&
                        s.states[m.key] == Decision.keep) {
                      s.decide({m: Decision.trash});
                    }
                  },
                )
              : null,
        ),
        snackBarAnimationStyle: motion,
      );
  }

  Future<int?> freeSpace() async {
    try {
      return await device.invokeMethod<int>('freeBytes');
    } catch (_) {
      return null;
    }
  }

  // For anyone who cannot slide. A tap asks first, in place of the slide.
  Future<void> ask(Sift s, List<Media> items) async {
    if (operation != null || s.deleting || items.isEmpty) return;
    if (await _confirmDeletion(context, items) && mounted) {
      await remove(s, items);
    }
  }

  Future<void> remove(Sift s, List<Media> items) async {
    if (operation != null || s.deleting || s.loading || items.isEmpty) return;
    setState(() {
      operation = items;
      display = waiting(s).where((m) => !restoring.contains(m.key)).toList();
      confirmed = MediaTotals();
      gone.clear();
      before = s.totalBytes;
      delta = null;
      showSummary = false;
      flights = const [];
    });
    bool settled = false;
    void settle() {
      if (settled) return;
      settled = true;
      if (mounted) answer(s);
    }

    final free = await freeSpace();
    await s.deleteSelected(
      items.map((m) => m.key).toSet(),
      onConfirmed: (batch) {
        for (final m in batch) {
          confirmed.change(m, 1);
          gone.add(m.key);
        }
        if (mounted) setState(() {});
      },
      onSettled: settle,
    );
    settle();
    final after = await freeSpace();
    if (free != null && after != null && mounted && operation == items) {
      setState(() => delta = after - free);
    }
  }

  // The system has answered for everything it was asked.
  void answer(Sift s) {
    if (confirmed.count == 0) {
      // The slider springs back and the photos return to full size by
      // themselves. Nothing has left the queue.
      final failed = s.error != null;
      setState(() {
        operation = null;
        display = const [];
      });
      say(
        context,
        failed
            ? 'Could not delete. Everything is still in your queue.'
            : 'Nothing was deleted.',
      );
      return;
    }
    ScaffoldMessenger.of(context).clearSnackBars();
    setState(() {
      flights = _depart();
      showSummary = true;
    });
  }

  // The photos on screen that were deleted, and where each one is now.
  List<Flight> _depart() {
    final box = gridKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || context.still) return const [];
    final root = context.findRenderObject()! as RenderBox;
    final area = box.localToGlobal(Offset.zero, ancestor: root) & box.size;
    window = area;
    if (focused) {
      if (page >= display.length || !gone.contains(display[page].key)) {
        return const [];
      }
      return [
        Flight(
          display[page],
          frame(box.size).shift(area.topLeft),
          radius: _corner,
          side: 1024,
        ),
      ];
    }
    final seen = <Flight>[];
    for (final (i, m) in display.indexed) {
      if (!gone.contains(m.key)) continue;
      final rect = place(i, box.size.width).shift(area.topLeft);
      if (rect.top > area.bottom) break;
      final shown = rect.intersect(area);
      if (shown.height < rect.height * .3) continue;
      seen.add(
        Flight(
          m,
          Rect.fromCenter(
            center: rect.center,
            width: rect.width * _ReviewTile.held,
            height: rect.height * _ReviewTile.held,
          ),
          radius: _corner,
        ),
      );
      if (seen.length == _most) break;
    }
    return seen;
  }

  void finish(Sift s) {
    if (s.marked.count == 0) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      selected.removeAll(gone);
      operation = null;
      showSummary = false;
      display = const [];
      flights = const [];
      large.value = 0;
      page = 0;
    });
    toTop([scroll]);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(siftProvider);
    final list = operation != null ? display : waiting(s);
    final queue = KeyedSubtree(key: queueKey, child: _queue(s, list));
    return AnimatedBuilder(
      animation: large,
      builder: (context, child) => PopScope(
        canPop: operation == null ? !s.deleting && !focused : showSummary,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && operation == null && focused) close();
        },
        child: child!,
      ),
      child: showSummary
          ? DeletionStatus(
              operation!,
              confirmed,
              delta,
              () => finish(s),
              before: before,
              total: s.recovered,
              unlocked: s.unlocked,
              remaining: s.marked.count > 0,
              haptics: s.flag('haptic', true),
              flights: flights,
              window: window,
              behind: queue,
              celebrate: s.unlocked.isEmpty
                  ? null
                  : () => showUnlocks(context, s, s.unlocked),
            )
          : queue,
    );
  }

  Widget _queue(Sift s, List<Media> list) {
    final c = context.ink;
    final staying = [
      for (final m in list)
        if (!restoring.contains(m.key)) m,
    ];
    List<Media> chosen() =>
        operation ??
        [
          for (final m in staying)
            if (selected.contains(m.key)) m,
        ];
    final busy = operation != null;
    // Keeps the page in range as items are restored from it.
    if (page >= list.length) page = math.max(0, list.length - 1);
    return Scaffold(
      appBar: AppBar(
        leading: backControl(context),
        title: Text('Review deletions', style: style(18, 680, c.text)),
        actions: [
          if (list.isNotEmpty)
            AnimatedBuilder(
              animation: large,
              builder: (_, _) => RoundButton(
                tooltip: focused ? 'Show grid' : 'Expand photo',
                onPressed: busy
                    ? null
                    : focused
                    ? close
                    : () => open(_firstInView()),
                icon: AnimatedSwitcher(
                  duration: context.time(Motion.filter),
                  child: SiftIcon(
                    focused ? Glyph.tiles : Glyph.grow,
                    key: ValueKey(focused),
                    size: 20,
                    color: c.text,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: list.isEmpty
          ? const Message(
              'Nothing marked',
              'Items you swipe away will appear here. Your originals stay in the gallery until you confirm.',
              icon: LucideIcons.trash2,
            )
          : AbsorbPointer(
              absorbing: busy || s.deleting,
              child: Column(
                children: [
                  ListenableBuilder(
                    listenable: picks,
                    builder: (_, _) {
                      final picked = chosen();
                      final all =
                          staying.isNotEmpty && picked.length == staying.length;
                      return _summary(
                        c,
                        picked.length,
                        all,
                        MediaTotals(picked),
                        // Silent, as only photos picked by hand tick.
                        () => setState(
                          () => selected = all
                              ? {}
                              : staying.map((m) => m.key).toSet(),
                        ),
                      );
                    },
                  ),
                  if (s.loading && !busy)
                    const LinearProgressIndicator(minHeight: 2)
                  else
                    const SizedBox(height: 2),
                  Expanded(child: _photos(s, list)),
                ],
              ),
            ),
      // Outside the body, so snackbars float above the slider.
      bottomNavigationBar: list.isEmpty
          ? null
          : _Foot(
              child: ListenableBuilder(
                listenable: picks,
                builder: (_, _) {
                  final picked = chosen();
                  final totals = MediaTotals(picked);
                  return DeleteSlider(
                    picked.isEmpty
                        ? 'Select photos to delete'
                        : 'Slide to delete ${_what(totals)}',
                    action: 'Delete ${_what(totals)}',
                    enabled: picked.isNotEmpty && !busy && !s.loading,
                    haptics: s.flag('haptic', true),
                    running: !busy
                        ? null
                        : operation!.length > 200
                        ? '${confirmed.count} of ${operation!.length} deleted'
                        : 'Waiting for your gallery',
                    onCommit: () => remove(s, picked),
                    onAsk: () => ask(s, picked),
                  );
                },
              ),
            ),
    );
  }

  static String _what(MediaTotals totals) => tally(
    totals.count,
    totals.videos == 0
        ? 'photo'
        : totals.photos == 0
        ? 'video'
        : 'item',
  );

  int _firstInView() {
    final box = gridKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !scroll.hasClients) return 0;
    final tall = cell(box.size.width).height + _gap;
    return (scroll.offset / tall).ceil() * _columns;
  }

  Widget _summary(
    InkSet c,
    int count,
    bool all,
    MediaTotals totals,
    VoidCallback pick,
  ) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.5,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(_side - 8, 0, _side, 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            flex: 3,
            child: Tooltip(
              message: all ? 'Deselect all' : 'Select all',
              child: InkWell(
                onTap: pick,
                borderRadius: BorderRadius.circular(14),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Roll(
                            count,
                            (n) => '$n selected',
                            maxLines: 1,
                            style: style(22, 690, c.text),
                          ),
                          const SizedBox(width: 8),
                          CheckDot(
                            all,
                            size: 18,
                            plain: true,
                            partial: count > 0 && !all,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 2,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: totals.size == 0 && totals.unknown > 0
                  ? Text('Size unknown', style: style(15, 480, c.muted))
                  : Roll(
                      totals.size,
                      (n) =>
                          '${bytes(n)}${totals.unknown > 0 ? "+" : ""} estimated',
                      maxLines: 1,
                      style: style(15, 480, c.muted),
                    ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _photos(Sift s, List<Media> list) => LayoutBuilder(
    key: gridKey,
    builder: (context, box) {
      final area = box.biggest;
      final size = cell(area.width);
      final wide = frame(area);
      final keys = {for (final (i, m) in list.indexed) m.key: i};
      final grid = GridView.builder(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(_side, _top, _side, 20),
        itemCount: list.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: _columns,
          mainAxisSpacing: _gap,
          crossAxisSpacing: _gap,
          mainAxisExtent: size.height,
        ),
        findChildIndexCallback: (key) => keys[(key as ValueKey<String>).value],
        itemBuilder: (context, i) {
          final m = list[i];
          return _Glide(
            key: ValueKey(m.key),
            index: i,
            step: Size(size.width + _gap, size.height + _gap),
            columns: _columns,
            child: AnimatedBuilder(
              animation: large,
              builder: (_, child) => Visibility.maintain(
                visible:
                    (large.isDismissed || i != page) &&
                    !(showSummary && flights.any((f) => f.item == m)),
                child: child!,
              ),
              child: _tile(s, m, onTap: () => open(i)),
            ),
          );
        },
      );
      return AnimatedBuilder(
        animation: large,
        child: grid,
        builder: (context, grid) {
          final t = Curves.easeInOutCubic.transform(large.value);
          final resting = large.isCompleted;
          return Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: t > 0,
                  child: ExcludeSemantics(
                    excluding: resting,
                    child: Opacity(
                      opacity: (1 - t * 1.6).clamp(0.0, 1.0),
                      child: grid,
                    ),
                  ),
                ),
              ),
              if (t > 0 && list.isNotEmpty) ...[
                Positioned(
                  left: 0,
                  right: 0,
                  top: wide.bottom + 12,
                  height: _strip,
                  child: Opacity(
                    opacity: ((t - .4) / .6).clamp(0.0, 1.0),
                    child: ListenableBuilder(
                      listenable: picks,
                      builder: (_, _) => _Filmstrip(
                        list,
                        page,
                        selected: selected,
                        onTap: (i) {
                          if (context.still || (i - page).abs() > 3) {
                            pages.jumpToPage(i);
                          } else {
                            pages.animateToPage(
                              i,
                              duration: Motion.photoExpand,
                              curve: Curves.easeOutCubic,
                            );
                          }
                        },
                      ),
                    ),
                  ),
                ),
                if (resting)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: wide.top,
                    height: wide.height,
                    child: PageView.builder(
                      controller: pages,
                      itemCount: list.length,
                      onPageChanged: (i) => setState(() => page = i),
                      itemBuilder: (_, i) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: _side),
                        child: Visibility.maintain(
                          visible: !(showSummary && flights.isNotEmpty),
                          child: _tile(
                            s,
                            list[i],
                            side: 1024,
                            onTap: () => preview(
                              context,
                              list[i],
                              size: 1024,
                              items: list,
                              initialIndex: i,
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  Positioned.fromRect(
                    rect: Rect.lerp(place(page, area.width), wide, t)!,
                    child: IgnorePointer(
                      child: ExcludeSemantics(
                        child: _tile(s, list[page], side: 1024, onTap: () {}),
                      ),
                    ),
                  ),
              ],
            ],
          );
        },
      );
    },
  );

  Widget _tile(
    Sift s,
    Media m, {
    int side = 320,
    required VoidCallback onTap,
  }) => Pickable(
    picks: picks,
    picked: () => operation?.contains(m) ?? selected.contains(m.key),
    builder: (_, active, _) => _ReviewTile(
      m,
      side: side,
      radius: _corner,
      active: active,
      leaving: restoring.contains(m.key),
      holding: asking && operation!.contains(m),
      locked: s.isProtected(m),
      onTap: onTap,
      toggle: () => toggle(m),
      restore: () => restore(s, m),
    ),
  );
}

// The warning and the slider, at the foot of the page.
class _Foot extends StatelessWidget {
  const _Foot({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final roomy = MediaQuery.sizeOf(context).height > 700;
    return SafeArea(
      top: false,
      minimum: EdgeInsets.only(bottom: roomy ? 40 : 18),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.4,
        child: Padding(
          padding: EdgeInsets.fromLTRB(22, roomy ? 22 : 10, 22, 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Deletes the originals from your gallery',
                textAlign: TextAlign.center,
                style: style(14.5, 470, c.muted),
              ),
              SizedBox(height: roomy ? 26 : 12),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

// Holds back at first and gives way little by little. Letting go two thirds
// along or further is a yes, and nothing is asked for while the finger is down.
// Nothing marks that point either, so the end is always what is aimed for.
class DeleteSlider extends StatefulWidget {
  const DeleteSlider(
    this.label, {
    super.key,
    required this.action,
    required this.enabled,
    required this.onCommit,
    required this.onAsk,
    this.haptics = false,
    this.running,
  });
  static const height = 64.0, commit = .65;
  final String label, action;
  final bool enabled, haptics;
  // Shown in the filled bar while the answer is awaited.
  final String? running;
  final VoidCallback onCommit, onAsk;

  // Where the thumb is drawn for a finger that has come this far. It falls
  // behind and catches up again without a step in its speed.
  static double resist(double finger) {
    if (finger <= 0) return 0;
    final u = finger / commit;
    if (u >= 1) return math.min(finger, 1);
    return finger - .09 * u * u * u * (1 - u) * (1 - u) / .03456;
  }

  // The finger that would hold the thumb there, to catch it on its way back.
  static double fingerAt(double thumb) {
    double low = 0, high = 1;
    for (int i = 0; i < 24; i++) {
      final mid = (low + high) / 2;
      resist(mid) < thumb ? low = mid : high = mid;
    }
    return (low + high) / 2;
  }

  // How much longer the thumb is than at rest. It is drawn out while it holds
  // back, and pressed together where it runs into either end.
  static double strain(double thumb) => thumb <= 0
      ? math.max(-.05, thumb * 1.4)
      : thumb > 1
      ? math.max(-.05, (1 - thumb) * 1.4)
      : thumb >= commit
      ? 0
      : .04 * math.pow(math.sin(math.pi * thumb / commit), 2);
  @override
  State<DeleteSlider> createState() => _DeleteSliderState();
}

class _DeleteSliderState extends State<DeleteSlider>
    with SingleTickerProviderStateMixin {
  late final thumb = AnimationController.unbounded(
    vsync: this,
    value: widget.running == null ? 0 : 1,
  );
  double finger = 0, travel = 1;
  // Caught on its way back, but not dragged yet.
  bool caught = false;
  bool dragging = false, sent = false;
  bool get ready => widget.enabled && !sent && widget.running == null;

  @override
  void didUpdateWidget(DeleteSlider old) {
    super.didUpdateWidget(old);
    // Answered without a result to show, so the choice is open again.
    if (old.running != null && widget.running == null) {
      sent = false;
      rest();
    } else if (old.running == null && widget.running != null) {
      dragging = false;
      if (!sent && thumb.value < 1) spring(1, 0);
    } else if (dragging && !ready) {
      // What was being deleted has changed under the finger.
      dragging = false;
      rest();
    }
  }

  @override
  void dispose() {
    thumb.dispose();
    super.dispose();
  }

  // Goes on from where the thumb is, at the speed it was let go with.
  void spring(double to, double velocity) {
    if (context.still) {
      thumb.value = to;
      return;
    }
    thumb.animateWith(
      SpringSimulation(
        to == 1
            ? const SpringDescription(mass: 1, stiffness: 520, damping: 25)
            : const SpringDescription(mass: 1, stiffness: 320, damping: 24),
        thumb.value,
        to,
        velocity,
        tolerance: const Tolerance(distance: .0008, velocity: .02),
        snapToEnd: true,
      ),
    );
  }

  void rest([double velocity = 0]) {
    finger = 0;
    spring(0, velocity.clamp(-6.0, 3.0));
  }

  bool on(Offset point) {
    final x = point.dx - travel * thumb.value.clamp(0.0, 1.0);
    return x > -20 && x < DeleteSlider.height + 20;
  }

  void down(DragDownDetails d) {
    if (!ready || dragging || !thumb.isAnimating) return;
    if (!on(d.localPosition)) return;
    caught = true;
    thumb.stop();
  }

  void start(DragStartDetails d) {
    // Only from the thumb, wherever it is, so a stray swipe across the bar does
    // nothing.
    dragging = ready && on(d.localPosition);
    caught = false;
    if (!dragging) return;
    final at = thumb.value.clamp(0.0, 1.0);
    thumb.stop();
    finger = DeleteSlider.fingerAt(at);
    if (at == 0) finger = 0;
  }

  void move(DragUpdateDetails d) {
    if (!dragging) return;
    finger = (finger + d.primaryDelta! / travel).clamp(0.0, 1.0);
    thumb.value = DeleteSlider.resist(finger);
  }

  // The finger was taken away rather than lifted, as by a call or a gesture of
  // the system's. A recognizer may report that as an ordinary end, so this runs
  // before it does.
  void cancel() {
    if (!dragging && !caught) return;
    dragging = caught = false;
    if (!sent) rest();
  }

  void end(DragEndDetails d) {
    if (!dragging) return;
    dragging = false;
    final velocity = (d.primaryVelocity ?? 0) / travel;
    if (!ready || finger < DeleteSlider.commit) return rest(velocity);
    // Only once, whatever else is touched from here on.
    sent = true;
    if (widget.haptics) HapticFeedback.lightImpact();
    // Always arrives with enough speed to give a little at the end.
    spring(1, velocity.clamp(1.8, 6.0));
    widget.onCommit();
    // Turned down before it began.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.running == null && sent) {
        sent = false;
        rest();
      }
    });
  }

  // A tap shows which way it goes.
  void hint() {
    if (!ready || thumb.isAnimating) return;
    if (MediaQuery.accessibleNavigationOf(context)) return widget.onAsk();
    if (context.still) return;
    thumb.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 260, damping: 18),
        0,
        0,
        1.5,
        snapToEnd: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final running = widget.running;
    return Semantics(
      button: true,
      enabled: widget.enabled,
      liveRegion: running != null,
      label: running ?? widget.action,
      hint: widget.enabled ? 'Asks before deleting' : null,
      onTap: ready ? widget.onAsk : null,
      excludeSemantics: true,
      child: FocusableActionDetector(
        enabled: ready,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onAsk();
              return null;
            },
          ),
        },
        child: LayoutBuilder(
          builder: (context, box) {
            const tall = DeleteSlider.height;
            travel = math.max(1, box.maxWidth - tall);
            return Listener(
              onPointerCancel: (_) => cancel(),
              // Nothing beside it wants the finger, so it starts sooner.
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  gestureSettings: const DeviceGestureSettings(touchSlop: 6),
                ),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onTap: hint,
                  onHorizontalDragDown: down,
                  onHorizontalDragStart: start,
                  onHorizontalDragUpdate: move,
                  onHorizontalDragEnd: end,
                  onHorizontalDragCancel: cancel,
                  child: RepaintBoundary(
                    child: SizedBox(
                      height: tall,
                      child: AnimatedBuilder(
                        animation: thumb,
                        builder: (context, _) {
                          final at = thumb.value.clamp(0.0, 1.0);
                          final strain = context.still
                              ? 0.0
                              : DeleteSlider.strain(thumb.value);
                          // Drawn out it is thinner, and pressed together thicker
                          // only within its bar.
                          final thin = tall * math.max(0, strain) * .3;
                          return Stack(
                            children: [
                              Positioned.fill(
                                child: DecoratedBox(
                                  decoration: ShapeDecoration(
                                    shape: const StadiumBorder(),
                                    color: c.groove,
                                  ),
                                ),
                              ),
                              Positioned.fill(
                                left: tall + 12,
                                right: 26,
                                child: Center(
                                  child: Opacity(
                                    // Gives way as the thumb comes over it.
                                    opacity: (1 - (at - .02) / .32).clamp(0, 1),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        widget.label,
                                        maxLines: 1,
                                        style: style(
                                          16.5,
                                          620,
                                          widget.enabled || at > 0
                                              ? c.dangerText
                                              : c.muted,
                                        ).tabular,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                left: 0,
                                top: thin,
                                bottom: thin,
                                width: math.min(
                                  tall * (1 + strain) + travel * at,
                                  tall + travel,
                                ),
                                child: AnimatedContainer(
                                  duration: context.time(Motion.filter),
                                  decoration: ShapeDecoration(
                                    shape: const StadiumBorder(),
                                    color: widget.enabled || at > 0
                                        ? c.coral
                                        : Color.lerp(c.groove, c.coral, .45),
                                  ),
                                  child: Stack(
                                    children: [
                                      Positioned(
                                        right: 0,
                                        top: 0,
                                        bottom: 0,
                                        width: tall,
                                        child: Center(
                                          child: Transform.scale(
                                            scaleX: 1 + strain,
                                            child: SiftIcon(
                                              Glyph.slide,
                                              size: 22,
                                              color: c.contrast,
                                              // Runs ahead on the way, and closes
                                              // up again at the end.
                                              lead: context.still
                                                  ? 0
                                                  : math.sin(math.pi * at),
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (at > .98)
                                        Positioned.fill(
                                          left: tall,
                                          right: tall,
                                          child: Center(
                                            child: _Await(running, c.contrast),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// Says what is awaited, once it has taken long enough to wonder.
class _Await extends StatelessWidget {
  const _Await(this.text, this.color);
  final String? text;
  final Color color;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: text == null ? 0 : 1),
    duration: context.time(const Duration(milliseconds: 700)),
    curve: const Interval(.55, 1),
    builder: (_, v, child) => Opacity(opacity: v, child: child),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text ?? '',
        maxLines: 1,
        style: style(15.5, 620, color).tabular,
      ),
    ),
  );
}

// Carries a photo from its old place to its new one when others leave.
class _Glide extends StatefulWidget {
  const _Glide({
    super.key,
    required this.index,
    required this.step,
    required this.columns,
    required this.child,
  });
  final int index, columns;
  final Size step;
  final Widget child;
  @override
  State<_Glide> createState() => _GlideState();
}

class _GlideState extends State<_Glide> with SingleTickerProviderStateMixin {
  late final move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: 1,
  );
  Offset from = Offset.zero;
  Offset get offset =>
      from * (1 - Curves.easeInOutCubicEmphasized.transform(move.value));
  Offset _at(int i) => Offset(
    i % widget.columns * widget.step.width,
    (i ~/ widget.columns) * widget.step.height,
  );

  @override
  void didUpdateWidget(_Glide old) {
    super.didUpdateWidget(old);
    final shift = old.index - widget.index;
    if (shift == 0 || context.still) return;
    // After a batch has gone there is no path worth following.
    if (shift.abs() > widget.columns) {
      move.value = 1;
      return;
    }
    from = offset + _at(old.index) - _at(widget.index);
    move.forward(from: 0);
  }

  @override
  void dispose() {
    move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: move,
    child: widget.child,
    builder: (_, child) => Transform.translate(offset: offset, child: child),
  );
}

class _ReviewTile extends StatelessWidget {
  const _ReviewTile(
    this.item, {
    required this.side,
    required this.radius,
    required this.active,
    required this.leaving,
    required this.holding,
    required this.locked,
    required this.onTap,
    required this.toggle,
    required this.restore,
  });
  static const exit = Duration(milliseconds: 180);
  // How large a photo is while the system is being asked.
  static const held = .955;
  final Media item;
  final int side;
  final double radius;
  final bool active, leaving, holding, locked;
  final VoidCallback onTap, toggle, restore;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final corners = BorderRadius.circular(radius);
    return IgnorePointer(
      ignoring: leaving,
      child: AnimatedOpacity(
        opacity: leaving ? 0 : 1,
        duration: context.time(exit),
        curve: Curves.easeInCubic,
        child: AnimatedScale(
          scale: leaving
              ? .8
              : holding
              ? held
              : 1,
          duration: context.time(
            leaving ? exit : const Duration(milliseconds: 280),
          ),
          curve: leaving
              ? Curves.easeInCubic
              : holding
              ? Curves.easeOutCubic
              : Curves.easeOutBack,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Semantics(
                button: true,
                label: item.title,
                customSemanticsActions: {
                  const CustomSemanticsAction(label: 'Restore to kept'):
                      restore,
                },
                child: GestureDetector(
                  onTap: onTap,
                  child: AnimatedScale(
                    scale: active ? 1 : pickedScale,
                    duration: context.time(Motion.pick),
                    curve: Curves.easeOutCubic,
                    child: MediaHero(
                      item,
                      child: MediaTile(
                        item,
                        size: side,
                        radius: radius,
                        soft: side > 320,
                      ),
                    ),
                  ),
                ),
              ),
              PickEdge(active, color: c.onMedia.coral, radius: radius),
              // A photo that would stay steps back from the ones that go.
              IgnorePointer(
                child: AnimatedOpacity(
                  opacity: active ? 0 : .5,
                  duration: context.time(Motion.pick),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.bg,
                      borderRadius: corners,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: -3,
                right: -3,
                child: IconButton(
                  tooltip: active ? 'Deselect' : 'Select',
                  isSelected: active,
                  onPressed: toggle,
                  icon: CheckDot(active),
                ),
              ),
              if (locked) const Positioned(top: 8, left: 8, child: LockBadge()),
              if (!active)
                Positioned(
                  bottom: -3,
                  left: -3,
                  child: IconButton(
                    tooltip: 'Restore to kept',
                    onPressed: restore,
                    icon: CircleAvatar(
                      radius: 13,
                      backgroundColor: c.scrim,
                      child: Icon(
                        LucideIcons.undo2,
                        color: c.onMedia.text,
                        size: 14,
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

// Fills with coral, then draws its check. Taking it away runs the same way
// back.
class CheckDot extends StatelessWidget {
  const CheckDot(
    this.active, {
    super.key,
    this.size = 24,
    this.plain = false,
    this.partial = false,
  });
  final bool active;
  final double size;
  // Beside text rather than on a photo.
  final bool plain;
  // Some of a group, shown as a dash.
  final bool partial;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: active || partial ? 1 : 0),
      duration: context.time(const Duration(milliseconds: 180)),
      builder: (_, t, _) => CustomPaint(
        size: Size.square(size),
        painter: CheckPainter(
          t,
          fill: plain ? c.coral : c.onMedia.coral,
          ink: plain ? c.contrast : c.onPick,
          ring: plain ? c.muted : c.pick,
          well: !plain,
          dash: partial,
        ),
      ),
    );
  }
}

class CheckPainter extends CustomPainter {
  const CheckPainter(
    this.t, {
    required this.fill,
    required this.ink,
    required this.ring,
    this.well = false,
    this.dash = false,
  });
  final double t;
  final Color fill, ink, ring;
  final bool well, dash;
  static final _check = Path()
    ..moveTo(-.4, .03)
    ..lineTo(-.12, .31)
    ..lineTo(.42, -.28);
  static final _dash = Path()
    ..moveTo(-.38, 0)
    ..lineTo(.38, 0);

  static void check(
    Canvas canvas,
    double radius,
    double drawn,
    Color ink,
    double width, [
    Path? path,
  ]) {
    if (drawn <= 0) return;
    canvas
      ..save()
      ..scale(radius);
    for (final m in (path ?? _check).computeMetrics()) {
      canvas.drawPath(
        m.extractPath(0, m.length * drawn),
        Paint()
          ..color = ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    canvas.translate(size.width / 2, size.height / 2);
    if (t < 1) {
      if (well) {
        canvas.drawCircle(
          Offset.zero,
          r,
          Paint()..color = Colors.black.withValues(alpha: .26 * (1 - t)),
        );
      }
      canvas.drawCircle(
        Offset.zero,
        r - .8,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = ring.withValues(alpha: ring.a * (1 - t)),
      );
    }
    if (t <= 0) return;
    final grown = Curves.easeOutBack.transform((t / .75).clamp(0, 1));
    canvas.drawCircle(Offset.zero, r * grown, Paint()..color = fill);
    check(
      canvas,
      r,
      Curves.easeOut.transform(((t - .35) / .65).clamp(0, 1)),
      ink,
      .15,
      dash ? _dash : null,
    );
  }

  @override
  bool shouldRepaint(CheckPainter old) =>
      old.t != t ||
      old.fill != fill ||
      old.ink != ink ||
      old.ring != ring ||
      old.dash != dash;
}

// Every photo in the queue under the large one, kept centred on it.
class _Filmstrip extends StatefulWidget {
  const _Filmstrip(
    this.items,
    this.index, {
    required this.selected,
    required this.onTap,
  });
  final List<Media> items;
  final int index;
  final Set<String> selected;
  final ValueChanged<int> onTap;
  @override
  State<_Filmstrip> createState() => _FilmstripState();
}

class _FilmstripState extends State<_Filmstrip> {
  static const _step = 44.0;
  late final scroll = ScrollController(
    initialScrollOffset: math.max(0, (widget.index - 4) * _step),
  );

  @override
  void didUpdateWidget(_Filmstrip old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final view = scroll.position;
      final to = (widget.index * _step - view.viewportDimension / 2 + 42).clamp(
        0.0,
        view.maxScrollExtent,
      );
      context.still
          ? scroll.jumpTo(to)
          : scroll.animateTo(
              to,
              duration: Motion.photoExpand,
              curve: Curves.easeOutCubic,
            );
    });
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    return ListView.builder(
      controller: scroll,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemExtent: _step,
      itemCount: widget.items.length,
      itemBuilder: (context, i) {
        final m = widget.items[i];
        final here = i == widget.index;
        return Semantics(
          key: ValueKey(m.key),
          button: true,
          selected: here,
          label: '${m.title}, ${i + 1} of ${widget.items.length}',
          child: GestureDetector(
            onTap: () => widget.onTap(i),
            child: AnimatedContainer(
              duration: context.time(Motion.filter),
              curve: Curves.easeOutCubic,
              margin: EdgeInsets.symmetric(
                horizontal: 2,
                vertical: here ? 0 : 3,
              ),
              padding: EdgeInsets.all(here ? 2 : 0),
              decoration: BoxDecoration(
                color: here ? c.text : Colors.transparent,
                borderRadius: BorderRadius.circular(9),
              ),
              child: AnimatedOpacity(
                opacity: here
                    ? 1
                    : widget.selected.contains(m.key)
                    ? .6
                    : .25,
                duration: context.time(Motion.filter),
                child: MediaTile(m, radius: 7, duration: false),
              ),
            ),
          ),
        );
      },
    );
  }
}

// Asks once more before anything leaves the gallery.
Future<bool> _confirmDeletion(BuildContext context, List<Media> items) async {
  final totals = MediaTotals(items);
  final answer = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    shape: const RoundedRectangleBorder(),
    sheetAnimationStyle: context.transition,
    builder: (sheet) {
      final c = sheet.ink;
      Widget pill(String label, Color fill, Color ink, bool result) => Expanded(
        child: Press(
          child: FilledButton(
            onPressed: () => Navigator.pop(sheet, result),
            style: FilledButton.styleFrom(
              backgroundColor: fill,
              foregroundColor: ink,
              minimumSize: const Size(48, 52),
              textStyle: style(16, 650),
            ),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
          ),
        ),
      );
      return SafeArea(
        minimum: const EdgeInsets.all(12),
        child: Material(
          color: c.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
            side: BorderSide(color: c.line),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Fan(items.take(3).toList()),
                const SizedBox(height: 20),
                Semantics(
                  header: true,
                  child: Text(
                    'Delete ${tally(items.length, 'item')}?',
                    textAlign: TextAlign.center,
                    style: style(22, 650, c.text).tabular,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  totals.size == 0
                      ? 'These will be removed from your gallery'
                      : '${bytes(totals.size)}${totals.unknown > 0 ? "+" : ""} will be freed from your gallery',
                  textAlign: TextAlign.center,
                  style: style(15, 550, c.text).tabular,
                ),
                const SizedBox(height: 6),
                Text(
                  'Can be permanent. Synced copies may go too.',
                  textAlign: TextAlign.center,
                  style: style(13, 450, c.muted),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    pill('Cancel', c.soft, c.text, false),
                    const SizedBox(width: 10),
                    pill('Delete', c.danger, c.onDanger, true),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  return answer == true;
}

// Up to three of the photos, held like a small hand of cards.
class _Fan extends StatelessWidget {
  const _Fan(this.items);
  final List<Media> items;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    // The first photo goes on top, in the middle.
    final places = switch (items.length) {
      1 => const [0.0],
      2 => const [-.5, .5],
      _ => const [0.0, -1.0, 1.0],
    };
    return SizedBox(
      height: 96,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (int i = items.length - 1; i >= 0; i--)
            Transform.translate(
              offset: Offset(38 * places[i], 4 * places[i].abs()),
              child: Transform.rotate(
                angle: places[i] * 8 * math.pi / 180,
                child: Container(
                  width: 68,
                  height: 84,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    // Keeps the photos apart where they overlap.
                    color: c.surface,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: c.line),
                  ),
                  child: MediaTile(items[i], radius: 12, duration: false),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
