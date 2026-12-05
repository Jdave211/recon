# Personalized progression before logging

Implemented September 10, 2026. This extends the research in `report.md` and `frequency-and-progression.md`.

The plan now contains prospective working-weight targets from its first generation. Logging calibrates them; it is not required to create the trajectory.

## Evidence and limits

The [ACSM progression position stand](https://pubmed.ncbi.nlm.nih.gov/19204579/) recommends increasing load when performance exceeds the rep target. It supports adapting training to ability, goals and training status. It does **not** establish a demographic formula that predicts each person's future loads.

A [study of response heterogeneity across ages and sexes](https://pubmed.ncbi.nlm.nih.gov/26767377/) found substantial individual variation after a standardized resistance-training program. This supports treating predicted improvement as a revisable planning assumption. Age or body size should not be treated as proof of ability or a ceiling on potential.

The [2026 ACSM update](https://acsm.org/resistance-training-guidelines-update-2026/) supports individualized resistance training and progressive challenge. The percentage bounds below are conservative product decisions, not published or clinically validated individual prediction equations.

## Implemented contract

- Context includes age, body weight, height, experience, reported lifting recency during onboarding, actual training schedule, goal and program dose. Available completed lifting history is summarized by exercise with recent load, reps and days since the session. No history is invented when absent.
- AI estimates an opening load and chooses three bounded fields for each exercise and alternative: growth per practice exposure (0–3%), total forecast growth ceiling (0–40%), and initial adaptation practices (1–4). Rates can differ by exercise. Zero is allowed for maintenance; absent logs alone are not a reason to freeze every lift.
- Both server and Swift reject missing, duplicate, nonfinite and out-of-range forecast data for new requests. Older client requests remain compatible. Program policy 9 and a new request hash trigger rebuilding existing plans.
- The compiler counts scheduled movement practice, excludes recovery weeks from growth, accounts for changed rep demands, rounds to equipment increments and applies a lighter recovery load. It keeps the starting estimates immutable in persisted blocks and resolves projections when a week is selected.
- Bodyweight movements progress through bounded rep targets, with no invented external weight.
- Completed same-exercise lifting overrides the opening estimate. Distant future targets project from observed working loads; a failed prescription blocks projected escalation. Immediate recommendations retain the existing performance and effort checks.
- The UI calls these weights “planned” and describes them as adjustable targets. They are not presented as measured capability.

## Practical interpretation

A lower starting load may repeat for several weeks until the forecast reaches the next available equipment increment. A movement may progress faster than another; rep changes or a recovery phase can lower a week's weight. A forecast is therefore not a fixed addition of five pounds each week.

No new user logging prerequisite, database schema, credential or external subscription is introduced.

## Verification

- iOS suite: 193 passed, 0 failed; 2 signed-in live-device tests skipped.
- Server: required forecast coverage, invalid numeric bounds, stale cache rejection, 600 schema-valid selection variants and 100 assignment comparisons passed.
- New behavioral tests cover progression before logging, week-one baseline stability, serialization, history recalibration, failed-lift behavior and forecast ceilings.
- All 390 compiler configurations passed, plus 390 server-to-Swift round trips and 100 legacy wire fixtures.
- Signed iOS device build succeeded. Updated `plan-build` deployed to the linked Supabase project.
- Physical installation was attempted and failed because CoreDevice could not find the iPhone (error 1011). Signed-in generation and replacement of the current phone plan remain pending reconnection.
