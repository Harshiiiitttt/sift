import 'dart:math' as math;
import 'package:flutter/cupertino.dart'
    show CupertinoPageTransition, CupertinoRouteTransitionMixin;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'icons.dart';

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
      this == dark ? const Color(0xff261818) : const Color(0xfff4e6e5);
  Color get dangerText => this == dark ? coral : const Color(0xffb83232);
  Color get dangerLine =>
      this == dark ? coral.withValues(alpha: .27) : const Color(0xfff5caca);
  // Filled destructive button. Light coral is too pale behind white text.
  Color get danger =>
      this == dark ? const Color(0xffd23f3f) : const Color(0xffc93636);
  Color get onDanger => Colors.white;
  // A calm dark pill for work in progress, in both themes.
  Color get night =>
      this == dark ? const Color(0xff262626) : const Color(0xff171a16);
  // The raised part of a recessed control.
  Color get raised => this == dark ? const Color(0xff383838) : surface;
  // Flat recessed surfaces: tiles, search and quiet buttons.
  Color get well =>
      this == dark ? const Color(0xff181818) : const Color(0xffeceee8);
  // Behind a selected photo as it shrinks.
  Color get mat =>
      this == dark ? const Color(0xff232323) : const Color(0xffe2e5dd);
  // The video share of the storage bar.
  Color get sand =>
      this == dark ? const Color(0xff7f7354) : const Color(0xffc5b48a);
  Color get track => text.withValues(alpha: .1);
  // Laid over photos that stand behind another.
  Color get veil => bg.withValues(alpha: this == dark ? .24 : .28);
  // Selection drawn on top of photos, the same in both themes.
  Color get pick => Colors.white;
  Color get onPick => const Color(0xff141414);
  InkSet get onMedia => dark;
  SystemUiOverlayStyle get overlay =>
      (this == dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: bg,
            systemNavigationBarIconBrightness: this == dark
                ? Brightness.light
                : Brightness.dark,
          );
  // The groove of a slider that deletes.
  Color get groove =>
      this == dark ? const Color(0xff352020) : const Color(0xfff4dedc);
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
        systemOverlayStyle: overlay,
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

// Every animation takes its length from here. Read them through context.time,
// which returns zero while Reduce Motion is on.
abstract final class Motion {
  static const press = Duration(milliseconds: 100);
  static const spring = Duration(milliseconds: 240);
  static const badge = Duration(milliseconds: 210);
  static const filter = Duration(milliseconds: 200);
  // A photo being picked, and one opening into a session and returning from it.
  static const pick = Duration(milliseconds: 160);
  static const dealOut = Duration(milliseconds: 440);
  static const dealIn = Duration(milliseconds: 320);
  static const toTop = Duration(milliseconds: 300);
  static const photoExpand = Duration(milliseconds: 310);
  static const tab = Duration(milliseconds: 350);
  // A filter filling in, the ones around it making room, and the photos after.
  static const chip = Duration(milliseconds: 200);
  static const reorder = Duration(milliseconds: 240);
  static const regroup = Duration(milliseconds: 220);
  static const sheet = Duration(milliseconds: 280);
  static const undo = Duration(milliseconds: 360);
  static const progress = Duration(milliseconds: 420);
  static const storage = Duration(milliseconds: 750);
}

extension Design on BuildContext {
  InkSet get ink =>
      Theme.of(this).brightness == Brightness.dark ? InkSet.dark : InkSet.light;
  Duration time(Duration length) => still ? Duration.zero : length;

  // Room for scrolling content to end above the floating navigation bar.
  // Inside the shell, padding already includes the bar but viewPadding doesn't.
  double get navClearance => math.max(
    104 + MediaQuery.viewPaddingOf(this).bottom,
    MediaQuery.paddingOf(this).bottom + 14,
  );
  AnimationStyle get transition => still
      ? AnimationStyle.noAnimation
      : AnimationStyle(
          duration: Motion.sheet,
          reverseDuration: Motion.filter,
          curve: Curves.easeOutCubic,
        );
  bool get still => MediaQuery.disableAnimationsOf(this);
}

