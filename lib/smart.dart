import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sqflite/sqflite.dart';
import 'analysis.dart';
import 'design.dart';
import 'gallery.dart';
import 'media.dart';
import 'session.dart';
import 'store.dart';

enum SmartMode {
  screenshots(
    'Screenshots',
    'Sort by text on your device',
    LucideIcons.scanLine,
  ),
  duplicates(
    'Duplicate photos',
    'Compare identical file contents',
    LucideIcons.copy,
  ),
  similar(
    'Similar photos',
    'Compare lookalikes side by side',
    LucideIcons.galleryHorizontalEnd,
  ),
  blur('Blurry photos', 'Check for soft focus', LucideIcons.focus);

  const SmartMode(this.title, this.hint, this.icon);
  final String title, hint;
  final IconData icon;
}

class SmartPage extends ConsumerStatefulWidget {
  const SmartPage(this.mode, {super.key});
  final SmartMode mode;
  @override
  ConsumerState<SmartPage> createState() => _SmartPageState();
}

class _SmartPageState extends ConsumerState<SmartPage> {
  int checked = 0, total = 0, failed = 0;
  bool scanning = true;
  String? error;
  Map<String, List<String>> results = {};
  SmartMode get mode => widget.mode;
  @override
  void initState() {
    super.initState();
    scan();
  }

