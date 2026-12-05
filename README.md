# Recon

Recon is a native iPhone training and nutrition app built with **Swift 6, SwiftUI, SwiftData, and Supabase**. Its core loop is **Plan → Execute → Measure → Adjust**. This repository contains the app, tests, backend migrations/functions, exercise assets, and planning research needed to continue development.

**Development handoff: December 4, 2026.** Working beta, with remaining device and release checks. Run it on a MacBook in the **iOS Simulator**; there is no separate native macOS app target.

## Current state

- **Five tabs:** Today, Food, Progress, Plan, and More. Includes onboarding, a weekly calendar, program/block details, exercise library, nutrition logging, and progress reviews.
- **Planning:** deterministic Swift rules own calories, macros, timelines, schedule, training dose, and progression. The authenticated AI selector fills approved exercise slots and supplies validated starting-load estimates. Programs respond to goal, experience, equipment, available days/time, and anatomy priorities.
- **Workouts:** exact set/rep prescriptions, estimated starting weights, lb/kg entry, previous-set prefilling, guided sessions, working-set/effort logging, rest timers, skips, and progression based on completed performance. Context-aware swaps preserve movement role and dose.
- **Plans:** phased blocks, deloads, schedule/session-budget edits, and a fixed-date JSON importer. Imported external runs are read-only references. The importer is under More → Import dated training plan when authenticated.
- **Nutrition:** calorie cycling, macro targets, USDA search, Open Food Facts barcode lookup, and authenticated text/photo estimates that require confirmation.
- **Storage/account:** SwiftData is the local source of truth; Supabase provides Apple/anonymous authentication, normalized account-scoped sync, export, and deletion. Existing local records can be used offline after setup.
- **Health/anatomy:** contextual, read-only Apple Health imports stay on-device. Optional photo-based anatomy mapping uses an authenticated backend. The separate body-scan service defaults to a deterministic mock unless configured.
- **Catalog:** 873 bundled exercise records and images; 469 records are reviewed and plan-approved. Research inputs, provider outputs, and regression fixtures are retained under `docs/research/`.

## Screenshots

Captured from the Debug app in the iPhone 16e simulator using fictional demo data. The sample-plan gallery is a read-only developer tool; these are not screenshots of a newly generated personal plan.

<p>
  <img src="docs/screenshots/today.png" alt="Recon Today with fictional demo progress" width="245" />
  <img src="docs/screenshots/workout.png" alt="Recon strength workout preview with exercise prescriptions" width="245" />
  <img src="docs/screenshots/plan-samples.png" alt="Read-only generated sample plans and nutrition targets" width="245" />
</p>

## Run on a MacBook

### Requirements

- Full **Xcode 26.3** is the verified setup, with its command-line tools selected. The app's deployment target is iOS 17.0; older Xcode versions are not verified with the current Swift 6 code and pinned packages.
- An installed iOS Simulator runtime and an iPhone simulator. In Xcode, install a runtime in **Settings → Components**, then use **Window → Devices and Simulators → Simulators** to add a device if needed. Older Xcode versions may call Components “Platforms.”
- Git and Python 3 for the convenience launcher. Node.js is only needed for planning verification; Supabase CLI and provider credentials are only needed for backend work.
- This GitHub repository is **public** and can be cloned without an invitation. Pushing changes requires collaborator access, or you can fork it and open a pull request. No paid Apple Developer membership is needed for the simulator commands below.

```bash
git clone https://github.com/Jdave211/recon.git
cd recon
xcodebuild -version
```

If Xcode tools point at Command Line Tools instead of full Xcode:

```bash
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -runFirstLaunch
```

### Quickest preview: one command

```bash
./scripts/run_simulator.sh --demo
```

The launcher picks a booted iPhone simulator or boots an installed one, resolves Swift packages, builds Debug without device signing, installs the app, and opens it with a fictional profile/progress history. The first build takes longer while packages download. Build output lives in ignored `DerivedData/`.

**Use a dedicated simulator for demo data and do not sign in there with your real account.** Demo flags write persistent local records and can modify an existing profile's progress. They do not create an authenticated account or generate a personal AI plan. Some screens therefore use local fallback prescriptions. To inspect fully generated programs without credentials:

```bash
./scripts/run_simulator.sh --demo -- -reconSamplePlans
```

Select a particular simulator or screen:

```bash
xcrun simctl list devices available
./scripts/run_simulator.sh --device <SIMULATOR_UDID> --demo
./scripts/run_simulator.sh --demo -- -reconTab plan
./scripts/run_simulator.sh --demo -- -reconWorkout
```

To see the normal welcome/onboarding flow, run without `--demo` on a fresh simulator:

```bash
./scripts/run_simulator.sh
```

The launcher never erases app data. Removing launch flags does not remove demo records. To start fresh, delete **Recon** from that simulator's Home Screen, or uninstall it explicitly (this deletes that simulator's Recon data):

