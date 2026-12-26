import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';
import 'dart:math';
import 'package:sqflite/sqflite.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:intl/intl.dart';

part 'catalog.dart';
part 'gallery_sync.dart';

const device = MethodChannel('sift/device');
String bytes(int size, [int digits = 1]) {
  if (size <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = size.toDouble();
  var unit = 0;
  while (v >= 1000 && unit < 4) {
    v /= 1000;
    unit++;
  }
  return '${v.toStringAsFixed(unit == 0 || v >= 100 && digits == 1 ? 0 : digits)} ${units[unit]}';
}

String tally(int n, String unit) =>
    '${NumberFormat.decimalPattern().format(n)} $unit${n == 1 ? "" : "s"}';
String clock(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, "0")}';
String dayKey(DateTime date) => DateFormat('yyyy-MM-dd').format(date);
String version(AssetEntity a) =>
    '${a.id}|${a.createDateSecond}|${a.modifiedDateSecond}|${a.width}x${a.height}';

class Media {
  Media(this.asset, this.size, {this.generation = 0, this.storedMonth});
  final int generation;
  final String? storedMonth;
  final AssetEntity asset;
  final int size;
  late final String key = version(asset);
  String get scanKey => '$key/$generation/$size';
  String get id => asset.id;
  bool get video => asset.type == AssetType.video;
  late final DateTime date = asset.createDateTime;
  late final String month =
      storedMonth ?? '${date.year}-${date.month.toString().padLeft(2, '0')}';
  String get title => asset.title ?? (video ? 'Video' : 'Photo');
  static final _searchDate = DateFormat('MMMM yyyy EEEE yyyy-MM-dd');
  late final searchText =
      '$title ${asset.relativePath ?? ""} ${_searchDate.format(date)}'
          .toLowerCase();
  // The folder holding the file, when the device reports one.
  String? get album =>
      asset.relativePath?.split('/').where((e) => e.isNotEmpty).lastOrNull;
  String get weight => size > 0 ? bytes(size) : 'Size unknown';
  late final bool screenshot =
      !video &&
      ((Platform.isIOS && asset.subtype & 4 != 0) ||
          _capture.hasMatch('$title ${asset.relativePath}'));
  static final _capture = RegExp(
    r'screen[ _-]?(shot|capture)',
    caseSensitive: false,
  );
  Future<bool> local({bool original = false}) async =>
      !Platform.isIOS || await asset.isLocallyAvailable(isOrigin: original);
  Future<Uint8List?> thumbnail(int side) async {
    if (!await local()) return null;
    return asset.thumbnailDataWithSize(
      ThumbnailSize.square(side),
      quality: side > 500 ? 92 : 80,
    );
  }

  Future<File?> file({bool original = false}) async {
    if (!await local(original: original)) return null;
    return original ? asset.originFile : asset.file;
  }
}

typedef GalleryResult = ({
  PermissionState permission,
  List<Media> media,
  List<AssetPathEntity> albums,
});

class Gallery {
  late Catalog catalog;
  void Function(PermissionState)? onPermission;
  Progress? onPage;
  Future<List<AssetPathEntity>> folders() async =>
      PhotoManager.getAssetPathList(type: RequestType.common, hasAll: false);
  static const option = PermissionRequestOption();
  Future<GalleryResult> load({
    bool ask = false,
    void Function(List<Media>)? firstPage,
  }) async {
    final permission = ask
        ? await PhotoManager.requestPermissionExtend(requestOption: option)
        : await PhotoManager.getPermissionState(requestOption: option);
    onPermission?.call(permission);
    if (!permission.hasAccess) {
      await catalog.clear();
      return (
        permission: permission,
        media: <Media>[],
        albums: <AssetPathEntity>[],
      );
    }
    if (!PhotoManager.notifyingOfChange) {
      try {
        await PhotoManager.startChangeNotify();
      } on PlatformException {
        // Resume and pull-to-refresh remain available on older devices.
      }
    }
    final items = await catalog.sync(
      token: await token(permission),
      inventory: inventory,
      fetch: fetch,
      publish: (page) {
        if (page.isNotEmpty) onPage?.call(page);
      },
    );
    return (permission: permission, media: items, albums: <AssetPathEntity>[]);
  }

  // What an album's card shows. The cover is null when it is empty.
  Future<({AssetEntity? cover, int count})> face(AssetPathEntity path) async {
    final count = await path.assetCountAsync;
    final first = count == 0
        ? const <AssetEntity>[]
        : await path.getAssetListRange(start: 0, end: 1);
    return (cover: first.firstOrNull, count: count);
  }

  Future<Set<String>> album(AssetPathEntity path) async {
    final keys = <String>{};
    for (int page = 0; ; page++) {
      final batch = await path.getAssetListPaged(page: page, size: 300);
      keys.addAll(batch.map(version));
      if (batch.length < 300) return keys;
    }
  }

  // Never submit an ID whose content changed since the user reviewed it.
  Future<Set<String>> remove(List<Media> requested) async {
    final valid = <String, Media>{};
    for (int i = 0; i < requested.length; i += 6) {
      await Future.wait(
        requested.skip(i).take(6).map((m) async {
          try {
            final fresh = await AssetEntity.fromId(m.id);
            if (fresh != null &&
                version(fresh) == m.key &&
                (m.size == 0 || await fresh.fileSize == m.size)) {
              valid[m.id] = m;
            }
          } on PlatformException {
            // A file whose revision cannot be verified stays in the queue.
          }
        }),
      );
    }
    if (valid.isEmpty) return {};
    final reported = await PhotoManager.editor.deleteWithIds(
      valid.keys.toList(),
    );
    final access = await PhotoManager.getPermissionState(requestOption: option);
    if (!access.hasAccess) return {};
    final removed = <String>{};
    for (int i = 0; i < reported.length; i += 6) {
      await Future.wait(
        reported.skip(i).take(6).map((id) async {
          final item = valid[id];
          try {
            if (item != null && !await item.asset.exists) removed.add(item.key);
          } on PlatformException {
            // Other verified successes can still be counted.
          }
        }),
      );
    }
    return removed;
  }
}
