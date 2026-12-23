part of 'gallery.dart';

extension _Sync on Gallery {
  Future<String?> token(PermissionState access) async {
    if (!Platform.isAndroid || access != PermissionState.authorized) {
      return null;
    }
    try {
      final value = await device.invokeMethod<String>('token');
      if (value == null || value.isEmpty) return null;
      return '$value/${DateTime.now().timeZoneOffset.inMinutes}';
    } on PlatformException {
      return null;
    }
  }

  Future<List<Revision>> inventory() async {
    if (Platform.isAndroid) {
      final flat = (await device.invokeMethod<Int64List>('inventory'))!;
      return [
        for (int i = 0; i < flat.length; i += 4)
          (
            id: flat[i].toString(),
            modified: flat[i + 1],
            size: flat[i + 2],
            generation: flat[i + 3],
          ),
      ];
    }
    final rows = (await device.invokeListMethod<List>('inventory'))!;
    return [
      for (final row in rows)
        (
          id: row[0] as String,
          modified: row[1] as int,
          size: -1,
          generation: row[2] as int,
        ),
    ];
  }

  Future<List<Media>> fetch(List<Revision> revisions) async {
    final items = <Media>[];
    final pending = <Revision>[];
    if (Platform.isAndroid) {
      final ids = {for (final r in revisions) r.id: r};
      final rows = (await device.invokeListMethod<List>(
        'details',
        ids.keys.toList(),
      ))!;
      for (final d in rows) {
        final rev = ids[d[0]]!;
        if (d[2] == 0 || d[3] == 0) {
          pending.add(rev);
          continue;
        }
        items.add(
          Media(
            AssetEntity(
              id: d[0],
              typeInt: d[1],
              width: d[2],
              height: d[3],
              duration: d[4],
              orientation: d[5],
              title: d[6],
              createDateSecond: d[7],
              modifiedDateSecond: d[8],
              mimeType: d[9],
              relativePath: d[11],
            ),
            d[10],
            generation: rev.generation,
          ),
        );
      }
    } else {
      pending.addAll(revisions);
    }
    // PhotoKit and files with missing dimensions need individual metadata.
    for (int i = 0; i < pending.length; i += 8) {
      final chunk = await Future.wait(
        pending.skip(i).take(8).map((r) async {
          final original = await AssetEntity.fromId(r.id);
          if (original == null) return null;
          var asset = original;
          int size = r.size;
          if (size < 0) {
            try {
              size = await asset.fileSize;
            } on PlatformException {
              size = 0;
            }
          }
          if (asset.title == null && Platform.isIOS) {
            try {
              asset = asset.copyWith(title: await asset.titleAsync);
            } on PlatformException {
              /* Optional. */
            }
          }
          return Media(asset, size, generation: r.generation);
        }),
      );
      items.addAll(chunk.whereType<Media>());
    }
    return items;
  }
}
