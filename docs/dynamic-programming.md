# Dynamic workout programming

Recon now compiles session contents from the selected schedule and program intent,
then asks the exercise selector to fill those movement slots. Exercise choice cannot
turn a lower-body day into an upper-body workout.

## Weekly structure

| Days | Candidate structures |
| --- | --- |
| 2 | Full body with different emphases; Upper / Lower |
| 3 | Full body; Upper / Lower / Full; specialist emphasis; Push / Pull / Legs |
| 4 | Upper / Lower strength and volume; full-body emphasis days |
| 5 | Push / Pull / Legs / Upper / Lower |
| 6 | Push / Pull / Legs, then volume-focused Push / Pull / Legs |

These are candidates, not a days-per-week switch. `WeeklyProgramDesigner` allocates
working sets against a weekly budget and compares the projected dose in every block.
It weighs major-muscle coverage, fractional compound assistance, anatomy priorities,
useful exposure frequency, session time and adjacent-day overlap (including the week
boundary). Short schedules evaluate all session orders; longer schedules compare
rotations and reversals while preserving their split structure.

For example, two spaced days can favor full body; consecutive weekend days can favor
upper/lower to reduce overlap. Full body is neither banned nor universally preferred.
The score, fractional credits, two-exposure preference and recovery penalties are
transparent product heuristics, not a scientifically validated optimality formula.
Time-limited plans may fall short of an aspirational volume target. One-day schedules
retain full body; equipment-limited and short-session programs keep their constraints.

## Prescriptions and progression

- New plans prescribe a single rep count, stored identically in both legacy rep
  fields for API compatibility. For example, 3 sets of 8, not 3 sets of 7–10.
- Primary strength work starts at 5 reps; other primary work at 8; supporting
  compounds at 10; isolation work at 12. Program, equipment and block adjustments
  can change these counts. These are product starting points, not proven optima.
- Blocks change sets, exact repetitions, effort and selected support exercises.
  Anchors stay familiar; variation is planned rather than random every workout.
- A shared dose compiler supplies both candidate evaluation and delivered blocks.
  Generated workouts do not add anatomy sets again after compilation. Novices retain
  at least three reps in reserve; build blocks restore the base budget rather than
  adding sets everywhere. Calendar time alone no longer decreases reps in reserve.
- Previous performance no longer overwrites the new session's target reps.
- Progression requires complete sessions, all working sets, compatible prescribed
  targets, consistent loads and reported reps in reserve on two performances.
  Unknown effort and partial logs cannot trigger an increase.
- Static holds are excluded from rep-prescribed slots. Push and pull arm slots
  require the correct primary muscle, including substitutions.
- Exercises may repeat on different days. Duplicate exercises within one workout
  are rejected. A lack of substitution options does not invalidate a usable plan.
- Existing users can explicitly update their old plan. Validation completes before
  the old program is deactivated, and training history is retained.
- Completed server jobs are revalidated against the current request before reuse.
  A stale cache entry without newly required weights is regenerated, not replayed
  repeatedly to a client that cannot accept it.

## Starting weights

No new onboarding questions or calibration workflow. The AI selects a numerical
starting-load estimate for every chosen exercise and every planned alternative,
using existing profile context, equipment, movement and prescribed reps/effort.
The server and Swift validator both require a complete, unique set of finite
estimates within conservative caps and equipment increments. Before validation,
the server restores blueprint order, removes unusable optional alternatives,
deduplicates estimates conservatively and rounds loads downward to permitted
increments/caps. It never invents a missing required exercise or weight. Invalid
required work triggers one bounded AI correction attempt, then a specific diagnostic
if it still fails, rather than silently creating zero-weight workouts.

These are unmeasured estimates, explicitly labelled `est.` in the interface—not
known strength, 1RM, or an assurance that a load is appropriate for every person.
The initial caps are conservative product guardrails, not research-derived strength
norms: novice/returning/65+ estimates are capped more cautiously; body size limits
the ceiling rather than predicting capability. There is no sex multiplier. Machine
loads are nominal settings and users may need to select a lighter available setting.
The logger advises lighter warm-ups and reducing the weight when form or reps slip.

Weights are stored in the immutable program/block payload, including substitutions,
and survive the existing normalized-sync block payload without a new schema column.
Workout rows, plan session details and logger resolve the same prescription. Dumbbell
loads are per hand except one-implement goblet movements; bodyweight means no added
load. Pounds are canonical storage; the saved onboarding preference controls lb/kg
display and entry conversion.

Logged working sets take precedence over AI estimates. A first missed rep target
reduces the next load; two comparable successes with sufficient reported reps in
reserve earn an increase. Higher-rep blocks estimate a lighter load from prior sets;
zero-weight logs cannot establish a weighted baseline. We do not automatically add
weight because a future week has arrived, or transfer a machine's weight to a
different exercise. Future unperformed exercises retain labelled estimates.

## Research basis

