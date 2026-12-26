import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as image;

// Reads the original a piece at a time, even for very large files. The file is
// closed again after each piece: a scan can be held between two of them, and an
// app with a file open is closed by the system when its storage is unmounted.
const _piece = 1 << 21;
Future<String> fileDigest(String path) async {
  Digest? digest;
  final sum = sha256.startChunkedConversion(
    ChunkedConversionSink.withCallback((found) => digest = found.single),
  );
  for (int at = 0; ; at += _piece) {
    final file = File(path).openSync();
    final Uint8List piece;
    try {
      file.setPositionSync(at);
      piece = file.readSync(_piece);
    } finally {
      file.closeSync();
    }
    sum.add(piece);
    if (piece.length < _piece) break;
    await Future<void>.delayed(Duration.zero);
  }
  sum.close();
  return digest!.toString();
}

// Files up to this size are read whole. Larger ones are told apart by their ends
// first, which rules out nearly every video of equal length without reading it.
const wholeFile = 1 << 20;
const _end = 1 << 16;
Future<String> fileEdges(String path) async {
  final file = File(path).openSync();
  try {
    final length = file.lengthSync();
    final head = file.readSync(_end);
    file.setPositionSync(length > _end ? length - _end : 0);
    final tail = file.readSync(_end);
    return sha256.convert([...head, ...tail]).toString();
  } finally {
    file.closeSync();
  }
}

typedef Features = ({int hash, double focus});
Features features(Uint8List bytes) {
  final im = image.decodeImage(bytes);
  if (im == null) throw const FormatException('Image unavailable');
  final small = image.copyResize(
    im,
    width: 9,
    height: 8,
    interpolation: image.Interpolation.average,
  );
  int hash = 0;
  for (int y = 0; y < 8; y++) {
    for (int x = 0; x < 8; x++) {
      hash =
          (hash << 1) |
          (small.getPixel(x, y).luminance > small.getPixel(x + 1, y).luminance
              ? 1
              : 0);
    }
  }
  // Variance of a discrete Laplacian on a consistent thumbnail size.
  final grey = image.grayscale(im);
  final width = grey.width, height = grey.height;
  // Reading a pixel object for each sample took most of the time here.
  final num Function(int x, int y) at;
  if (grey.format == image.Format.uint8 && !grey.hasPalette) {
    final raw = grey.toUint8List();
    final step = grey.numChannels, row = grey.rowStride;
    at = (x, y) => raw[y * row + x * step];
  } else {
    at = (x, y) => grey.getPixel(x, y).r;
  }
  double sum = 0, squared = 0;
  int n = 0;
  for (int y = 1; y < height - 1; y += 2) {
    for (int x = 1; x < width - 1; x += 2) {
      final v =
          4 * at(x, y) -
          at(x - 1, y) -
          at(x + 1, y) -
          at(x, y - 1) -
          at(x, y + 1);
      sum += v;
      squared += v * v;
      n++;
    }
  }
  return (
    hash: hash,
    focus: n == 0 ? 0.0 : squared / n - (sum / n) * (sum / n),
  );
}

enum Job { features, digest, edges }

// One isolate for a whole scan. Starting a new one for each file cost more
// main-thread time than sending it the work.
class ScanWorker {
  ScanWorker._(this._isolate, this._send, this._replies);
  final Isolate _isolate;
  final SendPort _send;
  final ReceivePort _replies;
  final _waiting = <int, Completer<Object>>{};
  int _id = 0;
  Capability? _held;

  static Future<ScanWorker> start() async {
    final replies = ReceivePort();
    final ready = Completer<ScanWorker>();
    final Isolate isolate;
    try {
      isolate = await Isolate.spawn(_serve, replies.sendPort);
    } catch (_) {
      replies.close();
      rethrow;
    }
    late final ScanWorker worker;
    replies.listen((message) {
      if (message is SendPort) {
        worker = ScanWorker._(isolate, message, replies);
        ready.complete(worker);
        return;
      }
      final (id, result) = message as (int, Object?);
      final waiting = worker._waiting.remove(id);
      if (result == null) {
        waiting?.completeError(const FormatException('File unavailable'));
      } else {
        waiting?.complete(result);
      }
    });
    return ready.future;
  }

