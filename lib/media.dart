import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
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
  });
  final Media item;
  final int size;
  final double radius;
  final bool duration;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: ColoredBox(
      color: context.ink.line,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image(
            image: Thumbnail(item, size),
            fit: BoxFit.cover,
            excludeFromSemantics: true,
            errorBuilder: (_, e, s) =>
                Icon(LucideIcons.cloudOff, color: context.ink.muted),
          ),
          if (item.video && duration)
            Positioned(
              bottom: 6,
              right: 6,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  child: Text(
                    '▶ ${clock(item.asset.duration)}',
                    style: style(11, 650, Colors.white),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

void preview(BuildContext context, Media item) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute(builder: (_) => Viewer(item), fullscreenDialog: true));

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
        backgroundColor: Colors.black54,
        child: Icon(
          active ? Icons.favorite : Icons.favorite_border,
          size: 21,
          color: active ? InkSet.dark.gold : Colors.white,
        ),
      ),
      onPressed: () => ref.read(siftProvider).favourite([item], !active),
    );
  }
}

class Viewer extends StatefulWidget {
  const Viewer(this.item, {super.key});
  final Media item;
  @override
  State<Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<Viewer> {
  late final file = widget.item.file();
  @override
  Widget build(BuildContext context) {
    final m = widget.item;
    const unavailable = Message(
      'Unavailable offline',
      'The original may have moved or may only be in cloud storage.',
      icon: LucideIcons.cloudOff,
    );
    return Theme(
      data: InkSet.dark.theme(),
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          title: Text(DateFormat.yMMMd().format(m.date)),
          actions: [
            FavouriteButton(m),
            IconButton(
              tooltip: 'File information',
              icon: const Icon(LucideIcons.info),
              onPressed: () => showModalBottomSheet(
                context: context,
                builder: (c) => SafeArea(
                  child: Padding(
                    padding: gutter,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(m.title, style: style(19, 650)),
                        gap,
                        Text(DateFormat.yMMMMd().add_jm().format(m.date)),
                        gap,
                        Text(
                          '${m.asset.width} × ${m.asset.height}  ·  ${m.weight}${m.video ? '  ·  ${clock(m.asset.duration)}' : ''}',
                        ),
                        gap,
                        if (m.asset.relativePath != null)
                          Text(m.asset.relativePath!),
                        gap,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: FutureBuilder<File?>(
            future: file,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return Center(
                  child: Image(
                    image: Thumbnail(m, 640),
                    fit: BoxFit.contain,
                    errorBuilder: (_, e, s) => const SizedBox.shrink(),
                  ),
                );
              }
              final f = snap.data;
              if (f == null) return unavailable;
              if (m.video) return Movie(f);
              return PhotoView(
                imageProvider: FileImage(f),
                minScale: PhotoViewComputedScale.contained,
                maxScale: PhotoViewComputedScale.covered * 4,
                errorBuilder: (_, e, s) => unavailable,
              );
            },
          ),
        ),
      ),
    );
  }
}

class Movie extends StatefulWidget {
  const Movie(this.file, {super.key});
  final File file;
  @override
  State<Movie> createState() => _MovieState();
}

class _MovieState extends State<Movie> {
  late final player = VideoPlayerController.file(widget.file);
  late final ready = player.initialize();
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
        return const Center(child: CircularProgressIndicator());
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
                ),
                space,
              ],
            ),
          ),
        ],
      );
    },
  );
}
