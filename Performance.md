# Sift 1.0.1 performance

On the benchmark emulator, cleaning became available about 91% sooner. The first 40 items enabled cleaning while the remaining metadata was still being indexed. Returning users go straight to Home. The first launch after installing the app still includes onboarding.

| Metric | 1.0.0 | 1.0.1 fresh catalog | 1.0.1 cached catalog |
|---|---:|---:|---:|
| Android cold activity launch, am start -W | 14.31 s | 12.43 s | 4.95 s |
| Dart entry to first Flutter frame | 2.55 s | 2.37 s | 1.15 s |
| Dart entry to cleaning enabled | 56.10 s | 5.05 s | 2.02 s |
| Dart entry to full index ready | 56.10 s | 24.46 s | 2.59 s |
| Median tab switch, 8 taps | 65.0 ms | 69.4 ms | 52.0 ms |
| Median return to visited tabs, last 4 taps | 53.2 ms | 29.4 ms | 37.3 ms |
| Median 10-frame drag through saved decision | 1,055 ms | 792 ms | 866 ms |
| Swipe UI frame p95 | 39.6 ms | 11.7 ms | 13.7 ms |
| Swipe UI frames over 16.67 ms | 39/276 | 10/297 | 8/300 |
| Swipe raster frame p95 | 66.6 ms | 51.3 ms | 53.9 ms |
| Peak sampled process RSS | 301.1 MiB | 278.4 MiB | 271.7 MiB |
| Peak sampled process PSS | 203.7 MiB | 180.5 MiB | 175.3 MiB |
| Peak sampled Dart heap used | 24.0 MiB | 25.2 MiB | 24.2 MiB |

## What changed

The old permission gate waited for a full gallery read even after the first page arrived. Android now reads a lightweight revision inventory on a worker, fetches changed metadata in batches and publishes the first page immediately. Full access on supported Android versions allows an unchanged MediaStore generation to bypass the inventory. Limited access and iOS still require a visibility check. SQLite keeps revisions, month keys, session decisions and scan results. In-memory counters update with new pages and decisions.

Albums load on demand. The default grid reuses the ordered media list. The swipe deck retains the visible cards and preloads the next two previews. Encoded previews use a private temporary cache. The decoded image cache has a 48 MiB budget. Deletion still requires review, confirmation, revision checks and verified native removal.

## Method and limits

One successful profile run per column on the same Android API 36 x86_64 emulator using software graphics, 720 × 1520, two virtual CPUs and 2 GiB guest RAM. MediaStore held 2,850 copies of a sample photo and 150 short videos. The repeated content limits how representative the workload is. No files were deleted. The 5,000-item SQLite regression test separately covers cache reuse, changed and removed entries, and permission narrowing.

The harness in tool/profile.dart simulates an onboarded user with permission granted. Run only on a disposable emulator with the gallery already populated. Build with `flutter build apk --profile --target-platform android-x64 -t tool/profile.dart --dart-define=SIFT_BENCH=true`. Launch twice for a fresh and cached catalog. The baseline used the archived 1.0.0 Dart and native sources with the same gesture sequence and a fresh benchmark database. The cached run also retained previous review decisions and OS caches.

Android launch and Dart times overlap and must not be added. The first frame is the splash on the baseline and Home on the optimized build. Cleaning enabled requires access, available media and the Start sifting button in the widget tree. It does not measure first decoded pixels. After indexing, the harness tapped each tab twice and swiped right 12 times. Tab times end one Flutter frame after selection. FrameTiming measures UI and raster work separately. The profiles directory contains timing logs and Flutter DevTools memory samples with Android dumpsys PSS sampled at intervals of at least five seconds. Sampling can miss peaks.

First visits still incurred work. Across all eight taps the fresh-catalog median regressed by 4.5 ms, while the repeat-visit median improved. The sampled Dart heap rose slightly. Almost all raster frames exceeded 16.67 ms on software graphics. These runs do not establish 60 fps or physical phone performance. Android hardware and iOS measurements remain outstanding.