// A page beside the tabs. It slides in from the right as they do, pushing the
// page before it aside, and follows a finger back from the left edge.
class SlidePage<T> extends Page<T> {
  const SlidePage({super.key, required this.child});
  final Widget child;
  @override
  Route<T> createRoute(BuildContext context) =>
      _SlideRoute(this, context.time(Motion.tab));
}

class _SlideRoute<T> extends PageRoute<T>
    with CupertinoRouteTransitionMixin<T> {
  _SlideRoute(SlidePage<T> page, this.transitionDuration)
    : super(settings: page);
  @override
  final Duration transitionDuration;
  @override
  Widget buildContent(BuildContext context) => (settings as SlidePage<T>).child;
  @override
  String? get title => null;
  @override
  bool get maintainState => true;
  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      CupertinoPageTransition.delegatedTransition;
  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Reduce Motion is among the settings, so it can change before leaving.
    controller
      ?..duration = context.time(Motion.tab)
      ..reverseDuration = context.time(Motion.tab);
    return super.buildTransitions(
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }
}

// Opens [page] beside this one, moving as the pages of the router do.
Future<T?> beside<T>(BuildContext context, Widget page) => Navigator.of(
  context,
).push<T>(SlidePage<T>(child: page).createRoute(context));

TextStyle style(double size, [double weight = 500, Color? color]) => TextStyle(
  fontFamily: 'Inter',
  fontSize: size,
  color: color,
  fontWeight: FontWeight.values[(weight / 100).round().clamp(1, 9) - 1],
  fontVariations: [FontVariation('wght', weight)],
  letterSpacing: size >= 24 ? -size * .042 : -size * .012,
  height: 1.28,
);

extension Tabular on TextStyle {
  TextStyle get tabular =>
      copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
}

const gutter = EdgeInsets.symmetric(horizontal: 20);
const gap = SizedBox(height: 16);
const space = SizedBox(width: 12);

class Mark extends StatelessWidget {
  const Mark({super.key, this.size = 34});
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: MarkPainter(context.ink.lime),
  );
}

class MarkPainter extends CustomPainter {
  const MarkPainter(this.tint, {this.apart = 0, this.turn = 0});
  final Color tint;
  // How far its two halves are from meeting, from 0 to 1, and turns made.
  final double apart, turn;
  @override
  void paint(Canvas canvas, Size s) {
    canvas.scale(s.width / 100);
    final p = Paint()..color = tint;
    if (turn != 0) {
      canvas
        ..translate(50, 50)
        ..rotate(2 * math.pi * turn)
        ..translate(-50, -50);
    }
    for (var i = 0; i < 2; i++) {
      canvas
        ..save()
        ..translate(22 * apart, -34 * apart);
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
      canvas.restore();
      canvas.translate(100, 100);
      canvas.rotate(math.pi);
    }
  }

  @override
  bool shouldRepaint(MarkPainter old) =>
      old.tint != tint || old.apart != apart || old.turn != turn;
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
    this.count,
    this.height = 54,
  });
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool danger;
  // Shown after the label in parentheses, and rolls when it changes.
  final int? count;
  final double height;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Press(
      enabled: onTap != null,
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
                minimumSize: Size(48, height),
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
        label: Roll(
          count ?? 0,
          (n) => count == null ? label : '$label ($n)',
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
  const Press({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;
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
      scale: down && widget.enabled && !context.still ? .97 : 1,
      // Gives under the finger at once, and springs back when let go.
      duration: context.time(down ? Motion.press : Motion.spring),
      curve: down ? Curves.easeOut : Curves.easeOutBack,
      child: widget.child,
    ),
  );
}

// Moves to each new [target] on a quick spring, which keeps its speed when the
// target changes on the way. With [from], it also plays when first shown.
class Spring extends StatefulWidget {
  const Spring(this.target, this.builder, {super.key, this.from});
  final double target;
  final double? from;
  final Widget Function(BuildContext context, double value) builder;
  @override
  State<Spring> createState() => _SpringState();
}

class _SpringState extends State<Spring> with SingleTickerProviderStateMixin {
  late final at = AnimationController.unbounded(
    vsync: this,
    value: widget.from ?? widget.target,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (at.value != widget.target && !at.isAnimating) go();
  }

  @override
  void didUpdateWidget(Spring old) {
    super.didUpdateWidget(old);
    if (old.target != widget.target) go();
  }

  void go() {
    if (context.still) {
      at.value = widget.target;
      return;
    }
    at.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 2000, damping: 54),
        at.value,
        widget.target,
        at.isAnimating ? at.velocity : 0,
        tolerance: const Tolerance(distance: .004, velocity: .1),
        snapToEnd: true,
      ),
    );
  }

  @override
  void dispose() {
    at.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: at,
    builder: (context, _) => widget.builder(context, at.value),
  );
}

