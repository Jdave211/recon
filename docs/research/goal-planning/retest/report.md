# Planning repair and end-to-end retest

Verified 10 September 2026. Planning policy 10; compiler `2026.09.10-complete-program-v9`.

The original sample exposed real programming defects. This retest fixed those defects, expanded the scenarios, inspected complete generated programs, and added regression checks for the additional failures it found. Passing these checks establishes coherent prescriptions and working software; it does not establish an individual's future strength or calorie needs with certainty.

**What changed**

- Every exercise now has prescribed rest: 90 seconds for isolation work, 120 seconds for moderate-rep compounds and 180 seconds for heavy compounds. Session estimates include these rests and a five-minute warm-up allowance; future bodyweight rep increases are fitted to the session budget too. The workout screen gives ramp-up-set guidance and exposes the prescribed timer.
- Shoulder priorities can add lateral raises and rear-delt work instead of repeatedly adding presses. Six existing catalog movements received explicit shoulder movement classifications. The cutting sample contains both lateral and rear-delt work while retaining its primary lifts.
- Unlogged intermediate lifters no longer inherit a novice starting-weight ceiling. Age alone does not override declared experience. Recent same-exercise sets inform starting targets; otherwise the AI estimates working loads and distinct, capped progression rates from the supplied context. These remain forecasts, updated by performance.
- Bodyweight progression no longer lowers reps simply because a weighted strength phase would use fewer reps. Unloaded exercises retain their opening rep baseline and advance repetitions; recovery phases remain lighter.
- Cutting timelines and calorie calculations now resolve to the same achievable duration. The 185-to-170 lb sample resolves a requested 12 weeks to 13 weeks under the deficit limit, without further drift when rebuilt. Muscle-building and strength goals use training review dates instead of invented scale-weight deadlines.
- Exercise explanations now finish complete sentences. Selection reasons are instructed to describe exercise fit without quoting prescriptions that change between phases.
- Equipment compatibility includes actual prerequisites. Dumbbell setup means dumbbells and an adjustable bench. Bodyweight setup explicitly includes a pull-up/row bar, bands, a bench and floor space. Undeclared straps, balls, kettlebells and gym attachments are excluded. Limited equipment also changes movement slots: dumbbell-only vertical pulls become rows, and unavailable hamstring curls use floor bridges with reduced hamstring credit.
- Catalog corrections revoke calf-machine shoulder shrugs, reverse calf raises, balancing on a rolling dumbbell and scapular pull-ups as planned strength movements. Band calf raises are available to the band setup. Calf instructions permit a stable floor-based alternative when a calf block is unavailable.
- The novice bodyweight retest caught an explanation/selection mismatch: the AI described assistance but the assembler selected an unassisted chin-up. A deterministic compatibility rule now excludes demanding unassisted variations for an unproven novice; recorded experience can support them. Redundant limited-equipment hinge and elbow-flexion slots were removed rather than requiring duplicate exercises.

The physical-device check found an additional persistence bug: queued uploads could activate a replacement before deactivating its predecessor, violating the database one-active-plan constraint. Upload ordering now sends the inactive predecessor first while retaining parent/child dependencies. A regression test models the uniqueness constraint during that sequence. The subsequent cloud read-back check on the iOS 18.3.1 phone required explicit support for PostgreSQL fractional timestamps; the decoder now accepts both whole-second and fractional ISO 8601 values across OS versions.

**Five final sample programs**

| Sample | Profile and setup | Split | Weeks | Average kcal / protein | Longest estimated session / budget |
|---|---|---|---:|---:|---:|
| Cutting, with history | Man, 30, 185→170 lb, intermediate, 4 days, full gym; bench 135×8 and squat 185×8 recorded | Upper/lower | 13 | 2,221 / 168 g | 47 / 60 min |
| Cutting, no history | Same profile, currently lifting, no logged sets | Upper/lower | 13 | 2,221 / 168 g | 47 / 60 min |
| Controlled bulk | Man, 24, 150→156 lb, novice, 3 days, dumbbells and adjustable bench | Full body | 12 | 2,555 / 129 g | 30 / 45 min |
| Muscle building | Woman, 35, 140 lb, novice, 3 days, declared bodyweight setup, glute/shoulder focus | Upper/lower/full | 12 | 1,935 / 121 g | 29 / 30 min |
| Strength | Man, 67, 175 lb, advanced, 2 days, full gym | Full body | 12 | 2,166 / 151 g | 59 / 60 min |

