import 'gallery.dart';

class MediaTotals {
  int photos = 0, videos = 0, size = 0, unknown = 0;
  MediaTotals([Iterable<Media> items = const []]) {
    for (final m in items) {
      change(m, 1);
    }
  }
  void change(Media m, int delta) {
    if (m.video) {
      videos += delta;
    } else {
      photos += delta;
    }
    size += m.size * delta;
    if (m.size <= 0) unknown += delta;
  }

  int get count => photos + videos;
  String get types => [
    if (photos > 0 || count == 0) '$photos photo${photos == 1 ? "" : "s"}',
    if (videos > 0 || count == 0) '$videos video${videos == 1 ? "" : "s"}',
  ].join(' and ');
  String get weight => unknown == 0
      ? bytes(size)
      : size == 0
      ? 'Size unknown'
      : 'At least ${bytes(size)}';
}
