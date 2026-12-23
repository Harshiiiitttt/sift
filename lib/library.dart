import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'design.dart';
import 'gallery.dart';
import 'media.dart';
import 'store.dart';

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

class _LibraryPageState extends ConsumerState<LibraryPage> {
  Collection tab = Collection.all;
  Set<String>? album;
  String title = '', search = '', filter = 'All media', order = 'Newest';
  final selected = <String>{};
  bool picking = false, loading = false;
  final input = TextEditingController();
  final scroll = ScrollController();
  @override
  void dispose() {
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void reset() {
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
      if (tab == Collection.stars && s.states[m.key] != Decision.star) {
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
    if (!selected.remove(m.key)) selected.add(m.key);
    picking = selected.isNotEmpty;
  });
  Future<void> act(Sift s, Decision action) async {
    await s.decide({
      for (final k in selected)
        if (s.byKey[k] != null) s.byKey[k]!: action,
    });
    if (!mounted) return;
    setState(() {
      picking = false;
      selected.clear();
    });
    say(context, switch (action) {
      Decision.star => 'Saved to Sift favourites.',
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
    final items = albums ? <Media>[] : filtered(s);
    final columns = s.prefs['grid'] as int? ?? 3;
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
                    style: style(picking || album != null ? 21 : 32, 710),
                  ),
                ),
                if (picking) ...[
                  IconButton(
                    tooltip: 'Select all visible',
                    icon: const Icon(LucideIcons.listChecks),
                    onPressed: () => setState(
                      () => selected.addAll(items.map((m) => m.key)),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Keep',
                    icon: Icon(LucideIcons.check, color: context.ink.lime),
                    onPressed: () => act(s, Decision.keep),
                  ),
                  IconButton(
                    tooltip: 'Favourite',
                    icon: Icon(LucideIcons.heart, color: context.ink.gold),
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
          if (!picking) ...[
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
                : GridView.builder(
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
                      final state = s.states[m.key];
                      return Semantics(
                        label: m.title,
                        selected: active,
                        button: true,
                        child: GestureDetector(
                          onLongPress: () => toggle(m),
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
          if (!picking && !albums)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                '${items.length} items  ·  Hold to select',
                style: style(12, 500, context.ink.muted),
              ),
            ),
        ],
      ),
    );
  }
}