Split and full-body routines have comparable outcomes when volume is equated;
different splits are legitimate choices, not a claim that full-body training is
ineffective. [Ramos-Campo et al., 2024](https://pubmed.ncbi.nlm.nih.gov/38595233/).

The current ACSM guidance favors individualized, sustainable training and regular
major-muscle exposure; it distinguishes strength loading from hypertrophy volume.
[ACSM's 2026 update](https://acsm.org/resistance-training-guidelines-update-2026/).

Planned exercise variation has some support, but excessive randomness can undermine
progress tracking; the evidence does not establish one ideal rotation interval.
[Kassiano et al., 2022](https://pubmed.ncbi.nlm.nih.gov/35438660/).

Exact rep integers reduce user decisions. They are not claimed to outperform ranges
physiologically. No automatic gender-based rep or intensity multiplier is added.

## Verification

`bash scripts/verify_programming.sh` runs the real Swift compiler, materializer,
validator and progression engine on macOS, plus the server selector's pure rules.
Use `--beginner --bulk` for the beginner muscle-building profile. This is separate
from iOS UI and physical-device verification; it does not simulate either.

Verified on September 7, 2026: 780 compiler/materializer cases (26 program families,
2–6 days, three equipment configurations, and intermediate-cut / beginner-bulk
profiles), including block substitutions and all 12 weeks. Progression gates and
server selection constraints passed. Older client uniqueness rules have a separate
backward-compatibility test. These are deterministic checks, not 780 live AI calls.
Physical iPhone 12 verification on September 7, 2026: 45 targeted tests passed
(two opt-in live cases skipped in that run). A separate opt-in signed-in-device
test then called the deployed AI generator and passed full materialization and
validation in 69 seconds. Its backend job completed on the first attempt with 42
load estimates for selected exercises and alternatives. This real test did not
replace the user's active program or create a profile.

The updated app is installed. During verification, the phone's previous four
same-ID profile rows disappeared while plans, goals and weight records remained;
the physical screenshot showed date-of-birth onboarding. This matches the app's
Restart Setup behavior, but its cause was not established. The pre-update database
backup remains available; no profile was restored without user direction. Therefore
the old personal plan was not replaced with the new generated plan. The screenshot
verified the onboarding state, not the new weights UI. Test coverage verifies the
shared display/logger prescription; visual verification of that screen is pending
an active profile.

### Subsequent onboarding failure

The September 7, 21:57 UTC Consistency request (three days, Upper / Lower / Full)
failed server output validation after 82.9 seconds. The previous server recorded
only `invalid_output` and discarded the rejected response, so its exact failing
constraint cannot be established retrospectively. The new server records sanitized
constraint codes and retains rejected selections only on the user's protected job
record; failed results are never treated as completed plans.

The initial mitigation normalized optional alternatives and retried malformed AI
responses. It has now been replaced by a construction-safe decision contract:

- Swift still owns the whole-program split, slots, dose and progression.
- The server builds fixed slot and candidate keys from reviewed compatible catalog
  records. AI scores every allowed candidate for each slot, rather than copying
  session/slot IDs and manually satisfying relational constraints.
- Each candidate has one required, fixed weight field with its own bounds and
  equipment increment. Bodyweight has exactly zero external load. There is no
  free-form exercise-ID/weight join, and no synthesized missing primary estimate.
- A maximum-weight bipartite assignment selects the highest total AI fit while
  enforcing within-session uniqueness (whole-week uniqueness for legacy clients).
  Catalog feasibility is checked before calling AI. Narrow candidate pools cannot
  be stranded by a greedy earlier choice. Existing candidate order breaks ties.
- The server chooses up to three highest-ranked unused same-slot alternatives,
  attaches their already-required weights, and constructs the existing mobile
  response. The independent wire-contract validator still runs; no safety or
  movement constraint was relaxed. There is no second AI bookkeeping-repair call.

The schema uses fixed required properties and numeric bounds/increments supported
by [OpenAI Structured Outputs](https://developers.openai.com/api/docs/guides/structured-outputs).
It prevents structural mistakes in schema-conforming responses, not provider
outages, refusals or semantically poor AI judgments. Starting weights remain
unmeasured estimates, not guaranteed-safe strength predictions.

Regression coverage includes 600 schema-valid decision variants, 100 assignments
checked against exhaustive optimal solutions, full mocked HTTP/cache/error paths,
and 100 server-produced variants of the exact failed eight-week blueprint decoded
and materialized through production Swift. Every week, rotation, exact rep target
and starting weight is checked. A further 780 production Swift blueprints (all 26
families, 2–6 days, three equipment settings, beginner-bulk and intermediate-cut)
passed through the real server assembler and back into Swift. A 36-slot conflict
chain verifies that even extreme preference totals cannot override hard uniqueness
constraints. The backend passes Deno type-checking.

These tests do not call the live provider. A repeat of the exact phone request is
still unverified because the physical device was unavailable over USB; the older
successful live test above predates this internal contract.
The construction-safe backend has been deployed without changing the mobile wire
format, so an app reinstall is not required for this server-side fix.

### Physical-device replay — September 8, 2026

The previously failing saved Consistency request was replayed on the signed-in
physical iPhone 12 against the deployed backend. The opt-in test passed live
generation, Swift materialization and full program validation in 50.432 seconds.
A second test of the same request passed in 1.122 seconds using the saved result.
The original job now has status `completed`, no error category, and 56 starting
load estimates covering the primary exercises and alternatives. Its sessions are
Upper, Lower and Full Body, with five exercises each.

After reopening Recon normally, the phone's bounded onboarding diagnostic recorded
`stage = ready` at 2026-09-09T00:13:18Z for the exact original request hash. No
onboarding reset, profile restoration or automatic Start My Plan action was taken.
This supersedes the pending live-generation verification above; visual workout
screen verification and the user's final onboarding confirmation are separate.
Logs: `/tmp/recon-live-contract-replay.log` and
`/tmp/recon-live-contract-replay-2.log` (local verification artifacts).
