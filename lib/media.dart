import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:photo_view/photo_view.dart';
import 'package:video_player/video_player.dart';
import 'design.dart';
import 'gallery.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'store.dart';
import 'thumbnail_cache.dart';

@immutable
class Thumbnail extends ImageProvider<Thumbnail> {
  const Thumbnail(this.item, this.size);
  final Media item;
  final int size;
  @override
  Future<Thumbnail> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(Thumbnail key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _decode(decode), scale: 1);
  Future<ui.Codec> _decode(ImageDecoderCallback decode) async {
    final data = await PreviewCache.read(item, size);
    if (data == null) throw StateError('Not available on this device');
    return decode(await ui.ImmutableBuffer.fromUint8List(data));
  }

  @override
  bool operator ==(Object other) =>
      other is Thumbnail &&
      other.item.key == item.key &&
      other.size == size &&
      other.item.generation == item.generation &&
      other.item.size == item.size;
  @override
  int get hashCode => Object.hash(item.key, item.generation, item.size, size);
}

class MediaTile extends StatelessWidget {
  const MediaTile(
    this.item, {
    super.key,
    this.size = 320,
    this.radius = 0,
    this.duration = true,
    this.soft = false,
  });
  // Shows a preview of another size, already decoded, until this one is ready.
  final bool soft;
  final Media item;
  final int size;
  final double radius;
  final bool duration;
  Widget? _other() {
    for (final side in const [512, 640, 840, 1080, 320]) {
      if (side == size) continue;
      final image = Thumbnail(item, side);
      final held = PaintingBinding.instance.imageCache.statusForKey(image);
      if (held.keepAlive || held.live && !held.pending) {
        return Image(
          image: image,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          excludeFromSemantics: true,
        );
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: ColoredBox(
      color: context.ink.line,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image(
            // Keeps the picture up while a sharper size of it loads.
            key: ValueKey(item.key),
            gaplessPlayback: true,
            image: Thumbnail(item, size),
            fit: BoxFit.cover,
            excludeFromSemantics: true,
            frameBuilder: !soft
                ? null
                : (_, child, frame, _) =>
                      frame == null ? _other() ?? child : child,
            errorBuilder: (_, e, s) =>
                Icon(LucideIcons.cloudOff, color: context.ink.muted),
          ),
          if (item.video && duration)
            Positioned(
              bottom: 6,
              right: 6,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: context.ink.scrim,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  child: Text(
                    clock(item.asset.duration),
                    style: style(11, 650, context.ink.onMedia.text),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

// Only the item being previewed takes part in a hero flight. Other thumbnails
// of the same item, such as one in a tab behind this page, stay where they are.
final _previewing = ValueNotifier<String?>(null);
// Counts previews, so that one closing late cannot end the one opened since.
int _previews = 0;

// The photo on its way from Home's hand to the top of a session's deck, or back.
// Only the place it was taken from joins in, since others may show it as well.
enum Origin { home, recent }

class Deal {
  Deal(this.key, this.origin, {required this.flies, this.back = false});
  final String key;
  final Origin origin;
  // On its way home from the start, rather than turned round part way.
  final bool back;
  // Whether the photo is also where it came from, for it to return to.
  bool met = false;
  // Whether the pages should give way to it.
  bool flies;
}

final _dealing = ValueNotifier<Deal?>(null);
Deal? get dealing => _dealing.value;
Deal? deal(Media? item, {Origin from = Origin.home, bool back = false}) =>
    _dealing.value = item == null
    ? null
    // One going back has yet to find out whether it has somewhere to go.
    : Deal(item.key, from, flies: !back, back: back);

// How far a dealt photo is on its way from Home, and at 0 while there is none.
// What surrounds the photo there steps back with it.
final dealMotion = ProxyAnimation(kAlwaysDismissedAnimation);

// Follows a spring, which carries the photo a touch past its place before it
// settles there.
class LandingTween extends RectTween {
  LandingTween({super.begin, super.end});
  static const _damping = .8, _speed = 9.0;
  static final _ring = _speed * math.sqrt(1 - _damping * _damping);

  // Heroes ease on a curve of their own. This takes it off again.
  static double _time(double t) {
    double low = 0, high = 1;
    for (int i = 0; i < 20; i++) {
      final mid = (low + high) / 2;
      Curves.fastOutSlowIn.transform(mid) < t ? low = mid : high = mid;
    }
    return (low + high) / 2;
  }

  @override
  Rect? lerp(double t) {
    if (t <= 0 || t >= 1) return super.lerp(t);
    final time = _time(t);
    final left =
        math.exp(-_damping * _speed * time) *
        (math.cos(_ring * time) +
            _damping * _speed / _ring * math.sin(_ring * time));
    return super.lerp(1 - left);
  }
}

// Joins a photo to the same photo on the page being opened or closed.
//
// After it has flown away a Hero leaves an empty space, and only fills it again
// on a flight home that finds it still taking part. So one that no longer does
// must not stay a Hero: it is taken out from around the photo, which returns to
// view at once, however the last flight ended.
class MediaHero extends StatefulWidget {
  const MediaHero(
    this.item, {
    super.key,
    this.flying,
    this.dealt = false,
    this.origin,
    this.viewed = true,
    this.corner = 0,
    required this.child,
  });
  // Whether it takes part when a session opens, and when the viewer does.
  final bool dealt, viewed;
  // Where on the way to a session it is, or null in the session itself.
  final Origin? origin;
  // How round the photo is where it rests.
  final double corner;
  final Media item;
  final Widget child;
  // Shown in flight instead of [child], when that is costly to build twice.
  final Widget? flying;
  @override
  State<MediaHero> createState() => _MediaHeroState();

  // Fly the thumbnail in both directions, because it is already decoded.
  static Widget _shuttle(
    BuildContext _,
    Animation<double> _,
    HeroFlightDirection direction,
    BuildContext from,
    BuildContext to,
  ) => Material(
    type: MaterialType.transparency,
    child: _flight(
      ((direction == HeroFlightDirection.push ? from : to).widget as Hero)
          .child,
    ),
  );
  static Widget _flight(Widget child) => (child as _Flying).flying;

  // The photo is already decoded where it sets off. Keep that exact picture in
  // flight, without mounting another video player or waiting for a larger image.
  // It carries its own edge, because the card it leaves has none meanwhile.
  static Widget _expand(
    BuildContext context,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext from,
    BuildContext to,
  ) {
    double corner(BuildContext at) =>
        at.findAncestorWidgetOfExactType<MediaHero>()?.corner ?? 0;
    final (first, last) = (corner(from), corner(to));
    final out = direction == HeroFlightDirection.push;
    final c = from.ink;
    return RepaintBoundary(
      key: const ValueKey('session-photo-flight'),
      child: AnimatedBuilder(
        animation: animation,
        child: RepaintBoundary(child: _flight((from.widget as Hero).child)),
        builder: (_, photo) {
          final t = out ? animation.value : 1 - animation.value;
          final corners = BorderRadius.circular(first + (last - first) * t);
          return Transform.rotate(
            // Tips a little as it is lifted, and lands level.
            angle: (out ? -.022 : .022) * math.sin(math.pi * t),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: corners,
                boxShadow: c == InkSet.dark
                    ? null
                    : [
                        BoxShadow(
                          color: c.scrim.withValues(alpha: .1),
                          offset: Offset(0, 6 + 8 * math.sin(math.pi * t)),
                          blurRadius: 18 + 12 * math.sin(math.pi * t),
                        ),
                      ],
              ),
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: corners,
                  border: c == InkSet.dark ? Border.all(color: c.line) : null,
                ),
                child: ClipRRect(borderRadius: corners, child: photo),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _MediaHeroState extends State<MediaHero> {
  // Moves the photo in and out of its Hero whole, with its picture or player.
  final photo = GlobalKey();
  static final _either = Listenable.merge([_previewing, _dealing]);

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return ListenableBuilder(
      listenable: _either,
      child: _Flying(
        widget.flying ?? widget.child,
        KeyedSubtree(key: photo, child: widget.child),
      ),
      builder: (context, child) {
        final deal = _dealing.value;
        // A tab out of sight may hold the photo too, but nothing lands there.
        final dealing =
            widget.dealt &&
            deal?.key == item.key &&
            (widget.origin == null ||
                widget.origin == deal!.origin && TickerMode.of(context));
        if (dealing && widget.origin != null) deal!.met = true;
        if (!dealing && !(widget.viewed && _previewing.value == item.key)) {
          return child!;
        }
        return Hero(
          tag: '${dealing ? "deal" : "media"}-${item.key}',
          createRectTween: dealing
              ? (begin, end) => LandingTween(begin: begin, end: end)
              : null,
          flightShuttleBuilder: dealing
              ? MediaHero._expand
              : MediaHero._shuttle,
          child: child!,
        );
      },
    );
  }
}

class _Flying extends StatelessWidget {
  const _Flying(this.flying, this.child);
  final Widget flying, child;
  @override
  Widget build(BuildContext context) => child;
}

// Where a video has got to, shared by its card and the fullscreen viewer so
// each picks up from the other.
class Playback {
  Duration position = Duration.zero;
  // The start again once the end has been reached.
  Duration within(Duration length) =>
      position < length ? position : Duration.zero;
}

// Pass the thumbnail [size] on screen so the viewer opens with a loaded image.
// A video starts from [playback], and leaves its last position there. With
// [items], swiping sideways moves through them, starting at [initialIndex].
void preview(
  BuildContext context,
  Media item, {
  int size = 320,
  Playback? playback,
  List<Media>? items,
  int initialIndex = 0,
}) {
  final still = context.still;
  final id = ++_previews;
  // The photo that flies home is the one last looked at.
  void show(Media m) {
    if (id == _previews) _previewing.value = still ? null : m.key;
  }

  show(item);
  final route = PageRouteBuilder<void>(
    opaque: false,
    fullscreenDialog: true,
    transitionDuration: context.time(Motion.photoExpand),
    reverseTransitionDuration: context.time(Motion.photoExpand),
    pageBuilder: (_, _, _) => Viewer(
      // The list may change under the viewer, so it keeps its own.
      items == null ? [item] : List.of(items, growable: false),
      index: items == null ? 0 : initialIndex,
      size: size,
      playback: playback,
      onShow: show,
    ),
    transitionsBuilder: (_, animation, _, child) => FadeTransition(
      opacity: animation.drive(CurveTween(curve: Curves.easeOutCubic)),
      child: child,
    ),
  );
  Navigator.of(context, rootNavigator: true).push(route);
  route.completed.then((_) {
    if (id == _previews) _previewing.value = null;
  });
}

class LockBadge extends StatelessWidget {
  const LockBadge({super.key});
  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: 11,
    backgroundColor: context.ink.scrim,
    child: Icon(
      LucideIcons.lock,
      size: 12,
      color: context.ink.onMedia.text,
      semanticLabel: 'Protected',
    ),
  );
}

class FavouriteButton extends ConsumerWidget {
  const FavouriteButton(this.item, {super.key});
  final Media item;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(
      siftProvider.select((s) => s.favourites.contains(item.key)),
    );
    return IconButton(
      tooltip: active ? 'Remove from favourites' : 'Add to favourites',
      icon: CircleAvatar(
        radius: 17,
        backgroundColor: context.ink.scrim,
        // The heart beats once as it fills.
        child: Spring(
          active ? 1 : 0,
          (context, t) => Transform.scale(
            scale: 1 + .3 * math.sin(math.pi * t.clamp(0.0, 1.0)),
            child: Icon(
              active ? Icons.favorite : Icons.favorite_border,
              size: 21,
              color: active
                  ? context.ink.onMedia.gold
                  : context.ink.onMedia.text,
            ),
          ),
        ),
      ),
      onPressed: () => ref.read(siftProvider).favourite([item], !active),
    );
  }
}

class Viewer extends StatefulWidget {
  const Viewer(
    this.items, {
    super.key,
    this.index = 0,
    this.size = 320,
    this.playback,
    this.onShow,
  });
  final List<Media> items;
  final int index;
  final int size;
  // For the item it opens on.
  final Playback? playback;
  final ValueChanged<Media>? onShow;
  @override
  State<Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<Viewer> with SingleTickerProviderStateMixin {
  late int index = widget.index;
  late final pages = PageController(initialPage: widget.index);
  Media get item => widget.items[index];
  // Distance dragged towards dismissal, in logical pixels.
  late final pull = AnimationController.unbounded(vsync: this, value: 0);
  final pointers = <int>{};
  VelocityTracker? speed;
  Offset origin = Offset.zero;
  bool dragging = false;

  // The page on screen, which handles its own zoom.
  _PhotoPageState? page;
  // Sideways swipes belong to the photo while it is zoomed or being pinched,
  // and to nobody while it is being pulled away.
  bool locked = false;
  void lock() {
    final settled =
        !pages.hasClients ||
        ((pages.page ?? index.toDouble()) - index).abs() < .001;
    final now =
        dragging || page?.zoomed == true || pointers.length > 1 && settled;
    if (mounted && now != locked) setState(() => locked = now);
  }

  void turn(int to) {
    if (to == index) return;
    speed = null;
    setState(() {
      index = to;
      page = null;
    });
    widget.onShow?.call(item);
    lock();
  }

  // The page behind shows only during the transition and while dragging.
  // Covering it otherwise saves drawing a whole grid under every zoom frame.
  ModalRoute<Object?>? route;
  void cover(bool covered) {
    final entries = route?.overlayEntries;
    if (entries == null || entries.isEmpty) return;
    if (covered && route?.animation?.isCompleted != true) return;
    entries.first.opaque = covered;
  }

  void moved(AnimationStatus status) {
    if (status.isCompleted && pull.value == 0) cover(true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (route != null) return;
    route = ModalRoute.of(context);
    route?.animation?.addStatusListener(moved);
  }

  @override
  void dispose() {
    route?.animation?.removeStatusListener(moved);
    pull.dispose();
    pages.dispose();
    super.dispose();
  }

  // Raw pointers leave pinch, double tap and zoomed panning to PhotoView.
  void press(PointerDownEvent e) {
    pointers.add(e.pointer);
    page?.press(e, pointers.length == 1);
    if (pointers.length > 1) {
      speed = null;
      settle();
    } else if (page?.zoomed != true) {
      speed = VelocityTracker.withKind(e.kind)
        ..addPosition(e.timeStamp, e.position);
      origin = e.position;
    }
    lock();
  }

  void move(PointerMoveEvent e) {
    if (speed == null) return;
    speed!.addPosition(e.timeStamp, e.position);
    final delta = e.position - origin;
    if (!dragging) {
      if (delta.distance < kTouchSlop) return;
      if (delta.dy <= delta.dx.abs()) {
        speed = null;
        return;
      }
      dragging = true;
      lock();
      cover(false);
      origin = e.position;
      return;
    }
    pull.value = math.max(0, delta.dy);
  }

  void lift(PointerEvent e) {
    pointers.remove(e.pointer);
    page?.tapped(e, moved: dragging);
    scheduleMicrotask(lock);
    final fling = speed?.getVelocity().pixelsPerSecond.dy ?? 0;
    speed = null;
    if (!dragging) return;
    if (e is PointerUpEvent &&
        fling > -100 &&
        (pull.value > 120 || pull.value > 24 && fling > 700)) {
      dragging = false;
      Navigator.maybePop(context);
    } else {
      settle();
    }
  }

  void settle() {
    dragging = false;
    if (pull.value == 0 || context.still) {
      pull.value = 0;
      cover(true);
      return;
    }
    pull
        .animateTo(0, duration: Motion.filter, curve: Curves.easeOutCubic)
        .whenComplete(() {
          if (mounted && !dragging && pull.value == 0) cover(true);
        });
  }

  @override
  Widget build(BuildContext context) {
    final m = item;
    return Theme(
      data: InkSet.dark.theme(),
      child: AnimatedBuilder(
        animation: pull,
        builder: (context, child) => ColoredBox(
          color: Colors.black.withValues(
            alpha: 1 - (pull.value / 420).clamp(0.0, .85),
          ),
          child: child,
        ),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          extendBodyBehindAppBar: true,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            leading: Center(
              child: IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => Navigator.maybePop(context),
                icon: CircleAvatar(
                  radius: 19,
                  backgroundColor: context.ink.scrim,
                  child: Icon(
                    LucideIcons.chevronLeft,
                    color: context.ink.onMedia.text,
                  ),
                ),
              ),
            ),
            titleSpacing: 0,
            title: DecoratedBox(
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: context.ink.scrim,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    DateFormat.yMMMd().format(m.date),
                    style: style(15, 620, context.ink.onMedia.text),
                  ),
                ),
              ),
            ),
            actions: [
              FavouriteButton(m),
              IconButton(
                tooltip: 'File information',
                icon: CircleAvatar(
                  radius: 18,
                  backgroundColor: context.ink.scrim,
                  child: Icon(
                    LucideIcons.info,
                    size: 20,
                    color: context.ink.onMedia.text,
                  ),
                ),
                onPressed: () => showModalBottomSheet(
                  context: context,
                  sheetAnimationStyle: context.transition,
                  useSafeArea: true,
                  builder: (c) => SafeArea(
                    child: SingleChildScrollView(
                      padding: gutter,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m.title, style: style(22, 710)),
                          const SizedBox(height: 6),
                          Text(
                            DateFormat.yMMMMd().add_jm().format(m.date),
                            style: style(14, 480, c.ink.muted),
                          ),
                          gap,
                          Wrap(
                            spacing: 9,
                            runSpacing: 8,
                            children: [
                              Pill('${m.asset.width} × ${m.asset.height}'),
                              Pill(m.weight),
                              if (m.video) Pill(clock(m.asset.duration)),
                            ],
                          ),
                          gap,
                          if (m.asset.relativePath != null) ...[
                            const Divider(),
                            gap,
                            Row(
                              children: [
                                Icon(
                                  LucideIcons.folder,
                                  color: c.ink.muted,
                                  size: 19,
                                ),
                                space,
                                Expanded(
                                  child: Text(
                                    m.asset.relativePath!,
                                    style: style(14, 500, c.ink.muted),
                                  ),
                                ),
                              ],
                            ),
                            gap,
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          body: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: press,
            onPointerMove: move,
            onPointerUp: lift,
            onPointerCancel: lift,
            child: AnimatedBuilder(
              animation: pull,
              builder: (context, child) => Transform.translate(
                offset: Offset(0, pull.value),
                child: Transform.scale(
                  scale: 1 - (pull.value / 1600).clamp(0.0, .14),
                  child: child,
                ),
              ),
              child: SafeArea(
                top: false,
                // Unzoomed photos let sideways drags through to the pages.
                child: PhotoViewGestureDetectorScope(
                  axis: Axis.horizontal,
                  child: PageView.builder(
                    controller: pages,
                    physics: locked || widget.items.length < 2
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    onPageChanged: turn,
                    itemCount: widget.items.length,
                    itemBuilder: (context, i) => _PhotoPage(
                      widget.items[i],
                      key: ValueKey(widget.items[i].key),
                      active: i == index,
                      size: widget.size,
                      playback: i == widget.index ? widget.playback : null,
                      attach: (state) => page = state,
                      zoomChanged: lock,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// One photo or video in the viewer, with its own zoom.
class _PhotoPage extends StatefulWidget {
  const _PhotoPage(
    this.item, {
    super.key,
    required this.active,
    required this.size,
    required this.attach,
    required this.zoomChanged,
    this.playback,
  });
  final Media item;
  // On screen, rather than coming in from the side.
  final bool active;
  final int size;
  final Playback? playback;
  final ValueChanged<_PhotoPageState> attach;
  final VoidCallback zoomChanged;
  @override
  State<_PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<_PhotoPage>
    with SingleTickerProviderStateMixin {
  late final file = widget.item.file();
  final zoom = PhotoViewScaleStateController();
  // Double tap brings the tapped spot closer without moving it.
  final photo = PhotoViewController();
  final frame = GlobalKey();
  late final AnimationController closer;
  late final StreamSubscription<PhotoViewControllerValue> scaling;
  bool zoomed = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) widget.attach(this);
    closer = AnimationController(vsync: this, duration: Motion.photoExpand)
      ..addListener(approach);
    scaling = photo.outputStateStream.listen((value) {
      final scale = value.scale, fit = fitted;
      final now = scale != null && fit != null && scale > fit * 1.01;
      if (now == zoomed) return;
      zoomed = now;
      if (widget.active) widget.zoomChanged();
    });
  }

  @override
  void didUpdateWidget(_PhotoPage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) widget.attach(this);
  }

  @override
  void dispose() {
    scaling.cancel();
    closer.dispose();
    photo.dispose();
    zoom.dispose();
    super.dispose();
  }

  double? fitted;
  (double, Offset, double, Offset) path = (1, Offset.zero, 1, Offset.zero);
  Duration? tapTime;
  Offset tapAt = Offset.zero, touched = Offset.zero;
  bool alone = false;

  void press(PointerDownEvent e, bool single) {
    alone = single;
    touched = e.position;
    closer.stop();
    if (zoom.scaleState == PhotoViewScaleState.initial) fitted = photo.scale;
  }

  void approach() {
    final (scale, at, toScale, to) = path;
    final t = Curves.easeOutCubic.transform(closer.value);
    // The photo view keeps the picture's edges outside the screen.
    photo.updateMultiple(
      scale: scale + (toScale - scale) * t,
      position: Offset.lerp(at, to, t),
    );
    if (closer.isCompleted && toScale == fitted) {
      zoom.setInvisibly(PhotoViewScaleState.initial);
    }
  }

  void doubleTap(Offset point) {
    final area = frame.currentContext?.findRenderObject() as RenderBox?;
    final scale = photo.scale, fit = fitted;
    if (area == null || scale == null || fit == null) return;
    final close = scale > fit * 1.01;
    final to = close ? fit : fit * 2.5;
    final from = area.globalToLocal(point) - area.size.center(Offset.zero);
    path = (
      scale,
      photo.position,
      to,
      close ? Offset.zero : from - (from - photo.position) * (to / scale),
    );
    if (context.still) {
      closer.value = 1;
      approach();
    } else {
      closer.forward(from: 0);
    }
  }

  // Raw pointers again, because the photo view handles its own double tap.
  void tapped(PointerEvent e, {required bool moved}) {
    final last = tapTime;
    final still =
        e is PointerUpEvent &&
        alone &&
        !moved &&
        (e.position - touched).distance < kTouchSlop;
    tapTime = null;
    if (!still) return;
    if (last != null &&
        e.timeStamp - last < kDoubleTapTimeout &&
        (e.position - tapAt).distance < kDoubleTapSlop) {
      doubleTap(e.position);
    } else {
      tapTime = e.timeStamp;
      tapAt = e.position;
    }
  }

  // The hero matches the photo's shape so it lands exactly over the preview.
  Widget still(Media m, {bool hero = false}) {
    final w = m.asset.orientatedWidth, h = m.asset.orientatedHeight;
    Widget image(int size) => Image(
      image: Thumbnail(m, size),
      fit: BoxFit.cover,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    final photo = Stack(
      fit: StackFit.expand,
      children: [image(widget.size), if (widget.size < 640) image(640)],
    );
    return Center(
      child: AspectRatio(
        aspectRatio: w > 0 && h > 0 ? w / h : 1,
        child: hero ? MediaHero(m, child: photo) : photo,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.item;
    const unavailable = Message(
      'Unavailable offline',
      'The original may have moved or may only be in cloud storage.',
      icon: LucideIcons.cloudOff,
    );
    return FutureBuilder<File?>(
      future: file,
      builder: (context, snap) => AnimatedBuilder(
        animation: ModalRoute.of(context)!.animation!,
        builder: (context, _) {
          // Hand over to the full photo once the thumbnail lands,
          // and back to the thumbnail before it flies home.
          final loaded =
              snap.connectionState == ConnectionState.done &&
              ModalRoute.of(context)!.animation!.isCompleted;
          final f = snap.data;
          return Stack(
            fit: StackFit.expand,
            children: [
              Opacity(
                opacity: loaded ? 0 : 1,
                child: still(m, hero: widget.active),
              ),
              if (loaded)
                f == null
                    ? unavailable
                    : m.video && !widget.active
                    ? still(m)
                    : m.video
                    ? Movie(f, playback: widget.playback, waiting: still(m))
                    : PhotoView(
                        key: frame,
                        imageProvider: FileImage(f),
                        controller: photo,
                        scaleStateController: zoom,
                        scaleStateCycle: (state) => state,
                        backgroundDecoration: const BoxDecoration(),
                        minScale: PhotoViewComputedScale.contained,
                        maxScale: PhotoViewComputedScale.covered * 4,
                        loadingBuilder: (_, _) => still(m),
                        errorBuilder: (_, e, s) => unavailable,
                      ),
            ],
          );
        },
      ),
    );
  }
}

// Plays the front card of a session silently. The thumbnail stays underneath
// until frames arrive, and remains if the file cannot be played.
class InlineVideoCard extends StatefulWidget {
  const InlineVideoCard(
    this.item, {
    super.key,
    required this.size,
    required this.active,
    this.playback,
  });
  final Media item;
  final int size;
  final bool active;
  final Playback? playback;
  @override
  State<InlineVideoCard> createState() => _InlineVideoCardState();
}

class _InlineVideoCardState extends State<InlineVideoCard> {
  VideoPlayerController? player;
  late final AppLifecycleListener life;
  // Identifies the latest start, so an earlier one still loading gives up.
  int run = 0;
  bool loading = false, failed = false, showing = false, resumed = true;
  bool covered = false, seeking = false;
  // Where it was set off from. The thumbnail stays until it moves on from here.
  Duration set = Duration.zero;
  late final playback = widget.playback ?? Playback();
  bool get playing => widget.active && resumed && !covered;

  @override
  void initState() {
    super.initState();
    life = AppLifecycleListener(
      onStateChange: (state) {
        resumed = state == AppLifecycleState.resumed;
        sync();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    sync();
  }

  @override
  void didUpdateWidget(InlineVideoCard old) {
    super.didUpdateWidget(old);
    sync();
  }

  // Reduce Motion leaves the still thumbnail in place. Another page on top only
  // pauses, so the video is ready where it stopped.
  void sync() {
    covered = ModalRoute.isCurrentOf(context) == false;
    if (!widget.active || context.still) {
      stop();
    } else if (player != null) {
      if (playing) {
        unawaited(resume(player!));
      } else {
        player!.pause();
        // Come back to the thumbnail rather than to a frame that may be gone.
        showing = false;
      }
    } else if (playing && !loading && !failed) {
      start();
    }
  }

  // The viewer may have moved on while this card was covered.
  Future<void> resume(VideoPlayerController video) async {
    if (seeking) return;
    final at = playback.within(video.value.duration);
    if (at != video.value.position) {
      seeking = true;
      await video.seekTo(at);
      if (video != player) return;
      seeking = false;
    }
    set = at;
    if (playing) await video.play();
  }

  void stop() {
    run++;
    loading = showing = seeking = false;
    player?.dispose();
    player = null;
  }

  Future<void> start() async {
    final id = ++run;
    loading = true;
    VideoPlayerController? next;
    try {
      final file = await widget.item.file();
      if (id != run) return;
      if (file == null) throw StateError('Unavailable');
      next = VideoPlayerController.file(
        file,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await next.setVolume(0);
      await next.setLooping(true);
      await next.initialize();
      if (id != run) {
        await next.dispose();
        return;
      }
      final from = playback.within(next.value.duration);
      if (from > Duration.zero) {
        await next.seekTo(from);
        if (id != run) {
          await next.dispose();
          return;
        }
      }
      loading = false;
      set = from;
      final ready = player = next;
      ready.addListener(() {
        if (id != run || seeking || !ready.value.isPlaying) return;
        final at = ready.value.position;
        playback.position = at;
        if (!showing && playing && at != set) setState(() => showing = true);
      });
      setState(() {});
      if (playing) await ready.play();
    } catch (_) {
      if (player != next) unawaited(next?.dispose());
      if (id == run) {
        stop();
        failed = true;
        if (mounted) setState(() {});
      }
    }
  }

  @override
  void dispose() {
    life.dispose();
    stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = player;
    final white = context.ink.onMedia.text;
    return Stack(
      fit: StackFit.expand,
      children: [
        MediaTile(widget.item, size: widget.size, duration: false),
        if (video != null)
          AnimatedOpacity(
            opacity: showing ? 1 : 0,
            duration: context.time(Motion.filter),
            child: FittedBox(
              fit: BoxFit.cover,
              clipBehavior: Clip.hardEdge,
              child: SizedBox.fromSize(
                size: video.value.size,
                child: VideoPlayer(video),
              ),
            ),
          ),
        Positioned(
          right: 14,
          bottom: 14,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: context.ink.scrim,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.play_arrow_rounded, size: 16, color: white),
                  const SizedBox(width: 3),
                  Text(
                    clock(widget.item.asset.duration),
                    style: style(12, 620, white),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    LucideIcons.volumeX,
                    size: 14,
                    color: white,
                    semanticLabel: 'Muted',
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class Movie extends StatefulWidget {
  const Movie(this.file, {super.key, this.playback, this.waiting});
  final File file;
  final Playback? playback;
  // Shown until the first frame is ready.
  final Widget? waiting;
  @override
  State<Movie> createState() => _MovieState();
}

class _MovieState extends State<Movie> {
  late final player = VideoPlayerController.file(widget.file);
  late final ready = open();
  // Starts silent, so opening a video in public is never a surprise.
  bool muted = true;
  void sound() {
    setState(() => muted = !muted);
    player.setVolume(muted ? 0 : 1);
  }

  Future<void> open() async {
    await player.setVolume(0);
    await player.initialize();
    final from = widget.playback?.within(player.value.duration);
    if (from != null && from > Duration.zero) await player.seekTo(from);
    if (!mounted) return;
    player.addListener(() => widget.playback?.position = player.value.position);
    await player.play();
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: ready,
    builder: (context, snap) {
      if (snap.hasError) {
        return const Message(
          'Playback unavailable',
          'This video could not be opened on this phone.',
        );
      }
      if (snap.connectionState != ConnectionState.done) {
        return widget.waiting ??
            const Center(child: CircularProgressIndicator());
      }
      return Column(
        children: [
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: player.value.aspectRatio,
                child: VideoPlayer(player),
              ),
            ),
          ),
          ValueListenableBuilder(
            valueListenable: player,
            builder: (c, v, _) => Row(
              children: [
                IconButton(
                  tooltip: v.isPlaying ? 'Pause' : 'Play',
                  onPressed: v.isPlaying ? player.pause : player.play,
                  icon: Icon(
                    v.isPlaying ? LucideIcons.pause : LucideIcons.play,
                  ),
                ),
                Expanded(
                  child: VideoProgressIndicator(
                    player,
                    allowScrubbing: true,
                    padding: const EdgeInsets.symmetric(vertical: 22),
                    colors: VideoProgressColors(playedColor: c.ink.lime),
                  ),
                ),
                space,
                Text(
                  '${clock(v.position.inSeconds)} / ${clock(v.duration.inSeconds)}',
                  style: style(13, 500, c.ink.text).tabular,
                ),
                IconButton(
                  tooltip: muted ? 'Unmute' : 'Mute',
                  onPressed: sound,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  icon: Icon(
                    muted ? LucideIcons.volumeX : LucideIcons.volume2,
                    semanticLabel: muted ? 'Unmute video' : 'Mute video',
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}