// Brings its child in over part of a longer movement.
class Entrance extends StatelessWidget {
  const Entrance(
    this.animation, {
    super.key,
    required this.begin,
    this.end = 1,
    this.dy = 10,
    required this.child,
  });
  final Animation<double>? animation;
  final double begin, end, dy;
  final Widget child;
  @override
  Widget build(BuildContext context) => animation == null
      ? child
      : AnimatedBuilder(
          animation: animation!,
          child: child,
          builder: (_, child) {
            final t = Interval(
              begin,
              end,
              curve: Curves.easeOutCubic,
            ).transform(animation!.value.clamp(0.0, 1.0));
            return Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, dy * (1 - t)),
                child: child,
              ),
            );
          },
        );
}

// Says that photos were picked or let go, so only those need drawing again.
class Picks extends ChangeNotifier {
  void changed() => notifyListeners();
}

// Rebuilds one photo of many, and only when its own choice changes. [flipped]
// tells one just chosen from one that scrolled into view already chosen.
class Pickable extends StatefulWidget {
  const Pickable({
    super.key,
    required this.picks,
    required this.picked,
    required this.builder,
  });
  final Picks picks;
  final bool Function() picked;
  final Widget Function(BuildContext context, bool picked, bool flipped)
  builder;
  @override
  State<Pickable> createState() => _PickableState();
}

class _PickableState extends State<Pickable> {
  late bool last = widget.picked();
  bool flipped = false;

  void check() {
    if (widget.picked() != last) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.picks.addListener(check);
  }

  @override
  void didUpdateWidget(Pickable old) {
    super.didUpdateWidget(old);
    if (old.picks == widget.picks) return;
    old.picks.removeListener(check);
    widget.picks.addListener(check);
  }

  @override
  void dispose() {
    widget.picks.removeListener(check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.picked();
    if (now != last) flipped = true;
    last = now;
    return widget.builder(context, now, flipped);
  }
}

// A thin line around a photo while it is picked.
class PickEdge extends StatelessWidget {
  const PickEdge(
    this.active, {
    super.key,
    required this.color,
    this.radius = 0,
  });
  final bool active;
  final Color color;
  final double radius;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedOpacity(
      opacity: active ? 1 : 0,
      duration: context.time(Motion.pick),
      curve: Curves.easeOutCubic,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: color, width: 2),
        ),
      ),
    ),
  );
}

// Numbers count to their new value in fixed-width digits. With [intro], they
// also count up from zero when first shown.
class Roll extends StatelessWidget {
  const Roll(
    this.value,
    this.format, {
    super.key,
    this.style,
    this.textAlign,
    this.intro = false,
    this.duration = Motion.progress,
    this.maxLines,
  });
  final int value;
  final String Function(int value) format;
  final TextStyle? style;
  final TextAlign? textAlign;
  final bool intro;
  final Duration duration;
  final int? maxLines;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: intro ? 0 : null, end: value.toDouble()),
    duration: context.time(duration),
    curve: Curves.easeOutCubic,
    builder: (context, v, _) => Text(
      format(v.round()),
      semanticsLabel: format(value),
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: (style ?? const TextStyle()).copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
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

// A flat recessed tile, without a border or shadow.
class Well extends StatelessWidget {
  const Well({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.radius = 16,
    this.onTap,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: padding, child: child);
    final tile = Material(
      animationDuration: Duration.zero,
      color: context.ink.well,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? content
          : Semantics(
              button: true,
              child: InkWell(onTap: onTap, child: content),
            ),
    );
    return onTap == null ? tile : Press(child: tile);
  }
}

// The secondary button beside a MainButton.
class WellButton extends StatelessWidget {
  const WellButton(this.label, this.onTap, {super.key});
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Press(
    enabled: onTap != null,
    child: FilledButton(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        backgroundColor: context.ink.well,
        foregroundColor: context.ink.text,
        minimumSize: const Size(48, 48),
        textStyle: style(15, 600),
      ),
      child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
    ),
  );
}

