# Context-aware exercise substitutions

Implemented September 14, 2026.

## Decision

Enrich reusable exercise metadata, then select alternatives in the context of the scheduled exercise and the other exercises that day. Do not maintain hand-written alternative lists per workout, use embeddings, or accept muscle overlap as sufficient proof of equivalence.

The visible Swap action opens Gym / Dumbbells / Bodyweight options. A user-selected equipment category applies to that swap; it does not rewrite onboarding equipment. Bodyweight means no apparatus. Dumbbells allows an additional bench and says so in the UI.

## Selection contract

- Candidates must be plan-approved, illustrated, compatible with experience, and share the source movement pattern, substitution role, and primary-muscle intent.
- A compound source cannot become an isolation movement. A press cannot become a fly even where the source catalog labels a fly as compound. Biceps and triceps stay distinct.
- Heavy prescriptions of six reps or fewer cannot silently become unloaded bodyweight work with the same dose.
- Bodyweight options cannot increase the catalog difficulty relative to the original exercise.
- Exclude exercises already occupying another slot in the session.
- Compatible candidates rank by primary-muscle overlap (50), matching exercise family (25), mechanic (10), difficulty (5), and existing catalog quality (10). These are transparent product heuristics, not scientifically validated equivalence scores.
- Preserve sets, rep target, rest and effort target. Reset foreign working weights and progression forecasts. Prefer an existing estimate for the replacement from the current program; otherwise use a labelled conservative estimate at half the existing starting-load guardrail, rounded to the implement increment. Actual recorded history for the replacement is applied by the existing progression engine.

## Persistence and safety

Day-specific selections are stored in SwiftData by profile, prescription, date and original exercise. They survive reopening; changing a selection replaces the same record, and Restore removes it. No workout completion, session or set is invented by swapping. Past days, completed exercises and exercises with logged sets cannot be changed. The recorder enforces these restrictions as well as the UI.

These new day-specific selections are **device-local**, explicitly labelled in the picker. They are removed during account/plan reset. Cross-device synchronization requires a dedicated normalized row/table and is not implemented here. Existing global preference records remain readable; their application now uses the same movement/dose constraints and duplicate checks instead of a disconnected whitelist.

## Catalog fill and coverage

`node scripts/enrich_substitution_roles.mjs --write` mechanically fills only `substitutionRole`. It does not promote review status or change eligibility. Run `--check` to detect stale/missing roles; the programming verification script does this automatically.

All 873 catalog entries were processed. 511 have enough movement classification to receive a role; all 469 plan-approved entries have a role. The rest remain null rather than receiving guessed equivalence.

`bash scripts/verify_programming.sh --swap-audit` uses the production engine, not a duplicate JavaScript matcher. September 14 coverage for an intermediate user, three sets of eight, with an otherwise empty session:

| Category | At least one alternative | No compatible alternative |
| --- | ---: | ---: |
| Gym | 450 | 16 |
| Dumbbells | 396 | 70 |
| No-equipment bodyweight | 203 | 263 |

The denominator is 466 dynamic plan-approved exercises; three static exercises are excluded from the rep-based audit. Real session exclusions and different rep targets can reduce these counts. Full gap IDs are in `research/exercise-substitution-coverage.json`. Gaps are intentional until an appropriate alternative is supported; do not force-fill them with a different training role.

## Verification

55 targeted ExerciseCatalogService, Persistence and WorkoutPlanner tests passed on a physical iPhone 12. Includes full-catalog candidate checks, press/fly separation, apparatus filtering, preservation of dose, weight reset, duplicate prevention, persisted day/profile isolation, repeated swapping, restoration, and protection of logged sets. Native macOS coverage audit also passed; no simulator was used.

## Next increment

One exercise to several exercises should be a separate “Adapt this workout” operation with a preview of the rebuilt session. It must reallocate total sets/time, maintain important movements, avoid duplicate work and preserve completed work. It is not implemented as an unrestricted multi-select swap. Likewise, no-equipment alternatives to heavy anchors require an explicit change in training intent/dose, not a purported equal replacement.

## Evidence informing the design

- [ACSM 2026 resistance-training guidance](https://acsm.org/resistance-training-guidelines-update-2026/): equipment type alone does not consistently determine outcomes for the average healthy adult; load, volume, goals and adherence still matter.
- [NSCA exercise-selection guidance](https://www.nsca.com/education/articles/ptq/sport-specific-training/): selection should reflect movement demands and intended adaptations.

These sources inform the direction. The matching weights, conservative load estimates and catalog classifications above remain product policies requiring ongoing review.
