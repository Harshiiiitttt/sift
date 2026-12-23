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

  Color get soft =>
      this == dark ? const Color(0xff262626) : const Color(0xffeef0ea);
  Color get leaf =>
      this == dark ? const Color(0xff1e281b) : const Color(0xffeaf2e5);
  Color get leafText => this == dark ? lime : const Color(0xff2e501f);
  Color get blush =>
      this == dark ? const Color(0xff231717) : const Color(0xfffdf0f0);
  Color get dangerText => this == dark ? coral : const Color(0xffb83232);
  Color get dangerLine =>
      this == dark ? coral.withValues(alpha: .27) : const Color(0xfff5caca);
  InkSet get onMedia => dark;
  Color get scrim => Colors.black.withValues(alpha: .64);
  List<BoxShadow>? get shadow => this == light
      ? const [
          BoxShadow(
            color: Color(0x0a000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ]
      : null;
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
      dividerTheme: DividerThemeData(thickness: 1, space: 1, color: line),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          side: BorderSide(color: muted.withValues(alpha: .55)),
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
      ),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? lime : soft,
        ),
        thumbColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? light.surface : muted,
        ),
      ),
      textTheme: base.textTheme.apply(bodyColor: text, displayColor: text),
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        foregroundColor: text,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        scrolledUnderElevation: 0,
        toolbarHeight: 68,
        leadingWidth: 68,
        actionsPadding: const EdgeInsets.only(right: 10),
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
        dragHandleColor: muted,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          side: BorderSide(color: line),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 54),
          padding: const EdgeInsets.symmetric(horizontal: 14),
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
  Duration get motion =>
      still ? Duration.zero : const Duration(milliseconds: 210);
  AnimationStyle get transition => still
      ? AnimationStyle.noAnimation
      : AnimationStyle(
          duration: motion,
          reverseDuration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
        );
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
    for (var i = 0; i < 2; i++) {
      canvas.drawRRect(
        RRect.fromLTRBR(35, 6, 99, 34, const Radius.circular(14)),
        p,
      );
      canvas.drawPath(
        Path()
          ..moveTo(24, 23)
          ..quadraticBezierTo(23, 32, 33, 41)
          ..lineTo(45, 53)
          ..lineTo(24, 53)
          ..cubicTo(4, 53, 5, 30, 24, 23)
          ..close(),
        p,
      );
      canvas.translate(100, 100);
      canvas.rotate(math.pi);
    }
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
    padding: const EdgeInsets.fromLTRB(20, 20, 14, 10),
    child: Row(
      children: [
        Expanded(child: Text(label, style: style(19, 670, context.ink.text))),
        if (action != null)
          TextButton(
            onPressed: onTap,
            child: Text(action!, style: style(14, 600, context.ink.lime)),
          ),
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
    child: Press(
      child: FilledButton.icon(
        onPressed: onTap,
        style: danger
            ? FilledButton.styleFrom(
                backgroundColor: context.ink.coral,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                // White on light-theme coral needs a large, bold label.
                textStyle: style(context.ink == InkSet.light ? 19 : 16, 700),
                foregroundColor: context.ink.contrast,
              )
            : FilledButton.styleFrom(
                backgroundColor: context.ink.lime,
                foregroundColor: context.ink.contrast,
              ),
        iconAlignment: icon == LucideIcons.arrowRight
            ? IconAlignment.end
            : IconAlignment.start,
        icon: icon == null
            ? null
            : Icon(
                icon,
                size: 20,
                color: onTap == null ? null : context.ink.contrast,
              ),
        label: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(color: onTap == null ? null : context.ink.contrast),
        ),
      ),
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

class Press extends StatefulWidget {
  const Press({super.key, required this.child});
  final Widget child;
  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool down = false;
  void change(bool v) {
    if (down != v) setState(() => down = v);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => change(true),
    onPointerUp: (_) => change(false),
    onPointerCancel: (_) => change(false),
    onPointerMove: (e) {
      if (e.delta.distance > 3) change(false);
    },
    child: AnimatedScale(
      scale: down && !context.still ? 0.977 : 1,
      duration: context.still
          ? Duration.zero
          : const Duration(milliseconds: 110),
      child: widget.child,
    ),
  );
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 22,
    this.onTap,
    this.alert = false,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final bool alert;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final corners = BorderRadius.circular(radius);
    final content = Padding(padding: padding, child: child);
    final card = DecoratedBox(
      decoration: BoxDecoration(borderRadius: corners, boxShadow: c.shadow),
      child: Material(
        animationDuration: Duration.zero,
        color: alert ? c.blush : c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: corners,
          side: BorderSide(color: alert ? c.dangerLine : c.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? content : InkWell(onTap: onTap, child: content),
      ),
    );
    return onTap == null ? card : Press(child: card);
  }
}

class GroupCard extends StatelessWidget {
  const GroupCard(this.rows, {super.key});
  final List<Widget> rows;
  @override
  Widget build(BuildContext context) => Panel(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) const Divider(indent: 16, endIndent: 16),
          row,
        ],
      ],
    ),
  );
}

