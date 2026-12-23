# Sift

Offline Flutter gallery organiser for Android and iOS. Swipe right to keep, left to queue for review, or up to favourite.

## Run locally

Requires Flutter 3.38.9 (Dart 3.10.8).

```sh
flutter pub get
flutter run
```

## Build

```sh
flutter build apk --release --split-per-abi
```

## Checks

```sh
flutter analyze --no-pub lib test
flutter test --no-pub --concurrency=1
```

## Sift 1.1

Hold a Library tile, then drag to select a range. Dragging back restores the previous selection. Hold at an edge to scroll. The heart in the full-screen viewer changes Sift favourites independently of the review queue. A favourite can still be marked for deletion.

Exact sets use original file hashes for photos and videos. Select extra copies excludes favourites, previous keeps and the suggested keeper. Selecting a file has no effect until you choose Keep or Mark. Only Review deletions can request removal. The device free space change includes unrelated system activity and may be zero or negative even when the system confirms removal.

Sift analyses the first 20 photos for blur and visual similarity in the foreground. Opening a category gives it priority. Ordinary swipe sessions pause this warmup. The scanner processes one file at a time and keeps results in SQLite. Large files use sizes from the gallery catalogue.

See [the 1.1 measurements](Performance-1.1.md). Local APK builds use a debug key for testing.