  static void _serve(SendPort replies) {
    final jobs = ReceivePort();
    replies.send(jobs.sendPort);
    jobs.listen((message) async {
      final (id, job, input) = message as (int, Job, Object);
      Object? result;
      try {
        result = switch (job) {
          Job.features => features(
            (input as TransferableTypedData).materialize().asUint8List(),
          ),
          Job.digest => await fileDigest(input as String),
          Job.edges => await fileEdges(input as String),
        };
      } catch (_) {
        // Reported as unreadable.
      }
      replies.send((id, result));
    });
  }

  Future<T> _ask<T extends Object>(Job job, Object input) {
    final done = _waiting[++_id] = Completer<Object>();
    _send.send((_id, job, input));
    return done.future.then((value) => value as T);
  }

  Future<Features> read(Uint8List bytes) =>
      _ask(Job.features, TransferableTypedData.fromList([bytes]));
  Future<String> digest(String path) => _ask(Job.digest, path);
  Future<String> edges(String path) => _ask(Job.edges, path);

  // Stops between two pieces of work, so even a long video is left within one
  // chunk. Isolates share a heap, and a busy one can hold up the screen.
  void hold() => _held ??= _isolate.pause(_isolate.pauseCapability);
  void release() {
    if (_held case final held?) _isolate.resume(held);
    _held = null;
  }

  void close() {
    _isolate.kill(priority: Isolate.immediate);
    _replies.close();
    for (final job in _waiting.values) {
      job.completeError(StateError('Closed'));
    }
    _waiting.clear();
  }
}

bool near(int a, int b) {
  int delta = a ^ b;
  for (int i = 0; i < 6 && delta != 0; i++) {
    delta &= delta - 1;
  }
  return delta == 0;
}

// At most six changed bits leaves at least two identical bytes. Index
// representatives by byte to avoid an all-pairs gallery comparison.
class SimilarIndex {
  final buckets = <int, List<String>>{};
  final hashes = <String, int>{};
  void clear() {
    buckets.clear();
    hashes.clear();
  }

  String? add(String key, int hash) {
    for (int i = 0; i < 8; i++) {
      final part = i * 256 + ((hash >> (8 * i)) & 255);
      for (final candidate in buckets[part] ?? const <String>[]) {
        if (near(hashes[candidate]!, hash)) return candidate;
      }
    }
    hashes[key] = hash;
    for (int i = 0; i < 8; i++) {
      (buckets[i * 256 + ((hash >> (8 * i)) & 255)] ??= []).add(key);
    }
    return null;
  }
}

List<List<String>> similar(Map<String, int> hashes) {
  final index = SimilarIndex();
  final groups = <String, List<String>>{};
  for (final e in hashes.entries) {
    final anchor = index.add(e.key, e.value);
    if (anchor != null) (groups[anchor] ??= [anchor]).add(e.key);
  }
  return groups.values.toList();
}

String classify(String text) {
  final t = text.trim().toLowerCase();
  if (RegExp(
    r'receipt|subtotal|tax invoice|amount paid|payment successful|grand total|transaction id|order total|paid to',
  ).hasMatch(t)) {
    return 'Receipts';
  }
  if (RegExp(
        r'type a message|last seen|delivered|imessage|whatsapp|reply|typing…|online|message\.\.\.',
      ).hasMatch(t) ||
      RegExp(r'\d{1,2}:\d\d').allMatches(t).length > 2) {
    return 'Conversations';
  }
  if (RegExp(r'notes?|to.do|checklist|reminders|shopping list').hasMatch(t)) {
    return 'Notes';
  }
  if (t.length > 420 ||
      RegExp(
        r'chapter|signature|statement|\.pdf|agreement|page \d',
      ).hasMatch(t)) {
    return 'Documents';
  }
  if (RegExp(
    r'when you|nobody:|pov:|me when|meanwhile|meme|be like',
  ).hasMatch(t)) {
    return 'Memes';
  }
  return 'Other';
}
