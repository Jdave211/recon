# iOS responsiveness: September 15, 2026

## Findings and changes

This was CPU work in the local rendering path, not evidence that the plan-generation
server or network was responsible for the reported UI slowness.

- `WorkoutProgramRecord.program` decoded a whole JSON program on **every read**.
  Today, Plan, Calendar and Workout all read it from computed properties. A larger
  checked-in sample is 245 KB. Each live record now retains only its latest decoded
  payload. Comparing the actual payload invalidates it after schedule edits or sync;
  an invalid new payload returns nil rather than an old plan. The cache is transient
  and does not change stored data or require a migration.
- `GeneratedWorkoutProgram.sessions(forWeek:)` repeatedly flattened historical
  weeks and scanned the exercise catalog for every lift and alternative. Historical
  exposure counts, opening slots, frequency and catalog IDs are now indexed once.
  Primary/alternative credit, deloads, rep progression and weights are unchanged.
- `WorkoutView` rebuilt the prescription and applied progression through many
  computed properties during a single view update. Its model-observing container now
  produces one input snapshot; the child owns scroll, sheet and workout-mode state.
  Log, profile, swap and plan changes still recompute the snapshot.
- The plan list projected every weight for each session-title label. Titles now
  read the appropriate block directly. The Today week pager retains its page tags
  but renders only the visible week and neighbours, not all 53 weeks of date cells.
- `ExerciseImageView` synchronously opened images in `body`, with no decoded cache.
  Its actor now serializes disk reading and ImageIO thumbnail decoding off the main
  actor. A purgeable NSCache has a 32 MB cost limit and an 80-entry limit. Cards use
  a maximum 384-pixel edge; fit/detail images use 1024. Cancelled views do not publish
  obsolete results; missing bundle images retain the remote/placeholder fallback.
- The substitution picker now uses a lazy stack. Ranking updates only when its
  source, session, profile or equipment inputs change. Preparing visible candidates
  shares one projected-week load lookup instead of projecting the entire week for
  each alternative.

## Measured results

Native macOS, optimized Swift production logic, same checked-in sample programs,
100 calls per measurement. **These are not iPhone launch or frame-rate measurements.**
Times below are milliseconds per call; repeated program reads include one cold decode.

| Work | Five-day, week 18 before | After | Two-day, week 12 before | After |
| --- | ---: | ---: | ---: | ---: |
| Read stored program | 3.431 | 0.037 | 0.809 | 0.010 |
| Project training week | 4.763 | 0.232 | 0.506 | 0.063 |
| Prepare day prescription from record | 8.355 | 0.254 | 1.351 | 0.086 |

The larger day-preparation path is approximately 33× faster in this microbenchmark.
Another final-code run measured 0.313 ms for that path (about 27×); timings vary with
machine load. Treat this as roughly a 30× reduction for this particular calculation,
not a promise that every screen is 30× faster.
The new screen boundary additionally removes repeated calls during unrelated UI
updates; no numerical end-to-end speedup is claimed for that change yet.

### Reproduce

```sh
bash scripts/verify_programming.sh --performance
```

This compiles the actual domain/planning code for macOS (not a simulator). It verifies
payload invalidation, corrupt-payload recovery, independent instances and SwiftData
save/reload. A sorted-JSON SHA-256 fingerprint captured before optimization verifies
all weeks of all six sample programs, including projected weights and alternative
loads. The benchmark fixes its timezone to UTC for deterministic date arithmetic.
If planning rules or fixture data intentionally change, review the output before
updating the golden fingerprint; do not update it merely to silence a regression.

Additional XCTest coverage checks cache invalidation after a same-ID sync replacement,
repeated-read performance, indexed catalog lookup, thumbnail sizing, resolution-specific
cache keys, pixel reuse and missing-image behavior. Build the tests without a simulator:

```sh
xcodebuild -project Recon.xcodeproj -scheme Recon -configuration Debug \
  -destination 'generic/platform=iOS' build-for-testing
```

The native production-planner regression run also passed all 390 compiler/materializer
configurations (12 weeks each) and the overload, partial-set, missing-effort, phase,
deload and incomplete-session checks.

## Physical-device findings after unlock

On September 15, the user unlocked the iPhone 12 (iOS 18.3.1). The Release build
launched successfully and Today was verified in a physical-device screenshot.
All **61 targeted XCTest tests passed on that phone**, with zero failures or skips,
including the new sync-metadata snapshot regression.

The first attached 30-second trace was mostly idle (10 CPU samples), so it does
not establish scrolling or exercise-sheet responsiveness. A subsequent cold-launch
Time Profiler recording captured 2,818 samples and a **2.371-second severe main-thread
hang**, beginning 1.489 seconds into the recording. Inclusive sampled CPU time was:

