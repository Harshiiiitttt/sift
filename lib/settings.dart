import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;
import 'design.dart';
import 'gallery.dart';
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

const _themes = {'light': 'Light', 'dark': 'Dark', 'system': 'Auto'};
const _feel = {
  'relaxed': 'Relaxed',
  'balanced': 'Balanced',
  'sensitive': 'Sensitive',
};

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  static TimeOfDay _time(Sift s) =>
      TimeOfDay(hour: s.prefs['hour'] ?? 19, minute: s.prefs['minute'] ?? 0);

  static Future<void> _remind(BuildContext context, Sift s, bool enable) async {
    final time = _time(s);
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

  static Future<void> _pick<T>(
    BuildContext context,
    Sift s,
    String key,
    String name,
    Map<T, String> options,
    T value,
  ) async {
    final chosen = await choose(context, name, options, current: value);
    if (chosen != null) await s.set(key, chosen);
  }

  static Future<void> _clearCache(BuildContext context, Sift s) async {
    try {
      PaintingBinding.instance.imageCache.clear();
      await PreviewCache.clear();
      await PhotoManager.clearFileCache();
      s.discovery.clear();
      await s.db.delete('scans');
      if (context.mounted) say(context, 'Cache cleared.');
    } catch (_) {
      if (context.mounted) say(context, 'Some cache files are still in use.');
    }
  }

  static Future<void> _reset(BuildContext context, Sift s) async {
    if (await confirm(
      context,
      'Reset cleaning history?',
      'This removes sessions, statistics, Sift favourites and pending marks. Your gallery files and preferences stay unchanged.',
      'Reset',
    )) {
      await s.reset();
      if (context.mounted) {
        say(context, 'History reset. Your originals are untouched.');
      }
    }
  }

  static void _privacy(BuildContext context) => showDialog<void>(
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
  );

  // A sheet of related settings that follows changes made in it.
  static void _sheet(
    BuildContext context,
    String title,
    List<Widget> Function(BuildContext context, Sift s) rows,
  ) => showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    sheetAnimationStyle: context.transition,
    builder: (_) => Consumer(
      builder: (context, ref, _) {
        final s = ref.watch(siftProvider);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(title, style: style(20, 650, context.ink.text)),
                ),
                ...rows(context, s),
              ],
            ),
          ),
        );
      },
    ),
  );

  void _gestures(BuildContext context) =>
      _sheet(context, 'Swipe gestures', (context, s) {
        final c = context.ink;
        final names = _feel.keys.toList();
        return [
          _SettingsRow(
            icon: LucideIcons.arrowLeftRight,
            title: 'Reverse swipe directions',
            note: s.flag('reverse')
                ? 'Left keeps · Right marks for deletion'
                : 'Left marks for deletion · Right keeps',
            on: s.flag('reverse'),
            change: (v) => s.set('reverse', v),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Swipe sensitivity', style: style(15, 560, c.text)),
                const SizedBox(height: 2),
                Text(
                  'How far a photo travels before it counts',
                  style: style(12.5, 450, c.muted),
                ),
                const SizedBox(height: 6),
                SlideSwitch(
                  _feel.values.toList(),
                  names.indexOf(s.prefs['sensitivity'] ?? 'balanced'),
                  (i) => _set(s, 'sensitivity', names[i]),
                  track: c.soft,
                ),
              ],
            ),
          ),
          _SettingsRow(
            icon: LucideIcons.wind,
            title: 'Reduce motion',
            note: 'Skips animations throughout Sift',
            on: s.flag('motion'),
            change: (v) => s.set('motion', v),
          ),
        ];
      });

  void _daily(BuildContext context) => _sheet(
    context,
    'Daily reminder',
    (context, s) => [
      _SettingsRow(
        icon: LucideIcons.clock,
        title: 'Reminder time',
        value: s.flag('remind') ? _time(s).format(context) : 'Off',
        open: () => _remind(context, s, true),
      ),
      _SettingsRow(
        icon: LucideIcons.target,
        title: 'Daily goal',
        value: '${s.goal} items',
        open: () => _pick(context, s, 'goal', 'Daily goal', {
          for (final i in [5, 10, 20, 30, 50, 100]) i: '$i items',
        }, s.goal),
      ),
    ],
  );

  static void _set(Sift s, String key, Object value) {
    if (s.flag('haptic', true)) HapticFeedback.selectionClick();
    s.set(key, value);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = TickerMode.of(context)
        ? ref.watch(siftProvider)
        : ref.read(siftProvider);
    final c = context.ink;
    final themes = _themes.keys.toList();
    final locked = s.protectedAlbums.length;
    return SafeArea(
      bottom: false,
      child: ListView(
        key: const PageStorageKey('settings'),
        padding: EdgeInsets.only(bottom: context.navClearance),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 10, 22, 8),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Settings',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style(
                        28,
                        650,
                        c.text,
                      ).copyWith(letterSpacing: -.036 * 28),
                    ),
                  ),
                ),
                space,
                _OnDevice(() => _privacy(context)),
              ],
            ),
          ),
          _Impact(s),
          const _SectionLabel('Look & feel'),
          _SettingsGroup([
            _SettingsRow(
              icon: c == InkSet.dark ? LucideIcons.moon : LucideIcons.sun,
              title: 'Theme',
              trailing: SizedBox(
                width: MediaQuery.sizeOf(context).width < 360 ? 134 : 156,
                child: SlideSwitch(
                  _themes.values.toList(),
                  themes.indexOf(s.prefs['theme'] ?? 'dark'),
                  (i) => _set(s, 'theme', themes[i]),
                  height: 32,
                  size: 12.5,
                  track: c.soft,
                ),
              ),
            ),
            _SettingsRow(
              icon: LucideIcons.arrowLeftRight,
              title: 'Swipe gestures',
              note:
                  '${s.flag('reverse') ? 'Right deletes' : 'Left deletes'} · ${_feel[s.prefs['sensitivity'] ?? 'balanced']}',
              open: () => _gestures(context),
            ),
            _SettingsRow(
              icon: LucideIcons.vibrate,
              title: 'Haptic feedback',
              on: s.flag('haptic', true),
              change: (v) => s.set('haptic', v),
            ),
          ]),
          const _SectionLabel('Sessions'),
          _SettingsGroup([
            _SettingsRow(
              icon: LucideIcons.layers,
              title: 'Default session',
              value: sizes[s.limit] ?? '${s.limit} items',
              open: () => _pick(context, s, 'limit', 'Default session size', {
                for (final e in sizes.entries) ...{
                  if (e.key == 50) 25: '25 items',
                  e.key: e.value,
                },
              }, s.limit),
            ),
            _SettingsRow(
              icon: LucideIcons.video,
              title: 'Include videos',
              on: s.flag('videos', true),
              change: (v) => s.set('videos', v),
            ),
            _SettingsRow(
              icon: LucideIcons.bell,
              title: 'Daily reminder',
              note:
                  '${s.flag('remind') ? _time(s).format(context) : 'Off'} · ${s.goal} items goal',
              on: s.flag('remind'),
              change: (v) => _remind(context, s, v),
              open: () => _daily(context),
            ),
          ]),
          const _SectionLabel('Privacy & data'),
          _SettingsGroup([
            _SettingsRow(
              icon: LucideIcons.lock,
              title: 'Protected albums',
              value: locked == 0 ? 'None' : '$locked locked',
              accent: locked > 0,
              open: () => showModalBottomSheet<void>(
                context: context,
                useRootNavigator: true,
                useSafeArea: true,
                isScrollControlled: true,
                sheetAnimationStyle: context.transition,
                builder: (_) => const ProtectedAlbums(),
              ),
            ),
            _SettingsRow(
              icon: LucideIcons.image,
              title: 'Gallery access',
              value: s.permission == PermissionState.limited
                  ? 'Selected items'
                  : s.access
                  ? 'Full access'
                  : 'Not granted',
              outside: true,
              open: PhotoManager.openSetting,
            ),
            if (s.permission == PermissionState.limited)
              _SettingsRow(
                icon: LucideIcons.images,
                title: 'Change selected photos',
                open: () async {
                  await PhotoManager.presentLimited(type: RequestType.common);
                  await s.refresh();
                },
              ),
            _SettingsRow(
              icon: LucideIcons.eraser,
              title: 'Clear cache',
              note: 'Previews and smart scan results',
              open: () => _clearCache(context, s),
            ),
            _SettingsRow(
              icon: LucideIcons.rotateCcw,
              title: 'Reset cleaning history',
              danger: true,
              open: () => _reset(context, s),
            ),
          ]),
          const SizedBox(height: 4),
          for (final (icon, title, value, open) in [
            (
              LucideIcons.shield,
              'Privacy policy',
              null,
              () => _privacy(context),
            ),
            (
              LucideIcons.info,
              'Version & licences',
              'Sift 1.1.0 (3)',
              () => showLicensePage(
                context: context,
                applicationName: 'Sift',
                applicationVersion: '1.1.0 (3)',
                applicationIcon: const Mark(size: 54),
              ),
            ),
          ])
            Material(
              type: MaterialType.transparency,
              child: Semantics(
                button: true,
                child: InkWell(
                  onTap: open,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Row(
                        children: [
                          Icon(icon, size: 16, color: c.muted),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: style(13.5, 500, c.muted),
                            ),
                          ),
                          if (value != null)
                            Text(value, style: style(13, 450, c.muted).tabular),
                        ],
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
}

class _OnDevice extends StatelessWidget {
  const _OnDevice(this.open);
  final VoidCallback open;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    return Tooltip(
      message: 'Privacy at Sift',
      child: TextButton(
        onPressed: open,
        style: TextButton.styleFrom(
          // Drawn 32 high inside a 48 high target.
          minimumSize: const Size(48, 32),
          tapTargetSize: MaterialTapTargetSize.padded,
          visualDensity: VisualDensity.standard,
          padding: const EdgeInsets.symmetric(horizontal: 11),
          backgroundColor: c.well,
          foregroundColor: c.text,
          side: BorderSide(color: c.line),
          shape: const StadiumBorder(),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.shieldCheck, size: 14, color: c.lime),
            const SizedBox(width: 6),
            Text('On-device', style: style(12.5, 550, c.text)),
          ],
        ),
      ),
    );
  }
}