// A section title on the canvas. The row is 44 high so its link is easy to hit,
// which also sets the space around the title.
class SectionHead extends StatelessWidget {
  const SectionHead(
    this.title, {
    super.key,
    this.note,
    this.tail,
    this.link,
    this.quiet = false,
    this.onTap,
  });
  final String title;
  // Plain text on the right, or a [link] that can be tapped.
  final String? note, link;
  // Follows the note, which gives way to it unless text is very large.
  final String? tail;
  final bool quiet;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final roomy = MediaQuery.textScalerOf(context).scale(10) <= 13;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, link == null ? 20 : 12, 0),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Semantics(
              header: true,
              child: Text(title, style: style(16, 600, c.text)),
            ),
            space,
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: link != null
                    ? TextButton(
                        onPressed: onTap,
                        style: TextButton.styleFrom(
                          foregroundColor: quiet ? c.muted : c.lime,
                          minimumSize: const Size(44, 44),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          textStyle: style(14, 550).tabular,
                        ),
                        child: Text(
                          link!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      )
                    : note != null
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              roomy ? note! : '$note${tail ?? ""}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: style(13, 500, c.muted).tabular,
                            ),
                          ),
                          if (roomy && tail != null)
                            Text(
                              tail!,
                              maxLines: 1,
                              style: style(13, 500, c.muted).tabular,
                            ),
                        ],
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

typedef Shares = (double, double, double);

class _SharesTween extends Tween<Shares> {
  _SharesTween({super.end});
  @override
  Shares lerp(double t) {
    final a = begin!, b = end!;
    double at(double x, double y) => x + (y - x) * t;
    return (at(a.$1, b.$1), at(a.$2, b.$2), at(a.$3, b.$3));
  }
}

// Up to three shares of a whole, side by side. Empty ones take no room, and a
// bar with nothing in it is a plain track.
class SplitBar extends StatelessWidget {
  const SplitBar(
    this.shares,
    this.colors, {
    super.key,
    this.height = 5,
    this.reveal = 1,
    required this.label,
  });
  final Shares shares;
  final (Color, Color, Color) colors;
  final double height;
  // How much of it has swept in from the left.
  final double reveal;
  final String label;
  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: TweenAnimationBuilder<Shares>(
      tween: _SharesTween(end: shares),
      duration: context.time(Motion.progress),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => CustomPaint(
        size: Size(double.infinity, height),
        painter: _SplitPainter(v, colors, context.ink.line, reveal),
      ),
    ),
  );
}

class _SplitPainter extends CustomPainter {
  const _SplitPainter(this.shares, this.colors, this.track, this.reveal);
  final Shares shares;
  final (Color, Color, Color) colors;
  final Color track;
  final double reveal;
  @override
  void paint(Canvas canvas, Size size) {
    void bar(double x, double width, Color color) => canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, 0, width, size.height),
        Radius.circular(size.height),
      ),
      Paint()..color = color,
    );
    final parts = [
      (shares.$1, colors.$1),
      (shares.$2, colors.$2),
      (shares.$3, colors.$3),
    ].where((e) => e.$1 > 0).toList();
    if (parts.isEmpty) return bar(0, size.width, track);
    if (reveal < 1) {
      bar(0, size.width, track);
      canvas.clipRect(Rect.fromLTWH(0, 0, size.width * reveal, size.height));
    }
    final sum = parts.fold(0.0, (n, e) => n + e.$1);
    // Each part is at least a dot, and the rest is divided by share.
    final free =
        size.width - 3 * (parts.length - 1) - size.height * parts.length;
    double x = 0;
    for (final (share, color) in parts) {
      final width = size.height + free * share / sum;
      bar(x, width, color);
      x += width + 3;
    }
  }

  @override
  bool shouldRepaint(_SplitPainter old) =>
      old.shares != shares ||
      old.colors != colors ||
      old.track != track ||
      old.reveal != reveal;
}

