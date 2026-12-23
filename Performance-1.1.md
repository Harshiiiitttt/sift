# Sift 1.1 performance

The final Android profile run enabled cleaning with 40 media items at 7.95 seconds after Dart started. The catalogue finished at 12.74 seconds. Previously hashed duplicates were already available while the scanner still had work. The software GPU missed the 60 FPS target.

## Profile runs

Each column is one process launch. The first two runs helped identify contention between the initial analysis and foreground activity. The final build pauses idle analysis during ordinary sessions, skips already analysed photos in the initial 20 and batches scan writes. All runs used the same persistent test database and the media catalogue could be invalidated by Android between runs.

| Metric | Initial build | Initial build, relaunch | Final build |
|---|---:|---:|---:|
| First Flutter frame from Dart entry | 1.60 s | 5.97 s | 1.28 s |
| Cleaning enabled from Dart entry | 4.89 s | 12.07 s | 7.95 s |
| Catalogue complete | 13.23 s | 27.38 s | 12.74 s |
| Median tab switch | 248 ms | 116 ms | 107 ms |
| Median 10-frame gesture through saved decision | 1,219 ms | 1,250 ms | 1,099 ms |
| Swipe UI p50 / p95 | 2.09 / 38.67 ms | 1.98 / 31.75 ms | 1.81 / 19.71 ms |
| Swipe UI frames over 16.67 ms | 37/268 | 43/281 | 17/263 |
| Swipe raster p50 / p95 | 39.60 / 89.30 ms | 44.31 / 107.42 ms | 38.57 / 91.40 ms |
| Swipe raster frames over 16.67 ms | 267/268 | 281/281 | 262/263 |
| Peak sampled RSS | 275.6 MiB | 258.4 MiB | 283.6 MiB |
| Peak sampled Dart heap used | 73.5 MiB | 45.6 MiB | 37.2 MiB |
| First duplicate group available after scan request | 29.00 s | <1 ms cached | 6 ms cached |

## Interpretation

The final run had fewer slow UI frames. Raster time remained high, and the peak sampled resident set increased. Android background work, software rendering and warm caches varied. These observations do not establish a speedup over 1.0.1 or predict frame rates on a phone. The first duplicate measurement overlapped a gallery refresh. The cached measurements time access to the first group in memory, excluding screen rendering. All three measurements found a group before the scan ended.

## Method

Flutter profile mode with Impeller, OpenGL ES and software rendering on an Android API 36 x86_64 emulator at 720 × 1520. Android MediaStore contained 2,850 sample photo copies and 150 short generated videos. The repeated contents favour duplicate detection. The separate SQLite tests exercise 5,000 catalogue records, incremental changes, interrupted imports, suspended video hashing, cache reuse, partial removal and session recovery.

Build with `flutter build apk --profile --target-platform android-x64 -t tool/profile.dart --dart-define=SIFT_BENCH=true`. Use a disposable emulator with gallery permission and sample media. The harness uses a separate database, simulates a returning user, times when the Start sifting control and media are available, waits for indexing, switches tabs eight times, swipes right 12 times and requests duplicate analysis. First usable media measures access to the action, excluding photo decode. Gesture timings include ten drag frames, animation and persistence. UI and raster times come from Flutter FrameTiming. DevTools captured memory with periodic Android process samples.

The release bundle includes the timing logs and DevTools memory profiles in Profiles.zip. The benchmark makes no deletion requests. Native deletion, physical device rendering and iOS remain to be verified on hardware.
