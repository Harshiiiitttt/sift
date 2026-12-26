import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'gallery.dart';

// Keep encoded previews in private temporary storage. The Flutter ImageCache
// coalesces requests and retains decoded pixels only within its memory budget.
class PreviewCache {
  static final _dir = Directory('${Directory.systemTemp.path}/sift-preview-v1');
  static int _epoch = 0, _written = 0;
  static bool _trimming = false;
  static File _file(Media media, int side) {
    final digest = sha256.convert(
      utf8.encode('${media.key}/${media.size}/${media.generation}/$side'),
    );
    return File('${_dir.path}/$digest');
  }

  // Saves a preview a scan has already read, so its page opens with it.
  static Future<void> keep(Media media, int side, Uint8List data) async {
    final file = _file(media, side), epoch = _epoch;
    if (!await file.exists()) await _put(file, data, epoch);
  }

  static Future<Uint8List?> read(Media media, int side) async {
    final epoch = _epoch;
    final file = _file(media, side);
    try {
      if (await file.exists()) {
        final data = await file.readAsBytes();
        if (data.isNotEmpty) return data;
      }
    } on FileSystemException {
      /* Evicted by the OS. */
    }
    final data = await media.thumbnail(side);
    if (data != null && data.isNotEmpty && epoch == _epoch) {
      unawaited(_put(file, data, epoch));
    }
    return data;
  }

  static Future<void> _put(File file, Uint8List data, int epoch) async {
    try {
      await _dir.create(recursive: true);
      final temp = File('${file.path}.tmp');
      await temp.writeAsBytes(data);
      if (epoch != _epoch) {
        await temp.delete();
        return;
      }
      await temp.rename(file.path);
      if (!_trimming && _written++ % 48 == 0) {
        _trimming = true;
        try {
          await compute(_trim, _dir.path);
        } finally {
          _trimming = false;
        }
      }
    } on FileSystemException {
      /* A cache miss must not block a swipe. */
    }
  }

  static void _trim(String path) {
    try {
      final files =
          Directory(path)
              .listSync(followLinks: false)
              .whereType<File>()
              .where((f) => !f.path.endsWith('.tmp'))
              .map((f) => (f, f.statSync()))
              .toList()
            ..sort((a, b) => b.$2.modified.compareTo(a.$2.modified));
      var bytes = 0;
      for (final (file, stat) in files) {
        bytes += stat.size;
        if (bytes > 48 * 1024 * 1024) file.deleteSync();
      }
    } on FileSystemException {
      /* Cleared concurrently. */
    }
  }

  static Future<void> clear() async {
    _epoch++;
    _written = 0;
    if (await _dir.exists()) await _dir.delete(recursive: true);
  }
}