// Space won back so far, on the way to the next milestone.
class _Impact extends StatelessWidget {
  const _Impact(this.s);
  final Sift s;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final next = milestones.firstWhere((m) => m > s.recovered, orElse: () => 0);
    final share = next == 0 ? 1.0 : (s.recovered / next).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
      child: Panel(
        radius: 20,
        padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
        onTap: () => context.push('/stats'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Statistics', style: style(12.5, 550, c.muted)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text.rich(
                          TextSpan(
                            text: bytes(
                              s.recovered,
                              s.recovered < 1000000000 ? 1 : 2,
                            ),
                            children: [
                              TextSpan(
                                text: '  freed',
                                style: style(
                                  14.5,
                                  500,
                                  c.muted,
                                ).copyWith(letterSpacing: 0),
                              ),
                            ],
                          ),
                          maxLines: 1,
                          style: style(34, 650, c.text)
                              .copyWith(letterSpacing: -.042 * 34, height: 1.2)
                              .tabular,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                CircleAvatar(
                  radius: 16,
                  backgroundColor: c.soft,
                  child: Icon(
                    LucideIcons.chevronRight,
                    size: 16,
                    color: c.text,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Semantics(
              label: next == 0
                  ? 'All milestones reached'
                  : '${(share * 100).floor()} percent of the way to ${milestoneLabel(next)}',
              excludeSemantics: true,
              child: Meter(share, thickness: 4, track: c.line),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${NumberFormat.decimalPattern().format(s.reviews.length)} reviewed · ${tally(s.rounds.length, 'session')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style(12.5, 450, c.muted).tabular,
                  ),
                ),
                space,
                Text(
                  next == 0
                      ? 'All milestones reached'
                      : 'Next: ${milestoneLabel(next)}',
                  style: style(12.5, 600, c.lime).tabular,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 0, 24, 6),
    child: Semantics(
      header: true,
      child: Text(label, style: style(13, 600, context.ink.muted)),
    ),
  );
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup(this.rows);
  final List<Widget> rows;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
    child: Panel(
      radius: 20,
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (i, row) in rows.indexed) ...[
            // Starts under the words, clear of the icons.
            if (i > 0) const Divider(indent: 63, endIndent: 14),
            row,
          ],
        ],
      ),
    ),
  );
}

