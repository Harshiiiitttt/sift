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

Exact sets use original file hashes for photos and videos. Mark extras excludes favourites, previous keeps and the suggested original. It adds the copies to Review deletions. Selecting a file has no effect until you choose Keep or Mark. Only Review deletions can request removal. The device free space change includes unrelated system activity and may be zero or negative even when the system confirms removal.

While idle, Sift scans the whole gallery in the background for blurry and similar photos, screenshots and duplicates. Opening a category gives it priority, and swipe sessions pause the background scan. The scanner processes one file at a time and keeps results in SQLite. Large files use sizes from the gallery catalogue.

Albums can be protected from Settings or Library. Their media stays in the Library but is left out of sessions and cleanup suggestions.

See [the 1.1 measurements](Performance-1.1.md). Local APK builds use a debug key for testing.
