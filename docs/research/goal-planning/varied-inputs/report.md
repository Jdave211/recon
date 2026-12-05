# Varied-input plan evaluation

Six supported scenarios passed after two repairs. These are new fictional profiles, generated using real AI responses and then checked through the production compiler, validator and displayed progression engine. The final audit covers **1,651 exercise prescriptions** across every week, primary and substitute equipment, exact reps, loads, rest, session budgets, calorie cycling, macros and matching review dates.

| Sample | Main inputs | Resulting structure | Review | kcal / protein | Longest session / limit |
|---|---|---|---:|---:|---:|
| Returning cut | Woman, 42, 64 in, 165→150 lb; beginner; dumbbells; 2×30 min | Full body twice weekly | 16 weeks | 1,447 / 144 g | 30 / 30 min |
| Experienced cut | Man, 39, 71 in, 210→190 lb; advanced; gym; 5×45 min; chest/shoulders | Push/pull/legs plus upper/lower | 17 weeks | 2,340 / 179 g | 38 / 45 min |
| Controlled bulk | Man, 28, 72 in, 165→175 lb; intermediate; gym; 5×45 min; chest/arms | Push/pull/legs plus upper/lower | 18 weeks | 3,000 / 142 g | 45 / 45 min |
| Muscle gain, two days | Woman, 48, 66 in, 145 lb; intermediate; dumbbells; back/glutes; 2×45 min | Full body twice weekly | 12 weeks selected | 1,903 / 125 g | 45 / 45 min |
| Muscle gain, four days | Same person and goal; 4×45 min | Upper/lower | 12 weeks selected | 2,131 / 125 g | 45 / 45 min |
| Strength with history | Man, 34, 73 in, 205 lb; advanced; gym; 5×60 min; recent bench 205×5, squat 275×5, deadlift 335×5 | Push/pull/legs plus upper/lower | 12 weeks | 3,318 / 177 g | 45 / 60 min |

**Assessment:** these are coherent initial programs for the supported inputs. They change workout structure, recoverable volume, nutrition and progression to match the goal and schedule. The cutting routines carry less work than the bulk; the returning lifter receives a conservative opening phase; the strength sample uses logged working sets and three-minute rests for heavy compounds. A session limit is a ceiling, so a 60-minute allowance need not be filled on every day.

The paired muscle-building case is useful: two days produce approximately 8 back and 12 glute set-equivalents per base week, while four days permit approximately 12 and 16. These include fractional compound credit. The four-day case also uses the activity level inferred by onboarding for four 45-minute sessions, raising calories from 1,903 to 2,131. The earlier controlled run with activity held fixed is retained under `muscle-four-days/`; the phone shows the final onboarding-aligned run in `muscle-four-days-inferred/`.

The selected review is 12 weeks in both previews. The actual onboarding recommendation responds to frequency: 14 weeks at two days and 10 at four for this program. Existing production tests verify frequency-sensitive timelines and activity inference. These are review suggestions, not promises that four days produce twice the muscle growth.

The strength sample's bench target changes from **190 lb × 7** in week 1 to **205 × 5** in week 4 and **210 × 3** in weeks 8–12. Holding the final target is sensible for an advanced lifter; growth is not forced every week. AI forecasts remain uncertain starting targets and are refined by completed sets.

**Repairs discovered by this run**

1. A later four-day session reached 46 minutes against a 45-minute limit. The materializer still allowed five extra minutes after bodyweight progression. It now fits the actual limit, reducing supporting sets when needed. A regression checks every week of all bundled sample plans.
2. The 210→190 lb cut could resolve to 17 weeks and then drift to 18 when recalculated. Rounding a 588.24 kcal deficit down to 588 caused the duration to cross an integer-week boundary. Energy deltas now round away from zero by at most one calorie before the existing safety limits are applied. The corrected live sample stays at 17 weeks and 2,340 kcal. A regression checks this exact case.

**Boundary finding:** a six-day strength input produced three days. Onboarding currently offers two to five days, and the planner treats six/seven-day sets as legacy availability. That run is a failed match to the requested six-day frequency, is retained in `strength-six-days/`, and is excluded from the six passing previews. Six-day support would require distinguishing an explicit schedule from legacy availability; this evaluation does not claim it works.

The evaluation criteria follow [ACSM's 2026 guidance](https://acsm.org/resistance-training-guidelines-update-2026/): individualize load and volume, train major muscle groups repeatedly, and prioritize consistent participation. Full-body and split routines can both be appropriate. This is a software and programming audit of individual generations, not a clinical validation of the AI's ability to predict a person's future strength or energy expenditure.

The phone gallery presents these fictional plans read-only. Pick a sample, change the week and training day, switch average/training/rest calories, and inspect progression. **Done** returns to the user's own active plan. Inputs, provider requests/responses, selections, full blocks and rendered weeks are retained alongside [audit results](audit-results.json).
