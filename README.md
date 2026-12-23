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