// Choices in a recessed capsule, with a raised one sliding between them. The
// slide is the only answer to a tap.
class SlideSwitch extends StatelessWidget {
  const SlideSwitch(
    this.labels,
    this.index,
    this.select, {
    super.key,
    this.icons,
    this.height = 38,
    this.size = 13.5,
    this.track,
    this.hint,
    this.iconsOnly = false,
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> select;
  final List<Widget>? icons;
  // As drawn. The target is never less than 44 high.
  final double height, size;
  final Color? track;
  // What tapping the chosen one again does, for screen readers.
  final String? hint;
  // Draws no words. The labels still name each choice for screen readers.
  final bool iconsOnly;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final time = context.time(const Duration(milliseconds: 220));
    final tall = math.max(44.0, height);
    return SizedBox(
      height: tall,
      child: Stack(
        children: [
          Positioned.fill(
            top: (tall - height) / 2,
            bottom: (tall - height) / 2,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: track ?? c.well,
              ),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: AnimatedAlign(
                  duration: time,
                  curve: Curves.easeOutCubic,
                  alignment: Alignment(-1 + 2 * index / (labels.length - 1), 0),
                  child: FractionallySizedBox(
                    widthFactor: 1 / labels.length,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        shape: const StadiumBorder(),
                        color: c.raised,
                        shadows: c.shadow,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final (i, label) in labels.indexed)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == index,
                    label: label,
                    hint: i == index ? hint : null,
                    onTap: () => select(i),
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => select(i),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              children: [
                                if (icons != null) ...[
                                  IconTheme(
                                    data: IconThemeData(
                                      size: size + 1,
                                      color: i == index ? c.text : c.muted,
                                    ),
                                    child: icons![i],
                                  ),
                                  if (!iconsOnly) const SizedBox(width: 5),
                                ],
                                if (!iconsOnly)
                                  // Only the colour eases. A weight on the
                                  // way to another would have every frame
                                  // draw its letters anew.
                                  TweenAnimationBuilder<Color?>(
                                    tween: ColorTween(
                                      end: i == index ? c.text : c.muted,
                                    ),
                                    duration: time,
                                    builder: (_, color, _) => Text(
                                      label,
                                      style: style(
                                        size,
                                        i == index ? 600 : 550,
                                        color,
                                      ),
                                    ),
                                  ),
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
        ],
      ),
    );
  }
}

// Two or three short choices, each as wide as its word, in a 30 high capsule.
class Segments extends StatelessWidget {
  const Segments(this.labels, this.index, this.select, {super.key});
  final List<String> labels;
  final int index;
  final ValueChanged<int> select;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final tall = math.max(
      30.0,
      MediaQuery.textScalerOf(context).scale(12.5) * 1.28 + 12,
    );
    final target = math.max(44.0, tall);
    return SizedBox(
      height: target,
      child: Stack(
        children: [
          Positioned.fill(
            top: (target - tall) / 2,
            bottom: (target - tall) / 2,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: c.well,
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, label) in labels.indexed)
                Semantics(
                  button: true,
                  selected: i == index,
                  label: label,
                  onTap: () => select(i),
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => select(i),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: 44,
                        minHeight: target,
                      ),
                      child: Center(
                        widthFactor: 1,
                        child: AnimatedContainer(
                          duration: context.time(Motion.filter),
                          curve: Curves.easeOutCubic,
                          height: tall - 4,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: ShapeDecoration(
                            shape: const StadiumBorder(),
                            color: i == index
                                ? c.raised
                                : c.raised.withValues(alpha: 0),
                            shadows: i == index ? c.shadow : null,
                          ),
                          child: Center(
                            widthFactor: 1,
                            child: Text(
                              label,
                              maxLines: 1,
                              style: style(
                                12.5,
                                i == index ? 600 : 550,
                                i == index ? c.text : c.muted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// A plain accent word that acts, such as 'Select'.
class QuietAction extends StatelessWidget {
  const QuietAction(this.label, this.onTap, {super.key, this.size = 14});
  final String label;
  final VoidCallback? onTap;
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: c.lime,
        disabledForegroundColor: c.muted,
        splashFactory: NoSplash.splashFactory,
        overlayColor: Colors.transparent,
        minimumSize: const Size(44, 44),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        textStyle: style(size, 600),
      ),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.4,
        child: Text(label, maxLines: 1),
      ),
    );
  }
}

// A back chevron with the title beside it, and at most one action.
AppBar quietBar(
  BuildContext context,
  String title, {
  String? action,
  VoidCallback? onAction,
  List<Widget> actions = const [],
}) => AppBar(
  toolbarHeight: 56,
  leadingWidth: 52,
  titleSpacing: 0,
  centerTitle: false,
  leading: backControl(context, quiet: true),
  title: MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.5,
    child: Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style(22, 650, context.ink.text),
    ),
  ),
  actions: [...actions, if (action != null) QuietAction(action, onAction)],
);

// A size that leads a page, on one line, with a quiet word after it.
class BigFigure extends StatelessWidget {
  const BigFigure(this.value, {super.key, this.word});
  final String value;
  final String? word;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text.rich(
        TextSpan(
          text: value,
          children: [
            if (word != null)
              TextSpan(
                text: ' $word',
                style: style(14, 450, c.muted).copyWith(letterSpacing: 0),
              ),
          ],
        ),
        maxLines: 1,
        softWrap: false,
        style: style(34, 650, c.text).copyWith(height: 1.16).tabular,
      ),
    );
  }
}

// Pills over the end of a page, with nothing drawn behind them. Give it to
// Scaffold.bottomNavigationBar with extendBody, so snackbars stay above it.
class FloatingDock extends StatelessWidget {
  const FloatingDock({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    minimum: const EdgeInsets.only(bottom: 16),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.5,
        child: child,
      ),
    ),
  );
}

enum PillTone { accent, danger, plain }

class DockPill extends StatelessWidget {
  const DockPill(
    this.label,
    this.onTap, {
    super.key,
    this.tone = PillTone.accent,
    this.arrow = false,
  });
  final String label;
  final VoidCallback? onTap;
  final PillTone tone;
  final bool arrow;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final (fill, ink) = switch (tone) {
      PillTone.accent => (c.lime, c.contrast),
      PillTone.danger => (c.danger, c.onDanger),
      PillTone.plain => (c.surface, c.text),
    };
    return Press(
      enabled: onTap != null,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .16),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(
            backgroundColor: fill,
            foregroundColor: ink,
            // Opaque, because photos pass underneath.
            disabledBackgroundColor: Color.alphaBlend(
              c.bg.withValues(alpha: .4),
              fill,
            ),
            disabledForegroundColor: ink,
            minimumSize: const Size(56, 52),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            side: tone == PillTone.plain ? BorderSide(color: c.line) : null,
            textStyle: style(15, 650).tabular,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (tone == PillTone.danger) ...[
                  const SiftIcon(Glyph.trash, size: 18),
                  const SizedBox(width: 8),
                ],
                Text(label, maxLines: 1),
                if (arrow) ...[
                  const SizedBox(width: 8),
                  const Icon(LucideIcons.arrowRight, size: 18),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// How small a picked photo is drawn.
const pickedScale = .965;

// Whether a photo is picked: a white check that springs up, or an empty ring.
class PickMark extends StatelessWidget {
  const PickMark(this.active, {super.key, this.pop = false});
  final bool active;
  // Plays when first shown too, because the photo was picked just now.
  final bool pop;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final check = DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: c.pick,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .28),
            blurRadius: 6,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Center(child: Icon(LucideIcons.check, size: 16, color: c.onPick)),
    );
    final ring = DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black.withValues(alpha: .24),
        border: Border.all(color: c.pick, width: 1.5),
      ),
    );
    return SizedBox.square(
      dimension: 24,
      child: Spring(
        active ? 1 : 0,
        from: !pop
            ? null
            : active
            ? 0
            : 1,
        (_, t) {
          final shown = t.clamp(0.0, 1.0);
          return Stack(
            fit: StackFit.expand,
            children: [
              if (shown < 1) Opacity(opacity: 1 - shown, child: ring),
              if (shown > 0)
                Opacity(
                  opacity: shown,
                  child: Transform.scale(scale: .55 + .45 * t, child: check),
                ),
            ],
          );
        },
      ),
    );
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

class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.count = 0,
    this.dot = false,
    this.quiet = false,
  });
  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final int count;
  final bool dot;
  // Only the icon, without a circle or border.
  final bool quiet;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    final button = Padding(
      padding: const EdgeInsets.all(2),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        iconSize: 22,
        style: IconButton.styleFrom(
          animationDuration: Duration.zero,
          fixedSize: const Size.square(44),
          backgroundColor: quiet ? Colors.transparent : c.surface,
          foregroundColor: c.text,
          side: quiet ? BorderSide.none : BorderSide(color: c.line),
        ),
        icon: icon,
      ),
    );
    if (quiet && dot) {
      return Stack(
        children: [
          button,
          Positioned(
            top: 11,
            right: 9,
            child: IgnorePointer(
              child: CircleAvatar(radius: 3, backgroundColor: c.lime),
            ),
          ),
        ],
      );
    }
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

