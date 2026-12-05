# Live sample plan audit

**Verdict: the core cutting program is reasonable, and prospective progression works. I would not yet call the complete planning experience up to standard.** The main remaining issues are missing prescribed rest, conservative unlogged starting loads that are not demonstrated to match ability, coarse shoulder specialization, and unfinished explanation/timeline presentation.

## What was actually tested

Fictional healthy adult, male, 30, 5′10″, 185 lb → 170 lb, intermediate and currently lifting; Monday/Tuesday/Thursday/Friday, 60 minutes, full gym and dumbbells, chest and shoulders prioritized. Requested block: 12 weeks. Activity inferred as moderate for the test; no additional conditioning sessions requested. The plan includes an 8,000-step daily target.

History condition: barbell bench 135 lb × 8, squat 185 lb × 8, dumbbell bench 45 lb per hand × 10, recorded 4–7 days before the sample start. To exercise the app’s display/calibration path, each historical entry was represented as three completed sets with two reps in reserve. The AI receives the production summary fields: exercise, load, reps and recency. The second condition removes the records and keeps reported intermediate experience.

Both final runs made real OpenAI calls with `gpt-5.6-sol` through the current production handler and schema. Authentication/job storage were isolated, and the bundled reviewed catalog supplied the records. This tests real inference, server assembly, Swift validation and final workout prescription; it is not a deployed-endpoint/authentication or physical-device test. No user account, active plan or database record was changed.

Both runs returned HTTP 200, passed server and Swift validation, and produced all 48 workouts. They took approximately 89 seconds with history and 73 seconds without it. This is one paired sample, not a statistical reliability study. Two initial fixture-development runs were excluded after inherited preview settings were corrected; only the `final-*` artifacts are assessed here.

## Nutrition and timeline

| Measure | Generated result |
|---|---:|
| Estimated maintenance | 2,798 kcal/day |
| Average target | 2,198 kcal/day |
| Training/rest days | 2,270 / 2,102 kcal |
| Protein / carbohydrate / fat | 168 / 244 / 61 g average |
| Estimated loss | 1.2 lb/week, about 0.65% of body weight |
| Estimated time to 170 lb | 13 weeks |

