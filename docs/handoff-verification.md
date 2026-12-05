# Development handoff verification

December 4, 2026 (America/Regina).

## Environment

- macOS with Xcode 26.3 (17C529), Swift 6 project settings.
- iPhone 16e device type, iOS 26.3 Simulator runtime.
- Node.js 24.14.0; Python 3.14.3.
- Separate, freshly created `Recon Handoff` simulator for screenshot capture.

## Checks

- Fresh simulator `build-for-testing`, with code signing disabled: passed.
- Final full iOS XCTest run: **224 tests, 222 passed, 2 opt-in live tests skipped, 0 failures** on the iPhone 16e simulator (iOS 26.3). Result: `TEST SUCCEEDED`. No live provider calls were enabled.
- `bash scripts/verify_programming.sh`: passed. Includes 390 production compiler/materializer configurations over 12 weeks, progression/effort gates, 600 schema-valid selector variants, 100 optimal-assignment comparisons, request-handler fixtures, 100 wire-fixture replays, and 390 server-produced selections decoded/materialized in Swift. These are deterministic fixtures, not live provider calls.
- The first full XCTest run found two regressions (three failed assertions): the generated-plan test requested a workout before the program effective date, and recurring-schedule reviews ignored their supplied calendar when checking due days without a stored program. The test now selects a day within the generated program; the review now uses its supplied calendar for the recurring schedule.
- Native verification initially failed because the newly shared `PlanCalendarDay` helper lived inside the fixed-date importer, outside the native verifier's source list. Its unchanged implementation now lives in `Recon/Domain/DateHelpers.swift`, shared by the iOS build and native verifier.
- `scripts/run_simulator.sh`: shell syntax and simulator launch checked. It builds Debug, keeps existing simulator data, and forwards explicit demo/screen arguments.
- Credential-pattern scan of tracked and non-ignored handoff files: no private keys, OpenAI secret keys, GitHub tokens, Supabase secret keys, or JWTs detected. The existing public Supabase client configuration remains documented.

## Screenshot provenance

Screenshots in `screenshots/` are actual unedited simulator captures. The status bar is standardized to 9:41 using `simctl`. They use Debug-only fictional profile/progress data and the read-only generated-plan gallery, without signing into a personal account.

After running the launcher with `--demo` on a dedicated simulator, the routes are:

```bash
# Today
xcrun simctl launch --terminate-running-process <SIMULATOR_UDID> com.davejaga.recon \
  -reconSeedProfile -reconSeedProgress -reconMain
# Workout (dated strength preview)
xcrun simctl launch --terminate-running-process <SIMULATOR_UDID> com.davejaga.recon \
  -reconSeedProfile -reconMain -reconWorkout -reconWorkoutDate 2026-12-05
# Read-only generated samples
xcrun simctl launch --terminate-running-process <SIMULATOR_UDID> com.davejaga.recon \
  -reconSeedProfile -reconMain -reconSamplePlans
# Capture after the requested screen has rendered
xcrun simctl io <SIMULATOR_UDID> screenshot <OUTPUT.png>
```

## Scope

No backend migrations or function deployments were performed for this handoff. The original shared backend, provider model availability, real-device Apple sign-in/Health/camera flows, TestFlight distribution, and two-device synchronization were not reverified. Earlier device and live-generation results are retained in the linked research/performance notes with their original dates.