Widget backControl(BuildContext context, {bool quiet = false}) => Center(
  child: RoundButton(
    quiet: quiet,
    icon: const SiftIcon(Glyph.back),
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

// Collapses its child's height and opacity together.
class Reveal extends StatelessWidget {
  const Reveal({
    super.key,
    required this.visible,
    required this.child,
    this.sideways = false,
  });
  final bool visible;
  // Collapses its width rather than its height.
  final bool sideways;
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: visible ? 1 : 0),
    duration: context.time(Motion.filter),
    curve: Curves.easeOutCubic,
    child: child,
    builder: (_, v, child) => v == 0
        ? const SizedBox.shrink()
        : ClipRect(
            child: Align(
              alignment: sideways ? Alignment.center : Alignment.topCenter,
              heightFactor: sideways ? null : v,
              widthFactor: sideways ? v : null,
              child: Opacity(opacity: v, child: child),
            ),
          ),
  );
}

class FilterPill extends StatelessWidget {
  const FilterPill(
    this.label, {
    super.key,
    required this.selected,
    required this.onTap,
    this.count,
    this.strong = false,
  });
  final String label;
  final bool selected;
  // Full-strength text while unselected, as pills with a count have.
  final bool strong;
  // How many it shows, more quietly after the label.
  final int? count;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.ink;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        customBorder: const StadiumBorder(),
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        onTap: onTap,
        // Drawn 34 high inside a 44 high target.
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: AnimatedContainer(
            duration: context.time(Motion.filter),
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(minHeight: 34),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: selected ? c.lime : c.well,
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: count == null
                  ? Text(
                      label,
                      style: style(
                        14,
                        600,
                        selected
                            ? c.contrast
                            : strong
                            ? c.text
                            : c.muted,
                      ),
                    )
                  : Text.rich(
                      TextSpan(
                        text: label,
                        children: [
                          TextSpan(
                            text:
                                '  ${NumberFormat.decimalPattern().format(count)}',
                            style: style(
                              13,
                              500,
                              selected
                                  ? c.contrast.withValues(alpha: .85)
                                  : c.muted,
                            ),
                          ),
                        ],
                      ),
                      style: style(
                        14,
                        600,
                        selected ? c.contrast : c.text,
                      ).tabular,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class Meter extends StatelessWidget {
  const Meter(
    this.value, {
    super.key,
    this.thickness = 8,
    this.live = false,
    this.track,
  });
  final double value;
  final double thickness;
  // Follows a finger or another animation, without easing of its own.
  final bool live;
  final Color? track;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: value.clamp(0, 1)),
    duration: live ? Duration.zero : context.time(Motion.progress),
    curve: Curves.easeOutCubic,
    builder: (context, v, _) => LinearProgressIndicator(
      value: v,
      minHeight: thickness,
      backgroundColor: track ?? context.ink.soft,
    ),
  );
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String details,
  String action, {
  String? savings,
}) => showGeneralDialog<bool>(
  context: context,
  barrierDismissible: true,
  barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
  transitionDuration: Duration(milliseconds: context.still ? 0 : 220),
  transitionBuilder: (c, animation, _, child) => FadeTransition(
    opacity: animation,
    child: Transform.scale(
      scale:
          .92 +
          .08 *
              (animation.status == AnimationStatus.reverse
                      ? Curves.easeInCubic
                      : Curves.easeOutBack)
                  .transform(animation.value),
      child: child,
    ),
  ),
  pageBuilder: (c, _, _) => Dialog(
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
  // Above the shell, so the floating navigation bar cannot cover choices.
  useRootNavigator: true,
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