  Future<void> scan() async {
    final s = ref.read(siftProvider);
    if (s.loading) {
      await s.indexReady;
      if (!mounted) return;
    }
    final images = s.images;
    final groups = <String, List<String>>{};
    final hashes = <String, int>{};
    try {
      final counts = <int, int>{};
      if (mode == SmartMode.duplicates) {
        for (final m in images) {
          counts[m.size] = (counts[m.size] ?? 0) + 1;
        }
      }
      final candidates = images
          .where(
            (m) => switch (mode) {
              SmartMode.screenshots => m.screenshot,
              SmartMode.duplicates =>
                counts[m.size]! > 1 || counts.containsKey(0),
              _ => true,
            },
          )
          .toList();
      total = candidates.length;
      final paint = Stopwatch()..start();
      for (int start = 0; start < candidates.length; start += 96) {
        if (!mounted) return;
        final chunk = candidates.skip(start).take(96).toList();
        final cache = {
          for (final row in await s.db.query(
            'scans',
            where: 'media IN (${List.filled(chunk.length, '?').join(',')})',
            whereArgs: chunk.map((m) => m.scanKey).toList(),
          ))
            row['media']: row,
        };
        final writes = s.db.batch();
        for (final m in chunk) {
          if (!mounted) return;
          final row = cache[m.scanKey] ?? {'media': m.scanKey};
          String? group;
          try {
            if (mode == SmartMode.screenshots) {
              group = row['category'] as String?;
              if (group == null) {
                group = 'Other';
                final thumb = await m.thumbnail(1280);
                if (thumb == null) throw StateError('No thumbnail');
                final text = await device.invokeMethod<String>('read', thumb);
                group = classify('${m.title}\n${text ?? ""}');
                writes.insert('scans', {
                  ...row,
                  'category': group,
                }, conflictAlgorithm: ConflictAlgorithm.replace);
              }
            } else if (mode == SmartMode.duplicates) {
              group = row['hash'] as String?;
              if (group == null) {
                final file = await m.file(original: true);
                if (file == null) throw StateError('Original unavailable');
                group = await compute(fileDigest, file.path);
                if (!mounted) return;
                writes.insert('scans', {
                  ...row,
                  'hash': group,
                }, conflictAlgorithm: ConflictAlgorithm.replace);
              }
            } else {
              int? hash = row['visual'] as int?;
              double? focus = row['focus'] as double?;
              if (hash == null || focus == null) {
                final data = await m.thumbnail(320);
                if (data == null) throw StateError('No thumbnail');
                final info = await compute(features, data);
                hash = info.hash;
                focus = info.focus;
                if (!mounted) return;
                writes.insert('scans', {
                  ...row,
                  'visual': hash,
                  'focus': focus,
                }, conflictAlgorithm: ConflictAlgorithm.replace);
              }
              if (mode == SmartMode.similar) {
                hashes[m.key] = hash;
              } else if (focus < 85) {
                group = 'Potentially blurry';
              }
            }
          } catch (_) {
            failed++;
          }
          if (group != null) (groups[group] ??= []).add(m.key);
          checked++;
          if (paint.elapsedMilliseconds > 150 && mounted) {
            paint.reset();
            setState(() {
              results = groups;
            });
          }
        }
        if (writes.length > 0) await writes.commit(noResult: true);
      }
      if (mode == SmartMode.duplicates) {
        groups.removeWhere((k, v) => v.length < 2);
      }
      if (mode == SmartMode.similar) {
        for (final keys in await compute(similar, hashes)) {
          groups[keys.first] = keys;
        }
      }
      results = groups;
    } catch (_) {
      error = 'The scan stopped. Try again after refreshing the gallery.';
    } finally {
      if (mounted) setState(() => scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(siftProvider);
    final paired = mode == SmartMode.duplicates || mode == SmartMode.similar;
    final groups = <String, List<Media>>{};
    for (final e in results.entries) {
      final items = e.value
          .map((k) => s.byKey[k])
          .whereType<Media>()
          .where((m) => s.states[m.key] != Decision.trash)
          .toList();
      if (items.length >= (paired ? 2 : 1)) groups[e.key] = items;
    }
    final labels = groups.keys.toList();
    return Scaffold(
      appBar: AppBar(title: Text(mode.title)),
      body: SafeArea(
        child: scanning && groups.isEmpty
            ? Center(
                child: Padding(
                  padding: gutter,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(mode.icon, size: 40, color: context.ink.lime),
                      gap,
                      Text('Scanning on this phone', style: style(20, 650)),
                      gap,
                      LinearProgressIndicator(
                        value: total == 0 ? null : checked / total,
                      ),
                      gap,
                      Text('$checked of $total'),
                      gap,
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Stop scan'),
                      ),
                    ],
                  ),
                ),
              )
            : Column(
                children: [
                  if (scanning)
                    LinearProgressIndicator(
                      value: total == 0 ? null : checked / total,
                    ),
                  Padding(
                    padding: gutter,
                    child: Text(
                      error ??
                          '$checked checked${failed == 0 ? "" : " · $failed unavailable or unreadable"}. Review suggestions before deciding.',
                      style: style(14, 500, context.ink.muted),
                    ),
                  ),
                  gap,
                  Expanded(
                    child: groups.isEmpty
                        ? const Message(
                            'No matches',
                            'No more suggestions in the accessible gallery.',
                            icon: LucideIcons.check,
                          )
                        : ListView.builder(
                            itemCount: groups.length,
                            itemBuilder: (context, i) {
                              final items = groups[labels[i]]!;
                              final name = paired
                                  ? '${mode == SmartMode.similar ? "Similar" : "Identical"} set ${i + 1}'
                                  : labels[i];
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Heading(
                                    '$name · ${items.length}',
                                    action: paired ? 'Compare' : 'Sift',
                                    onTap: () => paired
                                        ? battle(context, s, items)
                                        : begin(context, s, name, items),
                                  ),
                                  SizedBox(
                                    height: 136,
                                    child: ListView.separated(
                                      scrollDirection: Axis.horizontal,
                                      padding: gutter,
                                      itemCount: items.length,
                                      separatorBuilder: (_, i) =>
                                          const SizedBox(width: 6),
                                      itemBuilder: (context, j) {
                                        final m = items[j];
                                        return GestureDetector(
                                          onTap: () => preview(context, m),
                                          child: SizedBox(
                                            width: 108,
                                            child: MediaTile(m, radius: 10),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                  if (!paired)
                                    Padding(
                                      padding: gutter,
                                      child: Text(
                                        '${s.reviewedIn(items)} reviewed',
                                        style: style(
                                          13,
                                          500,
                                          context.ink.muted,
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                  ),
                ],
              ),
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
                              if (s.states[pair[i].key] == Decision.star)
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
      Decision keep(Media m) =>
          s.states[m.key] == Decision.star ? Decision.star : Decision.keep;
      await s.decide({
        for (int i = 0; i < 2; i++)
          pair[i]: choice == 2 || choice == i ? keep(pair[i]) : Decision.trash,
      });
      if (choice == 1) winner = challenger;
    }
  }
}
