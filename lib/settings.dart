import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;
import 'design.dart';
import 'gallery.dart';
import 'library.dart' show tally;
import 'store.dart';
import 'thumbnail_cache.dart';

Future<bool> reminder(bool enable, TimeOfDay time) async {
  final plugin = FlutterLocalNotificationsPlugin();
  await plugin.initialize(
    const InitializationSettings(
      android: AndroidInitializationSettings('ic_sift'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestSoundPermission: false,
        requestBadgePermission: false,
      ),
    ),
  );
  if (!enable) {
    await plugin.cancel(1);
    return true;
  }
  final granted =
      await plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission() ??
      await plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, sound: true);
  if (granted != true) return false;
  zones.initializeTimeZones();
  final loc = tz.getLocation((await device.invokeMethod<String>('zone'))!);
  final now = tz.TZDateTime.now(loc);
  var when = tz.TZDateTime(
    loc,
    now.year,
    now.month,
    now.day,
    time.hour,
    time.minute,
  );
  if (!when.isAfter(now)) {
    when = tz.TZDateTime(
      loc,
      now.year,
      now.month,
      now.day + 1,
      time.hour,
      time.minute,
    );
  }
  await plugin.zonedSchedule(
    1,
    'Time to sift',
    'Take a moment to sort your gallery.',
    when,
    const NotificationDetails(
      android: AndroidNotificationDetails('daily', 'Daily cleanup'),
      iOS: DarwinNotificationDetails(),
    ),
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    matchDateTimeComponents: DateTimeComponents.time,
  );
  return true;
}

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = TickerMode.of(context)
        ? ref.watch(siftProvider)
        : ref.read(siftProvider);
    Widget toggle(
      String key,
      String name, {
      bool initial = false,
      String? note,
    }) => SwitchListTile(
      title: Text(name),
      subtitle: note == null ? null : Text(note),
      value: s.flag(key, initial),
      onChanged: (v) => s.set(key, v),
    );
    Widget option<T>(
      String key,
      String name,
      Map<T, String> options,
      T value,
    ) => ListTile(
      title: Text(name),
      trailing: Text(options[value]!, style: style(14, 550, context.ink.lime)),
      onTap: () async {
        final chosen = await choose(context, name, options, current: value);
        if (chosen != null) await s.set(key, chosen);
      },
    );
    final time = TimeOfDay(
      hour: s.prefs['hour'] ?? 19,
      minute: s.prefs['minute'] ?? 0,
    );
    Future<void> changeTime(bool enable) async {
      final selected = enable
          ? await showTimePicker(context: context, initialTime: time)
          : time;
      if (selected == null) return;
      try {
        if (!await reminder(enable, selected)) {
          if (context.mounted) {
            say(
              context,
              'Allow notifications in system settings to enable reminders.',
            );
          }
          return;
        }
        await s.set('hour', selected.hour);
        await s.set('minute', selected.minute);
        await s.set('remind', enable);
      } catch (_) {
        if (context.mounted) {
          say(context, 'Could not update your local reminder.');
        }
      }
    }

    return SafeArea(
      bottom: false,
      child: ListView(
        key: const PageStorageKey('settings'),
        padding: EdgeInsets.only(bottom: context.navClearance),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
            child: Text('Settings', style: style(32, 730)),
          ),
          Padding(
            padding: gutter,
            child: GroupCard([
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 5,
                ),
                horizontalTitleGap: 12,
                leading: Icon(
                  LucideIcons.chartColumn,
                  color: context.ink.text,
                  size: 29,
                ),
                subtitle: Text(
                  '${bytes(s.recovered)} deleted · ${s.reviews.length} reviewed',
                ),
                title: const Text('Statistics'),
                trailing: const Icon(LucideIcons.chevronRight),
                onTap: () => context.push('/stats'),
              ),
            ]),
          ),
          const Heading('Appearance & gestures'),
          Padding(
            padding: gutter,
            child: GroupCard([
              option<String>('theme', 'Theme', {
                'dark': 'Dark',
                'light': 'Light',
                'system': 'System',
              }, s.prefs['theme'] ?? 'dark'),
              toggle('haptic', 'Haptic feedback', initial: true),
              toggle('motion', 'Reduce motion'),
              toggle(
                'reverse',
                'Reverse swipe directions',
                note: s.flag('reverse')
                    ? 'Left keeps · Right marks for deletion'
                    : 'Left marks for deletion · Right keeps',
              ),
              option<String>(
                'sensitivity',
                'Swipe sensitivity',
                {
                  'relaxed': 'Relaxed',
                  'balanced': 'Balanced',
                  'sensitive': 'Sensitive',
                },
                s.prefs['sensitivity'] ?? 'balanced',
              ),
            ]),
          ),
          const Heading('Sessions'),
          Padding(
            padding: gutter,
            child: GroupCard([
              option('limit', 'Default session size', {
                for (final e in sizes.entries) ...{
                  if (e.key == 50) 25: '25 items',
                  e.key: e.value,
                },
              }, s.limit),
              toggle('videos', 'Include videos', initial: true),
              option('goal', 'Daily goal', {
                for (final i in [5, 10, 20, 30, 50, 100]) i: '$i items',
              }, s.goal),
              SwitchListTile(
                title: const Text('Daily reminder'),
                value: s.flag('remind'),
                onChanged: changeTime,
              ),
              if (s.flag('remind'))
                ListTile(
                  title: const Text('Reminder time'),
                  trailing: Text(
                    time.format(context),
                    style: style(14, 550, context.ink.lime),
                  ),
                  onTap: () => changeTime(true),
                ),
            ]),
          ),
          const Heading('Privacy & storage'),
          Padding(
            padding: gutter,
            child: GroupCard([
              ListTile(
                title: const Text('Gallery access'),
                subtitle: Text(
                  s.permission == PermissionState.limited
                      ? 'Selected items'
                      : s.access
                      ? 'Full access'
                      : 'Not granted',
                ),
                onTap: PhotoManager.openSetting,
                trailing: const Icon(LucideIcons.arrowUpRight),
              ),
              if (s.permission == PermissionState.limited)
                ListTile(
                  title: const Text('Change selected photos'),
                  onTap: () async {
                    await PhotoManager.presentLimited(type: RequestType.common);
                    await s.refresh();
                  },
                ),
              ListTile(
                title: const Text('Protected albums'),
                subtitle: Text(
                  s.protectedAlbums.isEmpty
                      ? 'Keep albums out of cleanup'
                      : tally(s.protectedAlbums.length, 'album'),
                ),
                trailing: const Icon(LucideIcons.chevronRight),
                onTap: () => showModalBottomSheet<void>(
                  context: context,
                  useRootNavigator: true,
                  useSafeArea: true,
                  isScrollControlled: true,
                  sheetAnimationStyle: context.transition,
                  builder: (_) => const ProtectedAlbums(),
                ),
              ),
              ListTile(
                title: const Text('Clear cache'),
                subtitle: const Text('Previews and smart scan results'),
                onTap: () async {
                  try {
                    PaintingBinding.instance.imageCache.clear();
                    await PreviewCache.clear();
                    await PhotoManager.clearFileCache();
                    s.discovery.clear();
                    await s.db.delete('scans');
                    if (context.mounted) say(context, 'Cache cleared.');
                  } catch (_) {
                    if (context.mounted) {
                      say(context, 'Some cache files are still in use.');
                    }
                  }
                },
              ),
              ListTile(
                title: Text(
                  'Reset cleaning history',
                  style: TextStyle(color: context.ink.dangerText),
                ),
                onTap: () async {
                  if (await confirm(
                    context,
                    'Reset cleaning history?',
                    'This removes sessions, statistics, Sift favourites and pending marks. Your gallery files and preferences stay unchanged.',
                    'Reset',
                  )) {
                    await s.reset();
                    if (context.mounted) {
                      say(
                        context,
                        'History reset. Your originals are untouched.',
                      );
                    }
                  }
                },
              ),
              ListTile(
                title: const Text('Privacy policy'),
                onTap: () => showDialog(
                  animationStyle: context.transition,
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Privacy at Sift'),
                    scrollable: true,
                    content: const Text(
                      'Sift reads only the media you allow. It does not upload your photos, videos or gallery metadata. There are no accounts, ads or analytics.\n\nReview history, file identifiers, sizes, preferences and scan fingerprints are kept on this phone. Screenshot text is classified locally and discarded. Previews may be cached. Clear the cache or reset your history in Settings.\n\nFavourites live in Sift. Only a confirmed deletion changes originals. Your device may sync deletions through its own photo service. You can revoke gallery access and disable reminders in system settings.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('Done'),
                      ),
                    ],
                  ),
                ),
              ),
              ListTile(
                title: const Text('Version & licences'),
                subtitle: const Text('Sift 1.1.0 (3)'),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'Sift',
                  applicationVersion: '1.1.0 (3)',
                  applicationIcon: const Mark(size: 54),
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

class ProtectedAlbums extends ConsumerStatefulWidget {
  const ProtectedAlbums({super.key});
  @override
  ConsumerState<ProtectedAlbums> createState() => _ProtectedAlbumsState();
}

class _ProtectedAlbumsState extends ConsumerState<ProtectedAlbums> {
  final saving = <String>{};
  late final loaded = ref.read(siftProvider).loadAlbums();

  Future<void> change(Sift s, AssetPathEntity album, bool on) async {
    setState(() => saving.add(album.id));
    try {
      await s.protect(album, on);
    } catch (_) {
      if (mounted) say(context, 'This album is unavailable.');
    } finally {
      if (mounted) setState(() => saving.remove(album.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(siftProvider);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: gutter,
              child: Text('Protected albums', style: style(21, 700)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Text(
                'Left out of sessions and cleanup suggestions. Still in your Library.',
                style: style(13, 470, context.ink.muted),
              ),
            ),
            Flexible(
              child: FutureBuilder(
                future: loaded,
                builder: (context, snap) => s.albums.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          snap.hasError
                              ? 'Could not load albums.'
                              : snap.connectionState == ConnectionState.done
                              ? 'No albums found.'
                              : 'Loading albums…',
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        itemCount: s.albums.length,
                        itemBuilder: (context, i) {
                          final album = s.albums[i];
                          final on = s.protectedAlbums.contains(album.id);
                          return SwitchListTile(
                            secondary: Icon(
                              on ? LucideIcons.lock : LucideIcons.folder,
                              color: on ? context.ink.lime : null,
                            ),
                            title: Text(album.name),
                            value: on,
                            onChanged: saving.contains(album.id)
                                ? null
                                : (v) => change(s, album, v),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
