import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as image;

// Read the original as a stream, even for very large images.
Future<String> fileDigest(String path) async =>
    (await sha256.bind(File(path).openRead()).first).toString();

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
  double sum = 0, squared = 0;
  int n = 0;
  for (int y = 1; y < grey.height - 1; y += 2) {
    for (int x = 1; x < grey.width - 1; x += 2) {
      final v =
          4 * grey.getPixel(x, y).r -
          grey.getPixel(x - 1, y).r -
          grey.getPixel(x + 1, y).r -
          grey.getPixel(x, y - 1).r -
          grey.getPixel(x, y + 1).r;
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

// One isolate for a whole scan. Starting a new one for each photo cost more
// main-thread time than sending it the work.
class FeatureWorker {
  FeatureWorker._(this._isolate, this._send, this._replies);
  final Isolate _isolate;
  final SendPort _send;
  final ReceivePort _replies;
  final _waiting = <int, Completer<Features>>{};
  int _id = 0;

  static Future<FeatureWorker> start() async {
    final replies = ReceivePort();
    final ready = Completer<FeatureWorker>();
    final Isolate isolate;
    try {
      isolate = await Isolate.spawn(_serve, replies.sendPort);
    } catch (_) {
      replies.close();
      rethrow;
    }
    late final FeatureWorker worker;
    replies.listen((message) {
      if (message is SendPort) {
        worker = FeatureWorker._(isolate, message, replies);
        ready.complete(worker);
        return;
      }
      final (id, result) = message as (int, Features?);
      final waiting = worker._waiting.remove(id);
      if (result == null) {
        waiting?.completeError(const FormatException('Image unavailable'));
      } else {
        waiting?.complete(result);
      }
    });
    return ready.future;
  }

  static void _serve(SendPort replies) {
    final jobs = ReceivePort();
    replies.send(jobs.sendPort);
    jobs.listen((message) {
      final (id, data) = message as (int, TransferableTypedData);
      Features? result;
      try {
        result = features(data.materialize().asUint8List());
      } catch (_) {
        // Reported as unreadable.
      }
      replies.send((id, result));
    });
  }

  Future<Features> read(Uint8List bytes) {
    final done = _waiting[++_id] = Completer<Features>();
    _send.send((_id, TransferableTypedData.fromList([bytes])));
    return done.future;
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