- `NormalizedSyncStore.captureLocalChanges`: 2,312 ms.
- `NormalizedSyncStore.localRows`: 2,225 ms.
- `NormalizedSyncStore.metadataDate`: 2,188 ms.
- `NormalizedSyncStore.appendSchedule`: 1,957 ms (overlaps the metadata time).

The underlying issue was an N+1 full-table fetch: every exported schedule, food,
weight or check-in row fetched and searched **all** sync metadata again. `localRows`
now fetches once and gives its collector an immutable compound-key → timestamp
dictionary. It is rebuilt per operation, not cached between syncs. The unit test
verifies schedule timestamps, table/ID isolation, refresh after a metadata edit,
and fallback after metadata deletion, using an isolated in-memory database.

A follow-up Release trace after the lookup fix reduced sampled capture CPU time
from 2,312 ms to 181 ms and row-building CPU from 2,225 ms to 96 ms. It still showed
one 253-ms microhang. The remaining capture phase now passes immutable `Sendable`
row values to a dedicated hashing actor, giving the main actor a real suspension
point while CPU hashing runs elsewhere. SwiftData models and `ModelContext` never
cross that boundary. Cancellation is checked before capture, during hashing and
before updating metadata/outbox. The regression test also verifies the queued
schedule payloads and cancellation behavior. All 61 device tests passed after the
worker change, followed by a passing cancellation-specific rerun on the phone.

The **final 20-second Release cold-launch recording** contained 771 CPU samples and
**zero hangs at the 250-ms reporting threshold**. Sync ran in that recording:
capture accounted for 182 ms of inclusive sampled CPU, row-building for 95 ms,
and hashing for 7 ms on a non-main thread. The important change is that this work
no longer forms one uninterrupted main-thread block. The updated Release app was
reinstalled and reopened on the physical phone after recording. This verifies the
observed startup freeze; it is not a claim that all touch/scroll interactions have
been captured or that every frame meets its rendering deadline.

Local verification artifacts (temporary, not checked in):

- `/tmp/recon-iphone-release-launch-20260915.trace`: 2.371-second baseline hang.
- `/tmp/recon-iphone-sync-fixed-launch-20260915.trace`: 253-ms lookup-fix microhang.
- `/tmp/recon-iphone-final-launch-20260915.trace`: final background-worker recording.
- `/tmp/recon-sync-worker-tests-20260915.xcresult`: 61 passing device tests.
- `/tmp/recon-sync-cancellation-test-20260915.xcresult`: passing cancellation rerun.

The original XCTest timing used `XCTAssertNotNil` on the whole decoded program inside
the measured loop and reported ~1.56 seconds/100 reads. That was not a trustworthy
measurement of the cache path. The revised test accumulates a small checksum and
asserts **outside** the measured loop: 100 warm model reads took 0.786–0.845 ms on the
physical phone in Debug. Do not benchmark assertions over large model values.

## Initial profiling limitations and remaining work

The connected iPhone was locked during the baseline recording. Instruments waited
for unlock and saved an unusable baseline; the mere presence of a `.trace` file is
not evidence that any frames or CPU samples were recorded. Device UI/scroll testing
and XCTest execution require the unlocked physical phone. Do not substitute a simulator.
An optimized, development-signed Release build was installed successfully, preserving
the app's data. Launch was explicitly denied by iOS because the phone was locked.
At that initial stage, the Debug app and XCTest bundle had built but had not yet
executed on the phone; see the verified run above. A local Instruments attempt also produced no
usable CPU call tree, so the quantitative results above come from the executable
benchmark, not a claimed Instruments hotspot sample.

For follow-up, record both Time Profiler and Animation Hitches on the same physical
phone/build configuration: cold launch, Today → workout, open Swap, change equipment,
open/close exercise details, log a set, run a rest timer, scroll Plan and swipe weeks.
Confirm Back still works, logs and swaps refresh immediately, and images do not jump
between reused cells. Compare optimized builds, outside the debugger, for daily-use
responsiveness. Debug `-Onone` performance is not representative of shipping code.

Sync capture/serialization still runs on the main actor, but the measured repeated
fetches described above have been removed. No unsafe background access to the main SwiftData
context, auth bypass, plan reset, sync throttling or data deletion was introduced.

## Apple guidance used

- [Improving app responsiveness](https://developer.apple.com/documentation/xcode/improving-app-responsiveness): keep interaction work short and UI work off busy main-thread paths.
- [Understanding and improving SwiftUI performance](https://developer.apple.com/documentation/xcode/understanding-and-improving-swiftui-performance): expensive body calculations amplify frequent view updates; measure with Instruments.
- [Reducing main-thread work by doing less](https://developer.apple.com/tutorials/instruments/reducing-main-thread-work-by-doing-less): avoid eagerly constructing off-screen content.
- [iOS Memory Deep Dive](https://developer.apple.com/videos/play/wwdc2018/416/): ImageIO downsampling avoids allocating full-resolution decoded buffers just to draw thumbnails.