```bash
xcrun simctl uninstall <SIMULATOR_UDID> com.davejaga.recon
```

### Run from Xcode

```bash
open Recon.xcodeproj
```

1. Wait for Swift Package Manager to resolve dependencies. `Package.resolved` is checked in; no CocoaPods/npm install is required for the iOS app.
2. Select scheme **Recon**, then an **iPhone simulator**, and press **⌘R**.
3. For the demo, open **Product → Scheme → Edit Scheme → Run → Arguments** and enable `-reconSeedProfile`, `-reconSeedProgress`, and `-reconMain`. Add `-reconSamplePlans` to open the gallery. Remove them for ordinary onboarding. These switches only exist in Debug.

Additional Debug routes: `-reconWelcome`, `-reconOnboarding`, `-reconTab today|food|activities|plan|more` (`activities` is the Progress tab), `-reconCalendar`, and `-reconPlanOverview` (last two used with the Plan tab). Avoid `-reconResetPlan` unless intentionally clearing planning data.

For a physical iPhone, select your own team in **Signing & Capabilities** for both targets, use a bundle identifier provisioned for your account, and configure Sign in with Apple/HealthKit as appropriate. The checked-in team belongs to the original developer. Health permissions, native Apple sign-in, camera flows, and responsiveness need real-device verification.

## Backend and configuration

**You can preview the app without setting up Supabase.** Completing normal AI onboarding, syncing, food search/estimates, anatomy photo mapping, export, and deletion requires a working configured backend. A failed backend request is surfaced in the UI; Debug demo mode does not verify those integrations.

The project currently includes the original Supabase URL and **publishable client key** in its build settings, with matching defaults in `Recon/Services/ReconConfiguration.swift`. These identify the shared development backend; they are not admin credentials. Its availability and current deployed version were not verified during this handoff. Use a separate Supabase project for independent backend development.

Override these **Xcode target build settings** (both Debug and Release) to point at your project:

| Setting | Purpose |
| --- | --- |
| `RECON_SUPABASE_URL` | Your Supabase project URL |
| `RECON_SUPABASE_PUBLISHABLE_KEY` | Public client/publishable key |
| `RECON_BODY_SCAN_BASE_URL` | Optional separate body-scan HTTP service; empty uses the deterministic mock |

These settings feed the generated Info.plist. A shell `.env` file is **not** automatically loaded by the iOS app. Empty Supabase settings fall back to the bundled defaults; they do not disable the backend or activate a local account bypass. The explicit Debug demo arguments are the supported handoff preview route.

### Set up your own Supabase project

1. Install/sign in to the Supabase CLI, create a project, and link it from this repo:

   ```bash
   supabase login
   supabase link --project-ref <YOUR_PROJECT_REF>
   supabase db push --dry-run
   supabase db push
   ```

   Review migrations before applying them to an existing database. Apply **all** checked-in migrations in order, including normalized sync/backfill, program blocks, workout effort, training intent, and equipment/shoulder changes through `202609100001_program_equipment_and_shoulders.sql`.

2. Enable **Anonymous Sign-Ins** for temporary onboarding sessions. Enable/configure the **Apple** auth provider for native Apple sign-in with your app's identifier and Apple credentials.
3. Seed the reviewed exercise catalog. Supply credentials in your local shell, never in the app:

   ```bash
   export SUPABASE_URL='https://<YOUR_PROJECT_REF>.supabase.co'
   export SUPABASE_SERVICE_ROLE_KEY='<YOUR_SERVER_ONLY_SERVICE_ROLE_KEY>'
   python3 scripts/seed_supabase_exercise_catalog.py
   ```

4. Set server secrets through the Supabase dashboard or CLI: `OPENAI_API_KEY`, `USDA_FDC_API_KEY`, and a valid `OPENAI_PLAN_MODEL`/`OPENAI_PLAN_FALLBACK_MODEL` available to your provider account. Optional overrides are `OPENAI_MODEL` for food estimates and `OPENAI_VISION_MODEL` for photo mapping. Current code defaults are `gpt-5.6-sol`, `gpt-4.1-mini`, and `gpt-5.6`, respectively; confirm model availability rather than assuming these defaults work in a new account. Supabase hosted functions provide `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` automatically.
5. Deploy all six functions with the checked-in JWT verification settings:

   ```bash
   supabase functions deploy
   ```

   Functions: `plan-build`, `food-search`, `food-estimate`, `body-map`, `account-export`, and `delete-account`.
6. Set the two iOS build settings above, rebuild, and verify onboarding with a fresh test account. The client and `plan-build` must be updated together when the blueprint/selection contract changes.

Never put OpenAI keys, service-role keys, or other provider secrets in Swift, screenshots, or committed configuration. Local `.env*` and `*.xcconfig.local` files are ignored. Do not share the original developer's personal credentials; obtain project access or use your own backend.

