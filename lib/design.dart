import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class InkSet {
  final Color bg, surface, lime, text, muted, coral, line, gold;
  const InkSet(
    this.bg,
    this.surface,
    this.lime,
    this.text,
    this.muted,
    this.coral,
    this.line,
    this.gold,
  );
  static const dark = InkSet(
    Color(0xff101010),
    Color(0xff1b1b1b),
    Color(0xffc5f4a5),
    Color(0xfff5f5f5),
    Color(0xff929292),
    Color(0xffff6b6b),
    Color(0xff2a2a2a),
    Color(0xfff4c76b),
  );
  static const light = InkSet(
    Color(0xfff7f8f4),
    Color(0xffffffff),
    Color(0xff426b2f),
    Color(0xff171a16),
    Color(0xff62665f),
    Color(0xffd94040),
    Color(0xffe3e6de),
    Color(0xff946200),
  );
  Color get contrast => this == dark ? dark.bg : light.surface;

  ThemeData theme() {
    final brightness = this == dark ? Brightness.dark : Brightness.light;
    final colors = ColorScheme.fromSeed(seedColor: lime, brightness: brightness)
        .copyWith(
          primary: lime,
          onPrimary: contrast,
          surface: surface,
          onSurface: text,
          onSurfaceVariant: muted,
          outlineVariant: line,
          error: coral,
        );
    final base = ThemeData(
      fontFamily: 'Inter',
      brightness: brightness,
      colorScheme: colors,
    );
    return base.copyWith(
      scaffoldBackgroundColor: bg,
      dividerColor: line,
      textTheme: base.textTheme.apply(bodyColor: text, displayColor: text),
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        foregroundColor: text,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        titleTextStyle: style(17, 700, text),
        systemOverlayStyle: this == dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: muted,
        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
        titleTextStyle: style(15, 550, text),
        subtitleTextStyle: style(13, 450, muted),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        showDragHandle: true,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 54),
          textStyle: style(16, 650),
          shape: const StadiumBorder(),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        linearTrackColor: line,
        linearMinHeight: 5,
        borderRadius: BorderRadius.circular(8),
      ),
    );
  }
}

extension Design on BuildContext {
  InkSet get ink =>
      Theme.of(this).brightness == Brightness.dark ? InkSet.dark : InkSet.light;
  bool get still => MediaQuery.disableAnimationsOf(this);
}

TextStyle style(double size, [double weight = 500, Color? color]) => TextStyle(
  fontFamily: 'Inter',
  fontSize: size,
  color: color,
  fontWeight: FontWeight.values[(weight / 100).round().clamp(1, 9) - 1],
  fontVariations: [FontVariation('wght', weight)],
  letterSpacing: size >= 24 ? -size * .042 : -size * .012,
  height: 1.28,
);
const gutter = EdgeInsets.symmetric(horizontal: 20);
const gap = SizedBox(height: 16);
const space = SizedBox(width: 12);

class Mark extends StatelessWidget {
  const Mark({super.key, this.size = 34});
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _SiftPainter(context.ink.lime),
  );
}

class _SiftPainter extends CustomPainter {
  _SiftPainter(this.tint);
  final Color tint;
  @override
  void paint(Canvas canvas, Size s) {
    canvas.scale(s.width / 100);
    final p = Paint()..color = tint;
    final ribbon = Path()
      ..moveTo(96, 9)
      ..lineTo(42, 9)
      ..cubicTo(10, 9, 0, 42, 22, 54)
      ..lineTo(44, 40)
      ..quadraticBezierTo(36, 33, 49, 32)
      ..lineTo(78, 32)
      ..close();
    canvas.drawPath(ribbon, p);
    canvas.translate(100, 100);
    canvas.rotate(math.pi);
    canvas.drawPath(ribbon, p);
    canvas.drawPath(
      Path()
        ..moveTo(27, 58)
        ..lineTo(51, 41)
        ..lineTo(73, 42)
        ..lineTo(49, 59)
        ..close(),
      p,
    );
  }

  @override
  bool shouldRepaint(_SiftPainter old) => old.tint != tint;
}

class Heading extends StatelessWidget {
  const Heading(this.label, {super.key, this.action, this.onTap});
  final String label;
  final String? action;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 20, 14, 8),
    child: Row(
      children: [
        Expanded(child: Text(label, style: style(20, 690))),
        if (action != null) TextButton(onPressed: onTap, child: Text(action!)),
      ],
    ),
  );
}

class MainButton extends StatelessWidget {
  const MainButton(
    this.label,
    this.onTap, {
    super.key,
    this.icon,
    this.danger = false,
  });
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool danger;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton.icon(
      onPressed: onTap,
      style: danger
          ? FilledButton.styleFrom(
              backgroundColor: context.ink.coral,
              foregroundColor: context.ink.contrast,
            )
          : null,
      icon: icon == null ? null : Icon(icon, size: 20),
      label: Text(label, textAlign: TextAlign.center),
    ),
  );
}

class Message extends StatelessWidget {
  const Message(
    this.title,
    this.description, {
    super.key,
    this.icon = LucideIcons.images,
    this.action,
  });
  final String title, description;
  final IconData icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: context.ink.lime, size: 34),
          gap,
          Text(title, style: style(21, 700), textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(
            description,
            style: style(14, 450, context.ink.muted),
            textAlign: TextAlign.center,
          ),
          if (action != null) ...[gap, action!],
        ],
      ),
    ),
  );
}

void say(BuildContext context, String message) {
  if (context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String details,
  String action,
) => showDialog<bool>(
  context: context,
  builder: (c) => AlertDialog(
    title: Text(title),
    content: Text(details),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(c, false),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(c, true),
        child: Text(action, style: TextStyle(color: c.ink.coral)),
      ),
    ],
  ),
).then((value) => value == true);

Future<T?> choose<T>(
  BuildContext context,
  String title,
  Map<T, String> choices, {
  T? current,
}) => showModalBottomSheet<T>(
  context: context,
  useSafeArea: true,
  builder: (c) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      children: [
        Padding(
          padding: gutter,
          child: Text(title, style: style(21, 700)),
        ),
        gap,
        for (final e in choices.entries)
          ListTile(
            title: Text(e.value),
            trailing: current == e.key
                ? Icon(LucideIcons.check, color: c.ink.lime)
                : null,
            onTap: () => Navigator.pop(c, e.key),
          ),
        gap,
      ],
    ),
  ),
);
