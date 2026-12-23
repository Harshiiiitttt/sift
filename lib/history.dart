import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'design.dart';
import 'gallery.dart';
import 'media.dart';
import 'store.dart';

Future<void> showSession(BuildContext context, Round round) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      sheetAnimationStyle: context.transition,
      builder: (_) =>
          FractionallySizedBox(heightFactor: .9, child: SessionHistory(round)),
    );

String _name(Decision d) => switch (d) {
  Decision.keep => 'Kept',
  Decision.star => 'Favourited',
  Decision.trash => 'Marked',
};

// What was decided in one session, with a way to change each choice now.
class SessionHistory extends ConsumerStatefulWidget {
  const SessionHistory(this.round, {super.key});
  final Round round;
  @override
  ConsumerState<SessionHistory> createState() => _SessionHistoryState();
}

class _SessionHistoryState extends ConsumerState<SessionHistory> {
  late final log = ref.read(siftProvider).decisions(widget.round);
  Decision? filter;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(siftProvider);
    final c = context.ink;
    return FutureBuilder(
      future: log,
      builder: (context, snap) {
        final all = snap.data ?? const <String, Decision>{};
        final shown = [
          for (final e in all.entries)
            if (s.byKey[e.key] != null && (filter == null || e.value == filter))
              (s.byKey[e.key]!, e.value),
        ];
        final gone = all.keys.where((k) => !s.byKey.containsKey(k)).length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: gutter,
              child: Text(widget.round.label, style: style(22, 710)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text(
                [
                  DateFormat.yMMMd().format(
                    DateTime.fromMillisecondsSinceEpoch(widget.round.started),
                  ),
                  '${all.length} reviewed',
                  if (gone > 0) '$gone no longer in your gallery',
                ].join('  ·  '),
                style: style(13, 480, c.muted),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: gutter,
              child: Row(
                children: [
                  for (final d in [
                    null,
                    for (final d in const [
                      Decision.keep,
                      Decision.star,
                      Decision.trash,
                    ])
                      if (all.containsValue(d)) d,
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterPill(
                        d == null ? 'All' : _name(d),
                        selected: d == filter,
                        onTap: () => setState(() => filter = d),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: snap.hasError
                  ? const Message(
                      'History unavailable',
                      'Could not read this session.',
                    )
                  : !snap.hasData
                  ? const SizedBox.shrink()
                  : shown.isEmpty
                  ? const Message(
                      'Nothing to show',
                      'These items are no longer in your gallery.',
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 20),
                      itemCount: shown.length,
                      itemBuilder: (context, i) =>
                          _row(context, s, shown[i].$1, shown[i].$2),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _row(BuildContext context, Sift s, Media m, Decision then) {
    final c = context.ink;
    final now = s.states[m.key];
    final marked = now == Decision.trash;
    return ListTile(
      key: ValueKey(m.key),
      leading: SizedBox.square(
        dimension: 52,
        child: MediaTile(m, radius: 11, duration: false),
      ),
      title: Text(m.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        now == null || now == then
            ? '${_name(then)}  ·  ${m.weight}'
            : '${_name(then)}, now ${_name(now).toLowerCase()}  ·  ${m.weight}',
        style: TextStyle(color: marked ? c.dangerText : null),
      ),
      trailing: RoundButton(
        tooltip: marked ? 'Restore to kept' : 'Mark for deletion',
        icon: Icon(marked ? LucideIcons.undo2 : LucideIcons.trash2),
        onPressed: s.deleting
            ? null
            : () async {
                try {
                  await s.decide({m: marked ? Decision.keep : Decision.trash});
                } catch (_) {
                  if (context.mounted) {
                    say(context, 'Could not save. Try again.');
                  }
                }
              },
      ),
      onTap: () => preview(context, m),
    );
  }
}
