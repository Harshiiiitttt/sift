import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'design.dart';
import 'gallery.dart';
import 'media.dart';
import 'store.dart';
import 'totals.dart';

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});
  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

enum Collection {
  all('All'),
  albums('Albums'),
  stars('Favourites'),
  reviewed('Reviewed'),
  pending('Pending');

  const Collection(this.label);
  final String label;
}

class _LibraryPageState extends ConsumerState<LibraryPage>
    with SingleTickerProviderStateMixin {
  Collection tab = Collection.all;
  Set<String>? album;
  String title = '', search = '', filter = 'All media', order = 'Newest';
  final grid = GlobalKey();
  late final edge = createTicker(autoScroll);
  Offset? finger;
  int? anchor, last;
  bool adding = true;
  int columnsNow = 3;
  List<Media> visible = const [];
  final original = <String>{};
  MediaTotals totals = MediaTotals();
  Duration? tick;
  void stop() {
    finger = null;
    anchor = last = null;
    original.clear();
    edge.stop();
    tick = null;
    if (mounted && selected.isEmpty && picking) setState(() => picking = false);
  }

  RenderBox? get box => grid.currentContext?.findRenderObject() as RenderBox?;
  void autoScroll(Duration time) {
    final b = box;
    if (finger == null || b == null || !scroll.hasClients) {
      stop();
      return;
    }
    final y = b.globalToLocal(finger!).dy;
    final speed = y < 60
        ? y - 60
        : y > b.size.height - 60
        ? y - b.size.height + 60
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
    if (b == null || !scroll.hasClients || visible.isEmpty) return;
    finger = point;
    final p = b.globalToLocal(point);
    final step = (b.size.width + 3) / columnsNow;
    final col = (p.dx / step).floor().clamp(0, columnsNow - 1);
    final row = ((scroll.offset + p.dy.clamp(0.0, b.size.height - 1)) / step)
        .floor();
    final i = (row * columnsNow + col).clamp(0, visible.length - 1);
    if (start) {
      anchor = i;
      last = null;
      original
        ..clear()
        ..addAll(selected);
      adding = !selected.contains(visible[i].key);
    }
    if (anchor == null) return;
    if (last != i) {
      final a = anchor!, old = last ?? a;
      setState(() {
        picking = true;
        for (int k = old < i ? old : i; k <= (old > i ? old : i); k++) {
          final m = visible[k];
          select(m, (k - a) * (k - i) <= 0 ? adding : original.contains(m.key));
        }
        last = i;
      });
    }
    if (!edge.isActive && (p.dy < 60 || p.dy > b.size.height - 60)) {
      edge.start();
    }
  }

  int revision = -1;
  final selected = <String>{};
  bool picking = false, loading = false;
  final input = TextEditingController();
  final scroll = ScrollController();
  @override
  void dispose() {
    edge.dispose();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void reset() {
    totals = MediaTotals();
    selected.clear();
    picking = false;
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void switchTab(Collection c) {
    if (c == Collection.pending) {
      context.push('/pending');
      return;
    }
    setState(() {
      reset();
      tab = c;
      album = null;
      search = '';
      input.clear();
    });
    if (c == Collection.albums) openAlbums();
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

  List<Media> filtered(Sift s) {
    if (tab == Collection.all &&
        search.isEmpty &&
        filter == 'All media' &&
        order == 'Newest') {
      return s.media;
    }
    final items = s.media.where((m) {
      if (album != null && !album!.contains(m.key)) return false;
      if (tab == Collection.stars && !s.favourites.contains(m.key)) {
        return false;
      }
      if (tab == Collection.reviewed && !s.states.containsKey(m.key)) {
        return false;
      }
      if (filter == 'Photos' && m.video ||
          filter == 'Videos' && !m.video ||
          filter == 'Screenshots' && !m.screenshot) {
        return false;
      }
      return search.isEmpty || m.searchText.contains(search);
    }).toList();
    if (order == 'Largest') items.sort((a, b) => b.size.compareTo(a.size));
    if (order == 'Oldest') return items.reversed.toList();
    if (tab == Collection.reviewed && order == 'Newest') {
      items.sort((a, b) => s.reviews[b.key]!.compareTo(s.reviews[a.key]!));
    }
    return items;
  }

  void toggle(Media m) => setState(() {
    select(m, !selected.contains(m.key));
    picking = selected.isNotEmpty;
  });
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
    setState(() {
      picking = false;
      totals = MediaTotals();
      selected.clear();
    });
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
    final albums = tab == Collection.albums && album == null;
    final items = albums
        ? <Media>[]
        : finger != null && revision == s.revision
        ? visible
        : filtered(s);
    final columns = s.prefs['grid'] as int? ?? 3;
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
    columnsNow = columns;
    final removeStars =
        selected.isNotEmpty && selected.every(s.favourites.contains);
    final folders = s.albums
        .where((p) => p.name.toLowerCase().contains(search))
        .toList();
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 10, 6),
            child: Row(
              children: [
                if (album != null && !picking)
                  IconButton(
                    tooltip: 'Albums',
                    icon: const Icon(LucideIcons.arrowLeft),
                    onPressed: () => switchTab(Collection.albums),
                  ),
                Expanded(
                  child: Text(
                    picking
                        ? '${selected.length} selected'
                        : album == null
                        ? 'Library'
                        : title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style(
                      picking
                          ? 15
                          : album != null
                          ? 21
                          : 32,
                      710,
                    ),
                  ),
                ),
                if (picking) ...[
                  IconButton(
                    tooltip: 'Select all visible',
                    icon: const Icon(LucideIcons.listChecks),
                    onPressed: () => setState(() {
                      for (final m in items) {
                        select(m, true);
                      }
                    }),
                  ),
                  IconButton(
                    tooltip: 'Keep',
                    icon: Icon(LucideIcons.check, color: context.ink.lime),
                    onPressed: () => act(s, Decision.keep),
                  ),
                  IconButton(
                    tooltip: removeStars ? 'Unfavourite' : 'Favourite',
                    icon: Icon(
                      removeStars ? Icons.favorite : LucideIcons.heart,
                      color: context.ink.gold,
                    ),
                    onPressed: () => act(s, Decision.star),
                  ),
                  IconButton(
                    tooltip: 'Mark for deletion',
                    icon: Icon(LucideIcons.trash2, color: context.ink.coral),
                    onPressed: () => act(s, Decision.trash),
                  ),
                  IconButton(
                    tooltip: 'Cancel',
                    icon: const Icon(LucideIcons.x),
                    onPressed: () => setState(() {
                      picking = false;
                      totals = MediaTotals();
                      selected.clear();
                    }),
                  ),
                ] else if (!albums) ...[
                  IconButton(
                    tooltip: 'Grid size',
                    onPressed: () =>
                        s.set('grid', columns == 5 ? 2 : columns + 1),
                    icon: const Icon(LucideIcons.layoutGrid),
                  ),
                  IconButton(
                    tooltip: 'Sort',
                    onPressed: () async {
                      final result = await choose(context, 'Sort by', {
                        'Newest': tab == Collection.reviewed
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
                    },
                    icon: const Icon(LucideIcons.arrowUpDown),
                  ),
                  IconButton(
                    tooltip: 'Filter media',
                    onPressed: () async {
                      final result = await choose(context, 'Show', {
                        for (final f in [
                          'All media',
                          'Photos',
                          'Videos',
                          'Screenshots',
                        ])
                          f: f,
                      }, current: filter);
                      if (mounted && result != null) {
                        setState(() {
                          reset();
                          filter = result;
                        });
                      }
                    },
                    icon: Icon(
                      LucideIcons.listFilter,
                      color: filter == 'All media' ? null : context.ink.lime,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (picking)
            SizedBox(
              height: 96,
              child: Center(
                child: Text(
                  "${totals.types} · ${totals.weight}",
                  textAlign: TextAlign.center,
                  style: style(17, 680, context.ink.lime),
                ),
              ),
            )
          else ...[
            Padding(
              padding: gutter,
              child: TextField(
                controller: input,
                onChanged: (value) => setState(() {
                  reset();
                  search = value.trim().toLowerCase();
                }),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: context.ink.surface,
                  border: OutlineInputBorder(
                    borderSide: BorderSide.none,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  prefixIcon: const Icon(LucideIcons.search, size: 20),
                  hintText: albums
                      ? 'Search albums'
                      : 'Search file, month or date',
                  isDense: true,
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 15),
              child: Row(
                children: [
                  for (final c in Collection.values)
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(36, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => switchTab(c),
                      child: Text(
                        c.label,
                        style: style(
                          13,
                          600,
                          c == tab ? context.ink.lime : context.ink.muted,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (s.loading || loading) const LinearProgressIndicator(),
          Expanded(
            child: albums
                ? ListView.builder(
                    itemCount: folders.length,
                    itemBuilder: (context, i) {
                      final path = folders[i];
                      return ListTile(
                        leading: const Icon(LucideIcons.folder),
                        title: Text(path.name),
                        trailing: const Icon(LucideIcons.chevronRight),
                        onTap: loading
                            ? null
                            : () async {
                                setState(() => loading = true);
                                try {
                                  final keys = await s.gallery.album(path);
                                  if (mounted && tab == Collection.albums) {
                                    setState(() {
                                      album = keys;
                                      title = path.name;
                                      search = '';
                                      input.clear();
                                    });
                                  }
                                } catch (_) {
                                  if (context.mounted) {
                                    say(context, 'This album is unavailable.');
                                  }
                                } finally {
                                  if (mounted) setState(() => loading = false);
                                }
                              },
                      );
                    },
                  )
                : items.isEmpty
                ? SingleChildScrollView(
                    child: Message(
                      'No matches',
                      tab == Collection.stars
                          ? 'Favourite items by swiping up in a session.'
                          : 'Try another search or filter.',
                    ),
                  )
                : GestureDetector(
                    key: grid,
                    onLongPressStart: (d) =>
                        drag(d.globalPosition, start: true),
                    onLongPressMoveUpdate: (d) => drag(d.globalPosition),
                    onLongPressEnd: (_) => stop(),
                    onLongPressCancel: stop,
                    child: GridView.builder(
                      padding: EdgeInsets.zero,
                      controller: scroll,
                      itemCount: items.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: 3,
                        mainAxisSpacing: 3,
                      ),
                      itemBuilder: (context, i) {
                        final m = items[i];
                        final active = selected.contains(m.key);
                        final state = s.states[m.key] == Decision.trash
                            ? Decision.trash
                            : s.favourites.contains(m.key)
                            ? Decision.star
                            : null;
                        return Semantics(
                          label: m.title,
                          onLongPress: () => toggle(m),
                          selected: active,
                          button: true,
                          child: GestureDetector(
                            onTap: () =>
                                picking ? toggle(m) : preview(context, m),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                MediaTile(m, size: columns == 2 ? 560 : 320),
                                if (active)
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: context.ink.lime,
                                        width: 4,
                                      ),
                                    ),
                                  ),
                                if (!picking &&
                                    (state == Decision.star ||
                                        state == Decision.trash))
                                  Positioned(
                                    left: 4,
                                    top: 4,
                                    child: CircleAvatar(
                                      radius: 12,
                                      backgroundColor: Colors.black54,
                                      child: Icon(
                                        state == Decision.star
                                            ? LucideIcons.heart
                                            : LucideIcons.trash2,
                                        size: 15,
                                        color: state == Decision.star
                                            ? InkSet.dark.gold
                                            : InkSet.dark.coral,
                                      ),
                                    ),
                                  ),
                                if (picking)
                                  Positioned(
                                    right: 5,
                                    top: 5,
                                    child: CircleAvatar(
                                      radius: 12,
                                      backgroundColor: active
                                          ? context.ink.lime
                                          : Colors.black38,
                                      child: Icon(
                                        active
                                            ? LucideIcons.check
                                            : LucideIcons.circle,
                                        size: 18,
                                        color: active
                                            ? context.ink.contrast
                                            : Colors.white,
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
          ),
          if (!picking && !albums)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                '${items.length} items  ·  Hold and drag to select',
                style: style(12, 500, context.ink.muted),
              ),
            ),
        ],
      ),
    );
  }
}