// An icon, a name, and a way to see or change it. A row with a switch flips it
// when tapped, unless it also opens something.
class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    this.note,
    this.value,
    this.trailing,
    this.on,
    this.change,
    this.open,
    this.accent = false,
    this.danger = false,
    this.outside = false,
  });
  final IconData icon;
  final String title;
  final String? note, value;
  final Widget? trailing;
  final bool? on;
  final ValueChanged<bool>? change;
  final VoidCallback? open;
  // [outside] leaves the app.
  final bool accent, danger, outside;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final flips = on != null && open == null;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent ? c.leaf : c.soft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                icon,
                size: 18,
                color: danger
                    ? c.dangerText
                    : accent
                    ? c.lime
                    : c.text,
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: style(15, 560, danger ? c.dangerText : c.text),
                    ),
                    if (note != null)
                      Text(
                        note!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: style(12.5, 450, c.muted).tabular,
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            if (value != null)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .3,
                ),
                child: Text(
                  value!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style(13.5, 500, c.muted).tabular,
                ),
              ),
            ?trailing,
            if (on != null)
              flips
                  ? ExcludeSemantics(child: _Toggle(on!))
                  : Semantics(
                      label: title,
                      toggled: on,
                      onTap: () => change!(!on!),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => change!(!on!),
                        // Fills the height of the row.
                        child: SizedBox(
                          height: 48,
                          child: Center(child: _Toggle(on!)),
                        ),
                      ),
                    )
            else if (open != null && !danger) ...[
              const SizedBox(width: 6),
              Icon(
                outside ? LucideIcons.arrowUpRight : LucideIcons.chevronRight,
                size: 16,
                color: c.muted,
              ),
            ],
          ],
        ),
      ),
    );
    if (open == null && !flips) return row;
    return Material(
      type: MaterialType.transparency,
      child: Semantics(
        button: !flips,
        toggled: flips ? on : null,
        child: InkWell(onTap: flips ? () => change!(!on!) : open, child: row),
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle(this.on);
  final bool on;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final time = context.time(Motion.filter);
    return AnimatedContainer(
      duration: time,
      curve: Curves.easeOutCubic,
      width: 44,
      height: 26,
      padding: const EdgeInsets.all(3),
      decoration: ShapeDecoration(
        shape: StadiumBorder(side: BorderSide(color: on ? c.lime : c.muted)),
        color: on ? c.lime : c.soft,
      ),
      child: AnimatedAlign(
        duration: time,
        curve: Curves.easeOutCubic,
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        child: AnimatedContainer(
          duration: time,
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on ? c.contrast : c.muted,
          ),
        ),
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
