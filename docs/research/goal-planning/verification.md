# Goal-planning verification

App verification completed locally on September 9, 2026; the database migration was subsequently applied to the linked Recon project. Read [the research and implementation report](report.md) for the source comparisons, policy choices, and remaining limitations. The changes extend the existing in-progress planning rebuild in this working tree.

## Results

| Check | Result |
|---|---|
| Full iOS unit suite, iPhone 17 Pro Max simulator | 186 tests executed, 2 skipped, 0 failures; 184 passed |
| Progress-engine suite after adding two maintenance regressions | 15 tests passed, including both new tests |
| Final app build after the Settings goal-intent correction | Build succeeded |
| Native compiler/materializer, standard intermediate cut | 390 configurations across all 26 programs, each materialized for 12 weeks, passed |
| Native compiler/materializer, beginner bulk | 390 configurations across all 26 programs, each materialized for 12 weeks, passed |
| Native compiler/materializer, 30-minute intermediate cut | 390 configurations across all 26 programs, each materialized for 12 weeks, passed |
| Production Swift → production server assembler → production Swift replay | Both beginner-bulk and 30-minute matrices passed, 390 plans each; all weeks, rotations, exact reps and starting loads checked |
| Selector and handler checks in those complete verification runs | 600 schema-valid decision variants, 100 optimal-assignment comparisons, cache/rebuild, invalid input, rate limiting and diagnostics passed per run |
| Nutrition matrix | 48 combinations of goal, sex, body weight and training frequency passed calorie, macro-energy, weekly-average and pace consistency checks |
| Activity onboarding screen | Rendered and visually inspected on the iPhone 17 Pro Max simulator; all five descriptive choices and the Continue control fit without clipping |

The full iOS run preceded the two new maintenance regressions; their targeted suite passed afterward. The final Settings change was then compiled successfully. These are distinct verification steps, not a claim that the final full suite contained 188 tests.

The first standard-cut run passed its 390 compiler configurations but stopped during historical-fixture replay because the fixture retained policy version 6. The verifier now first asserts that the old policy is rejected, then upgrades that fixture's local policy field for the separate historical-selection compatibility check. Both subsequent complete verification runs passed. The original fixture is retained unchanged.

The two skipped tests require explicit opt-in, authentication, and a live backend/device environment. No live model request, authenticated Supabase integration run, or physical-device test is claimed. Handler checks exercise the actual handler with a mocked edge environment; the deterministic assembler and Swift decoder/materializer are production code.

## Behavioral coverage

- Equipment, session time and weekly frequency constrain recommendations. Onboarding collects equipment and frequency before recommending a program and suggests session time automatically; the timeline step offers an optional duration edit. The later follow-up removes the activity question and infers a starting category from scheduled training and available step observations.
- A shorter dieting deadline does not increase training capacity, steps, conditioning, or muscle-building calorie requirements.
- Strength and return-to-training goals begin at maintenance, do not complete merely because scale weight is stable, and receive maintenance-specific trend reviews.
- Weight targets already reached do not force an ongoing surplus or deficit.
- Training/rest calorie cycling preserves the exact advertised seven-day average. Macro energy matches calorie targets within rounding tolerance.
- Program recipes retain distinct weekly volume and specialty priorities, including repeated bench practice for bench specialization.
- Saved goal intent survives profile snapshots and local persistence. Sync serialization includes the nullable intent column.
- Existing progression checks cover incomplete sessions, effort, overload, partial sets, phase changes and deload gates.

## Reproduction

Run from the repository root with Xcode, Swift and Node available:

```sh
bash scripts/verify_programming.sh
bash scripts/verify_programming.sh --bulk --beginner
bash scripts/verify_programming.sh --short
xcodebuild test -project Recon.xcodeproj -scheme Recon -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max'
xcodebuild test -project Recon.xcodeproj -scheme Recon -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max' -only-testing:ReconTests/ProgressEngineTests
xcodebuild build -project Recon.xcodeproj -scheme Recon -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max'
git diff --check
```

The actual simulator runs used the installed device's UUID. Local diagnostic logs and result bundles are under `/tmp/recon-goal-research/`: `verify2.log`, `verify-short.log`, `xcode-final.log`, `GoalPlanningFinal.xcresult`, `review-tests.log`, `MaintenanceReviews.xcresult`, and `build-final.log`. These are temporary diagnostics, not committed artifacts.

## Release status

App changes are implemented and tested locally. The updated Debug build was subsequently built for the connected iPhone 12, installed successfully, and launched using `devicectl`. This verifies device installation and launch, not a full physical-device functional test. The required database migration is deployed to the linked Recon Supabase project, `rtkfgbopsqtbpiewzuip`, matching the app's configured backend.

1. Applied `supabase/migrations/202609090001_training_goal_intent.sql` using `supabase db push --linked --skip-vault --yes`. A dry run confirmed this was the only pending migration; no seeds, roles or vault changes were included. The remote migration history now matches the local history. Schema queries confirmed `public.profiles.training_goal_intent` is nullable `text`, and its check constraint is validated and permits precisely the six expected intents or null.
2. The updated app is installed on the user's iPhone 12. Distribution to other users and any other pending planning-server changes still follow the project's normal release process.
3. Existing profiles with no saved intent retain their legacy cut/bulk meaning; the migration does not guess whether an old bulk profile meant strength or muscle gain.
4. Planning policy 8 and the new compiler version invalidate stale compiled plans. The existing explicit plan-update path generates and validates a replacement before activating it; this work has not rewritten users' live saved plans or workout logs.

Nutrition output is calorie/macronutrient targets and practical guidance. Preference- and allergy-aware meal menus still require those inputs and a separate meal-planning layer. Home-equipment granularity and outcome uncertainty are described in the report.

## Requested phone reset

At the user's request, the connected iPhone's previous plan was cleared and onboarding reopened. The cloud had no non-deleted profile, goal or program for the device's signed-in account; its previously deleted goal was additionally marked abandoned. The stored cloud profile ID is retained for the next setup to avoid the unique-account conflict that had blocked the phone's stale sync queue.

A focused persistence test passed before installation: clearing planning data removes the profile, revisions and pending sync while preserving logged weights, food and workout completions. A signed device build then passed and was installed. Device readback confirmed zero local profiles, program records, goals, revisions and queued sync entries; all six existing weight entries remained. The running app's route diagnostic confirmed onboarding. Sync pauses while no profile exists, preventing an incomplete setup from propagating deletions.

The reset is an explicitly invoked Debug launch operation after remote reconciliation, not an automatic reset on normal launch. No new goal or plan has been selected on the user's behalf.

## Frequency and progression follow-up

See [the investigation](frequency-and-progression.md). The full iOS suite passed 190 tests with two live-backend tests skipped. Two complete native runs each passed 390 configurations over 12 weeks: beginner bulk and 30-minute cut, including the Swift/server/Swift round trip. The subsequent database-codec regression passed in the persistence suite, and the final signed generic-iOS build succeeded.

The planner/UI update was installed on the phone and a current-plan rebuild was started. The device then became unavailable before verification of the rebuilt record or installation of the final sync-codec fix. Those device steps remain pending reconnection; no successful live sync of the rebuilt program is claimed.