The optional Python coach/body-scan service has its own [setup instructions](trainer_agent/README.md). It is not required to build the iOS app. The coach explains the deterministic plan and cannot override its targets.

## Verify changes

Run XCTest on an installed simulator (use its UDID from `simctl`, not a machine-specific device name):

```bash
xcodebuild test -project Recon.xcodeproj -scheme Recon \
  -configuration Debug -destination 'platform=iOS Simulator,id=<SIMULATOR_UDID>' \
  CODE_SIGNING_ALLOWED=NO
```

Two live AI tests are intentionally skipped unless `RECON_LIVE_PLAN_TEST=1` is set in the test environment. They require a signed-in device and may incur provider usage. The normal suite does not establish live backend health.

Verify the production planner on macOS without the simulator (requires Xcode and Node.js; Node 24+):

```bash
bash scripts/verify_programming.sh
bash scripts/verify_programming.sh --beginner --bulk
bash scripts/verify_programming.sh --swap-audit
bash scripts/verify_programming.sh --performance
```

The default run checks catalog roles, compiler/materializer scenarios, progression gates, and server-selector fixture replay. Performance mode checks the stored-program cache and sample-program fingerprint; timings are native calculations, not iPhone frame-rate measurements.

**Handoff verification:** see [verification notes](docs/handoff-verification.md) for the fresh build, test results, and screenshot provenance from this handoff. Historical device/live-generation evidence remains in the research and performance documents; it is not a new backend verification.

## Where to continue

| Area | Start here |
| --- | --- |
| App startup, routing, Debug switches | `Recon/ReconApp.swift`, `Recon/RootView.swift` |
| Main screens and calendar | `Recon/Views/RunnaInspiredMainViews.swift` |
| Onboarding and goal setup | `Recon/Views/OnboardingView.swift` |
| Blueprint, weekly design, dose | `Recon/Services/PlanBlueprintBuilder.swift` |
| AI contract, validation, block projection | `Recon/Domain/AIPlanModels.swift`, `Recon/Services/AIPlanService.swift` |
| Today prescriptions, progression, substitutions | `WorkoutPlanner.swift`, `ProgressEngine.swift`, `WorkoutSubstitutionEngine.swift` under `Recon/Services/` |
| Workout UI and persistence | `Recon/Views/WorkoutView.swift`, `WorkoutGuidedSessionView.swift`, `Recon/Services/WorkoutSessionRecorder.swift` |
| Nutrition/timeline calculations | `Recon/Services/NutritionCalculator.swift` |
| Local models and sync | `Recon/Domain/SwiftDataModels.swift`, `NormalizedSyncRows.swift`, `Recon/Services/NormalizedSyncStore.swift`, `SyncEngine.swift` |
| Dated plan import | `Recon/Services/FixedDatePlanImport.swift`, `Plans/` (existing user-owned example, with source links) |
| Backend | `supabase/functions/`, `supabase/migrations/`, `supabase/tests/` |
| Regression tests / research | `ReconTests/`, `scripts/`, `docs/research/` |

### Known limits and useful next work

- **Finish release verification:** fresh-account onboarding, two-device sync, offline recovery, export/deletion, Health permission changes, and current-device interaction profiling. See the [TestFlight checklist](docs/testflight-beta-checklist.md).
- **Day-specific exercise swaps are device-local.** They need a dedicated normalized sync row/table before claiming cross-device support. See [substitution behavior and gaps](docs/exercise-substitutions.md).
- **Onboarding supports 2–5 training days.** Some internal recipes handle six days, but an explicit six-day request is not reliably preserved through legacy availability handling. See the [varied-input audit](docs/research/goal-planning/varied-inputs/report.md).
- AI starting loads and forecasts are labelled estimates. They are not measured strength, and provider/model availability must be checked in your environment. Genuine logged working sets govern progression.
- The sample gallery does not install sample programs or exercise auth/sync. Fixed-date import activates a dated program; keep personal plan files separate from synthetic regression fixtures.
- Historical research notes reference temporary `/tmp` artifacts and devices that are not portable setup requirements. Retained JSON/Markdown fixtures in this repo are the reproducible evidence.

Further context: [workout architecture](docs/workout-architecture.md), [dynamic programming](docs/dynamic-programming.md), [iOS performance work](docs/ios-performance.md), [training intelligence](docs/training-intelligence.md), [privacy policy](docs/privacy-policy.md), and [third-party asset notices](THIRD_PARTY_NOTICES.md).

### Data pipeline maintenance

The normalized catalog and images are already bundled. Do not re-ingest them just to launch the app. When intentionally updating source data:

```bash
python3 scripts/ingest_catalog.py
python3 scripts/ingest_knowledge.py
node scripts/enrich_substitution_roles.mjs --check
```

Preserve source, license, confidence, and review metadata. Reddit posts/comments require licensed permission and are excluded by default.
