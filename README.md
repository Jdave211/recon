# Recon

Recon is an offline-first iOS cut and bulk planner for novice and intermediate adults. Its core loop is **Plan -> Execute -> Measure -> Adjust**.

## Beta Scope

- Three tabs: Home, Workouts, and Food.
- A versioned Swift planner owns calorie, macro, timeline, workload, progression, activity, and safety decisions. AI selects the approved split and reviewed catalog exercises inside that blueprint.
- SwiftData is the on-device source of truth. Supabase provides Sign in with Apple, row-level protected sync, account export, and deletion.
- Workouts are selected from 873 licensed catalog records and support set logging, previous-set prefilling, substitutions, skips, progression, and a rest timer.
- Food supports USDA search, Open Food Facts barcode lookup, and authenticated text/photo estimates. Estimated entries require user confirmation.
- Apple Health access is contextual and read-only. Imported Health data remains on-device.
- Optional onboarding photos can be sent through an authenticated Edge Function for OpenAI-assisted anatomy mapping; Recon retains only the resulting anonymous proportions.
- The backend coach explains the deterministic plan and suggests compatible substitutions. It cannot generate or override targets.

## Supabase Setup

1. Create a Supabase project and enable Apple under Authentication providers.
2. Apply all migrations in `supabase/migrations`, including `202608150001_ai_plan_builder.sql`.
3. Seed the authenticated exercise catalog with `python3 scripts/seed_supabase_exercise_catalog.py` after setting `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` in the shell.
4. Deploy `plan-build`, `food-search`, `food-estimate`, `body-map`, and `delete-account` from `supabase/functions`.
5. Set function secrets: `USDA_FDC_API_KEY`, `OPENAI_API_KEY`, `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` where required.
6. Set `OPENAI_PLAN_MODEL=gpt-5.6-sol` and configure `OPENAI_PLAN_FALLBACK_MODEL` for the final automatic retry.
7. Supply `RECON_SUPABASE_URL` and `RECON_SUPABASE_PUBLISHABLE_KEY` as Xcode build settings. Only the publishable key belongs in the app.
8. Add the app's Sign in with Apple capability and Supabase callback configuration to the Apple Developer identifier used for TestFlight.

`body-map` uses `gpt-5.6` by default. Set `OPENAI_VISION_MODEL` to override it. Requests use structured outputs and `store: false`; source images are never written to Recon storage.

Debug builds without Supabase configuration permit a local-development account bypass. Release builds do not.
The account bypass does not bypass AI plan generation: onboarding remains blocked until the authenticated `plan-build` function returns a program that passes Recon's validator.

## Data Pipelines

```bash
python3 scripts/ingest_catalog.py
python3 scripts/ingest_knowledge.py
```

Catalog and knowledge records preserve source, license, confidence, and review status. Reddit posts and comments are excluded without licensed permission.

## Build And Test

Use an already-created simulator rather than relying on a device name that may create another runtime:

```bash
xcrun simctl list devices booted
xcodebuild test -project Recon.xcodeproj -scheme Recon \
  -destination 'platform=iOS Simulator,id=<BOOTED_DEVICE_UDID>'
```

Real-device verification is required for Apple Health and native Sign in with Apple before TestFlight submission.

See [Privacy Policy](docs/privacy-policy.md), [Workout Architecture](docs/workout-architecture.md), and [Beta Checklist](docs/testflight-beta-checklist.md).