This is a reasonable starting prescription: a roughly 21% estimated deficit with 2.0 g/kg body-weight protein. The loss rate sits within the 0.5–1% weekly range discussed in the [contest-preparation review](https://pubmed.ncbi.nlm.nih.gov/24864135/); the protein target is consistent with the broader physique-athlete guidance in [this review](https://pubmed.ncbi.nlm.nih.gov/32148575/). Those sources are reference ranges, not a validation of this person’s maintenance estimate. Actual energy needs can differ.

The training/rest calorie average reconciles exactly. Macro-derived energy differs by at most 4 kcal because grams are rounded. **Presentation issue:** the requested workout block ends after 12 weeks, while the nutrition estimate says 13. At the modeled rate, week 12 ends around 170.6 lb. The app should explain the review/extension rather than imply the scale goal and block finish are the same date.

## Training structure

Upper/lower on Monday/Tuesday/Thursday/Friday gives each major movement region two weekly exposures and recovery between repeated sessions. Stable main lifts support comparison over time. This is consistent with [ACSM’s current emphasis on twice-weekly major-muscle training and individualization](https://acsm.org/resistance-training-guidelines-update-2026/). A four-day upper/lower arrangement is appropriate here; a full-body program is not inherently invalid solely because it has more than two days.

| Phase | Weeks | Working sets/week | Purpose |
|---|---|---:|---|
| Establish | 1 | 45 | More reps in reserve, establish working targets |
| Build | 2–6 | 47 | Consistent work and gradual projected loads |
| Recover | 7 | 24 | Lower set count and lighter weights |
| Intensify | 8–12 | 51 | Fewer reps, heavier working targets |

Week 2 has 10 direct chest sets, 4 direct shoulder-press sets plus pressing overlap, 8 combined row/pulldown sets and 8 quad sets. These are recoverable-looking doses for a cut, subject to actual performance and recovery. Chest emphasis is clear. Shoulder emphasis is mostly pressing: it does not offer dedicated lateral- or rear-delt work. That is a limitation of specialization, not proof that the shoulders receive no stimulus.

## Actual displayed progression

These targets pass through the same `TrainingProgressionEngine` used by the workout screen, not just the saved AI response. All weights below are total pounds. No future completed workouts were invented.

| Exercise / condition | Week 1 | Week 6 | Week 7 recovery | Week 12 |
|---|---|---|---|---|
| Bench, recent history | 3 × 10 @ 125 lb | 4 × 8 @ 140 lb | 3 × 9 @ 125 lb | 5 × 6 @ 145 lb |
| Bench, no logged history | 3 × 10 @ 85 lb | 4 × 8 @ 95 lb | 3 × 9 @ 85 lb | 5 × 6 @ 110 lb |
| Squat, recent history | 2 × 10 @ 170 lb | 2 × 8 @ 190 lb | 1 × 9 @ 165 lb | 3 × 6 @ 195 lb |
| Squat, no logged history | 2 × 10 @ 105 lb | 2 × 8 @ 110 lb | 1 × 9 @ 100 lb | 3 × 6 @ 120 lb |

**Pass:** the plan progresses before logging, uses known working loads when available, includes plateaus rather than forced weekly additions, and reduces the recovery-week workload. Compare weights together with reps: 145 × 6 is a different prescription from 125 × 10. The system is not simply adding five pounds every week. Performance-based adjustment is consistent with the [ACSM progression position stand](https://pubmed.ncbi.nlm.nih.gov/19204579/); the AI forecast rates themselves remain product assumptions, not validated individual growth predictions.

**Unresolved:** removing records lowers the opening bench target from 125 to 85 lb in this paired sample. The latter may be too easy for an intermediate lifter. The app’s conservative caps help explain that result. This confirms the existence of a forecast, but it does not establish that demographics and an experience label produce an appropriate individual starting load. Logging must remain optional; a better initial-load model and an easy adjustment to a planned target would improve this case.

## A representative training week

Week 2, with history. Dumbbell numbers are per hand unless stated otherwise. Most exercises target two reps in reserve.

| Day | Exercises and displayed targets |
|---|---|
| Monday — Upper Strength | Barbell Bench Press - Medium Grip: 4 × 8 @ 135 lb; T-Bar Row with Handle: 2 × 8 @ 85 lb; Machine Shoulder (Military) Press: 2 × 8 @ 55 lb; V-Bar Pulldown: 2 × 10 @ 80 lb; Barbell Curl: 2 × 12 @ 40 lb; Hammer Grip Incline DB Bench Press: 2 × 10 @ 35 lb per hand |
| Tuesday — Lower Strength | Barbell Squat: 2 × 8 @ 185 lb; Stiff-Legged Barbell Deadlift: 3 × 8 @ 120 lb; Dumbbell Lunges: 2 × 10 @ 25 lb per hand; Calf Press On The Leg Press Machine: 2 × 12 @ 50 lb; Cable Seated Crunch: 2 × 12 @ 35 lb |
| Thursday — Upper Volume | Hammer Grip Incline DB Bench Press: 2 × 10 @ 35 lb per hand; Dumbbell Incline Row: 2 × 10 @ 35 lb per hand; Smith Machine Overhead Shoulder Press: 2 × 8 @ 65 lb; Close-Grip Front Lat Pulldown: 2 × 10 @ 90 lb; Barbell Curl: 2 × 12 @ 40 lb; Barbell Bench Press - Medium Grip: 2 × 8 @ 135 lb |
| Friday — Lower Volume | Barbell Deadlift: 2 × 8 @ 140 lb; Leg Press: 2 × 10 @ 130 lb; Lying Leg Curls: 2 × 12 @ 40 lb; Dumbbell Lunges: 2 × 10 @ 25 lb per hand; Calf Press On The Leg Press Machine: 2 × 12 @ 50 lb |

## What prevents a full pass

1. **Rest is not prescribed per exercise or phase.** The workout UI exposes generic 60/90/120-second timer buttons. The plan should specify appropriate rest for heavy 5 × 6 compound work and assistance work. A timer alone is not a complete training instruction.
2. **Unlogged initial-load quality remains uncertain.** The large difference in the matched bench example deserves broader evaluation across genuinely new and experienced lifters. Do not equate a valid bounded estimate with a well-calibrated one.
3. **Shoulder specialization is coarse.** More pressing provides additional shoulder work, but a shoulder-focused option should be able to distribute that work across relevant movements rather than only increasing generic pressing credit.
4. **Both AI explanations are unfinished.** Each reaches exactly 500 characters and ends mid-sentence. Valid JSON is insufficient; generation needs a completeness check and concise rewriting.
5. **The 12-week block and 13-week nutrition estimate need one coherent explanation.** The discrepancy is small, but it should be visible and intentional.

No production programming changes were made as part of this audit. The findings above are the result, not a claim that the remaining issues have been fixed.

## Reproduction and complete outputs

- `scripts/audit_sample_plan.swift` builds the fictional profile, invokes production Swift planning/nutrition, and exports saved and rendered prescriptions.
- `scripts/audit_sample_plan.mjs --live <sample-directory>` performs the real model call through the production handler with isolated storage; it requires the already-configured API key.
- [With-history complete workout CSV](final-with-history/all-workouts.csv) and [without-history CSV](final-no-history/all-workouts.csv) contain every prescribed exercise for all 12 weeks.
- Both directories retain the exact blueprint, provider request/response, selected plan, all weekly prescriptions and sanitized run evidence. [Automated audit checks](checks.json) record the supplemental assertions.