The no-history cutting sample bench forecast moves from 115 lb × 10 in week 1 to 120 × 8 in week 2 and 135 × 6 in week 12. With history, the corresponding targets are 125 × 10, 135 × 8 and 140 × 6. The difference reflects the available evidence, and the changed rep targets are part of the load calculation. Neither series means a mandatory weekly increase.

The novice bodyweight sample now opens with incline push-ups, adjustable rows and band-assisted pull-ups. Its stable incline push-up progresses from 2×10 in the opening weeks to 3×11 and then 3×12. No external weight is invented. Short-session novices start with modest recoverable volume; those plans are not presented as advanced hypertrophy specialization.

**Verification**

All five samples used real OpenAI responses through the production handler and then the production Swift validator, materializer and displayed progression engine. Authentication and job storage were isolated for the fictional samples. Their prompts, structured responses, selections, program blocks and every displayed week are saved under `final/`. Earlier failed samples are retained as historical evidence and are not counted as final passes.

The independent audit checked **1,016 exercise prescriptions** across the five final programs: session count, exercise uniqueness, catalog eligibility, primary and substitute equipment, nonnegative and bodyweight loads, complete explanations, changing prescriptions, rest, estimated session budgets, matching nutrition/training duration, macro energy consistency, training/rest-day calorie averages and correct deficit/surplus/maintenance direction. See [machine-readable results](final/audit-results.json).

The full iOS test suite passed **199 tests**; the subsequent persistence run passed, including the new sync-order and timestamp regressions (**201 distinct tests** across these runs). The regression matrix covers 26 recipes × five weekly frequencies × three equipment setups: **390 configurations**. Both the standard matrix and the additional never-trained beginner/30-minute matrix passed. The final constrained matrix also assembles all 390 plans using production server code and decodes/materializes them in production Swift. Server checks cover 600 schema-valid decision variants, 100 assignment comparisons and real handler control flow, including cache, rate-limit and diagnostic paths. Native tests verify logged progression, failure handling, recovery and the unloaded rep baseline.

**Evidence and limits**

The programming criteria follow the wider [goal research](../report.md). ACSM's 2026 evidence synthesis supports individualizing frequency, volume and load, training major muscle groups repeatedly, and using bands/bodyweight where appropriate. It also supports three-day full-body training as a valid choice; a split is not inherently superior merely because someone trains more than twice weekly. [ACSM guidance](https://acsm.org/resistance-training-guidelines-update-2026/)

Longer rests can preserve performance in demanding compound training; the implemented 90/120/180-second policy is an engineering default, not a claim that one duration is optimal for everyone. [Resistance-training rest trial](https://pubmed.ncbi.nlm.nih.gov/26605807/)

The cutting example's approximately 1.15 lb/week target is about 0.62% of starting body weight per week, within the gradual weight-loss range discussed in physique nutrition literature. Food logs and observed weight trends are still needed to calibrate estimated maintenance. [Nutrition review](https://pubmed.ncbi.nlm.nih.gov/24864135/)

Body size and age do not reveal an individual's actual strength. AI forecast bounds are product rules, not a clinically validated strength prediction model. Session minutes are estimates and cannot account for equipment queues or unusually long warm-ups. The five live samples and configuration matrix provide strong regression evidence, not proof of perfect outcomes for every person.

The final update is installed on the connected iPhone 12. Its rebuilt eight-week, two-day Full Body plan is active under policy 10 both locally and in Supabase. Previous plans are inactive, the sync queue is empty, a complete cloud read-back has succeeded on iOS 18.3.1, and the cloud block payload retains rest prescriptions and progression forecasts. See [device verification](device-verification.json).