class Dock extends StatelessWidget {
  const Dock({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.ink.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      border: Border.all(color: context.ink.line),
      boxShadow: context.ink.shadow,
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: child,
      ),
    ),
  );
}

class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.count = 0,
    this.dot = false,
  });
  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final int count;
  final bool dot;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final button = Padding(
      padding: const EdgeInsets.all(2),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        iconSize: 21,
        style: IconButton.styleFrom(
          animationDuration: Duration.zero,
          fixedSize: const Size.square(44),
          backgroundColor: c.surface,
          foregroundColor: c.text,
          side: BorderSide(color: c.line),
        ),
        icon: icon,
      ),
    );
    return count == 0 && !dot
        ? button
        : Badge(
            alignment: Alignment.topRight,
            offset: const Offset(-4, 0),
            backgroundColor: dot ? c.lime : c.dangerText,
            textColor: c.contrast,
            smallSize: 10,
            label: dot ? null : Text('$count'),
            child: button,
          );
  }
}

Widget backControl(BuildContext context) => Center(
  child: RoundButton(
    icon: const Icon(LucideIcons.chevronLeft),
    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
    onPressed: () => Navigator.maybePop(context),
  ),
);

class Pill extends StatelessWidget {
  const Pill(
    this.label, {
    super.key,
    this.lime = false,
    this.danger = false,
    this.icon,
  });
  final String label;
  final bool lime, danger;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final color = danger
        ? c.dangerText
        : lime
        ? c.leafText
        : c.text;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: danger
            ? c.blush
            : lime
            ? c.leaf
            : c.soft,
        borderRadius: BorderRadius.circular(30),
        border: danger ? Border.all(color: c.dangerLine) : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: style(13, 600, color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class Meter extends StatelessWidget {
  const Meter(this.value, {super.key, this.ring = false, this.thickness = 8});
  final double value;
  final bool ring;
  final double thickness;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: value.clamp(0, 1)),
    duration: context.motion,
    curve: Curves.easeOutCubic,
    builder: (context, v, _) => ring
        ? CircularProgressIndicator(
            value: v,
            strokeWidth: 4,
            strokeCap: StrokeCap.round,
            backgroundColor: context.ink.line,
          )
        : LinearProgressIndicator(
            value: v,
            minHeight: thickness,
            backgroundColor: context.ink.soft,
          ),
  );
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String details,
  String action, {
  String? savings,
}) => showDialog<bool>(
  context: context,
  animationStyle: context.transition,
  builder: (c) => Dialog(
    insetPadding: const EdgeInsets.all(20),
    backgroundColor: Colors.transparent,
    child: Panel(
      radius: 28,
      padding: const EdgeInsets.all(20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 31,
              backgroundColor: c.ink.blush,
              child: Icon(
                LucideIcons.trash2,
                size: 29,
                color: c.ink.dangerText,
              ),
            ),
            gap,
            Text(title, textAlign: TextAlign.center, style: style(20, 710)),
            if (savings != null) ...[
              gap,
              Pill('Estimated savings · $savings', lime: true),
            ],
            gap,
            Text(
              details,
              textAlign: TextAlign.center,
              style: style(14, 460, c.ink.muted).copyWith(height: 1.48),
            ),
            gap,
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: c.ink.soft,
                      foregroundColor: c.ink.text,
                    ),
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Cancel'),
                  ),
                ),
                space,
                Expanded(
                  child: MainButton(
                    action,
                    () => Navigator.pop(c, true),
                    danger: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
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
  sheetAnimationStyle: context.transition,
  builder: (c) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      children: [
        Padding(
          padding: gutter,
          child: Text(title, style: style(21, 700)),
        ),
        gap,
        for (final e in choices.entries) ...[
          const Divider(indent: 20, endIndent: 20),
          ListTile(
            selected: current == e.key,
            selectedColor: c.ink.leafText,
            selectedTileColor: c.ink.leaf,
            title: Text(e.value),
            trailing: current == e.key
                ? Icon(LucideIcons.check, color: c.ink.lime)
                : null,
            onTap: () => Navigator.pop(c, e.key),
          ),
        ],
        gap,
      ],
    ),
  ),
);
