# Recon evidence-backed plan catalog

Last reviewed: 2026-08-31

## Implementation status

- **Implemented program engines:** Lifting Foundations, Lean Strength, Controlled Bulk, Balanced Muscle/Muscle Builder, Strength Builder, Return to Lifting, Body Recomposition, and Consistency.
- **Implemented delivery inputs:** equipment, session length, training days, weekday availability, training recency/frequency, and muscle-focus volume bias.
- **Specified, not yet distinct engines:** the remaining named plans below. They must not be presented as fully implemented until they have their own slot structure, progression behavior, eligibility rules, duration bounds, and tests.

## Catalog philosophy

Recon should not put 26 choices on the goal screen. The onboarding asks for the user's actual objective; the recommendation system then combines that answer with current training status, available days, session time, equipment, muscle focus, age, and concurrent sport.

The catalog below contains 26 genuinely different coaching offers. A 2-day and 4-day version of the same plan are schedule variants, not fake additional plans. Likewise, “return to lifting” remains a recommendation triggered by training history, not a goal option.

Every plan supports the onboarding's 2, 3, 4, or 5 lifting days unless a narrower range is explicitly stated. The program builder chooses one of the validated schedule structures and adjusts exercise count and volume rather than stretching a 3-day routine across five days.

## Recommendation model

### Inputs

1. Primary goal
2. Current lifting frequency and training age
3. Time since last consistent lifting
4. Available lifting days: 2, 3, 4, or 5
5. Typical session time: 30, 45, 60, or 75+ minutes
6. Equipment access
7. Selected muscle priorities
8. Cardio, running, or sport schedule
9. Age band and youth/older-adult guardrails
10. Exercise dislikes, constraints, and movement-altering pain

### Ranking logic

- Goal fit: 35%
- Training status and recency: 20%
- Equipment fit: 15%
- Days and session-time fit: 15%
- Muscle focus: 10%
- Age and concurrent-sport context: 5%

Hard constraints override the score. Ages 16–17 receive the restricted Foundation pathway. A user with only dumbbells cannot receive a barbell-skill plan. Movement-altering pain does not produce a “rehab plan”; it produces a stop/substitute/professional-care pathway.

The recommendation screen should show one primary recommendation and two credible alternatives, each with a one-sentence reason. “View all plans” exposes the catalog.

## A. Body-composition and muscle plans

### 1. Lean Strength

- **For:** users cutting fat who want to preserve or improve important lifts.
- **Prescription:** 6–9 effective weekly sets per major muscle; priority lifts 3–6 reps at 2–3 RIR; accessories 8–15 reps at 2–3 RIR.
- **Coach behavior:** maintain intensity, remove expendable accessory volume first, celebrate maintained performance during weight loss.
- **Duration:** 8–12 week review cycle; heuristic, aligned to the user's cut rather than a forced finish date.
- **Not for:** aggressive crash dieting or medically managed weight loss without professional oversight.
- **Cover vibe:** lean athlete under load, dark editorial contrast, visible movement and intent, restrained red detail; capable rather than shredded-stage imagery.

### 2. Controlled Bulk

- **For:** users intentionally gaining weight and muscle without turning every set into a maximal effort.
- **Prescription:** begin around 8–10 effective sets and earn 10–14 for priority muscles; compounds 5–10 reps, accessories 8–20, mostly 1–3 RIR.
- **Coach behavior:** reps before load, load before more sets, slow volume escalation, no “dirty bulk” promise.
- **Duration:** 10–16 week review cycle.
- **Cover vibe:** strong athlete with barbell or heavy dumbbells, warm dramatic light, dense physicality, no extreme bodybuilding-stage look.

### 3. Body Recomposition

- **For:** users aiming to gain strength/muscle while fat or scale weight changes slowly.
- **Prescription:** 8–10 effective weekly sets, mixed 4–8 and 8–15 rep work, 1–3 RIR.
- **Coach behavior:** track training performance, measurements, and trend data; explain that simultaneous changes are usually gradual.
- **Duration:** 12-week minimum review cycle because short-term scale noise is misleading.
- **Cover vibe:** athletic mixed-modality strength session, clean modern gym, movement over posing, no before/after composition cliché.

### 4. Balanced Muscle

- **For:** general hypertrophy without a single dominant body-part goal.
- **Prescription:** 8–12 effective sets per major muscle, broad 6–15 rep base, stable compounds plus targeted accessories.
- **Coach behavior:** balanced coverage, full comfortable ROM, conservative exercise rotation.
- **Duration:** 8–12 weeks per block.
- **Cover vibe:** controlled cable or free-weight repetition, three-quarter crop, sculpted directional light, technical and deliberate.

### 5. Powerbuilding

- **For:** intermediate lifters who want barbell strength and visible muscular development.
- **Prescription:** priority barbell lift at 3–6 reps, back-off work at 5–8, accessories at 8–15; 7–12 effective sets depending on muscle and schedule.
- **Coach behavior:** strength practice comes first; hypertrophy volume cannot compromise repeatable barbell performance.
- **Duration:** 10–12 weeks.
- **Cover vibe:** barbell rack with athletic, muscular lifter; chalk and red plates; polished grit rather than competition cosplay.

### 6. High-Volume Hypertrophy

- **For:** experienced, adherent lifters who have already tolerated moderate volume and want a growth-focused block.
- **Prescription:** non-priority muscles near 8–10 sets, selected muscles progressing toward 12–16 effective weekly sets; mostly 1–3 RIR.
- **Coach behavior:** volume is earned; reduce it if performance, sleep, or adherence deteriorates.
- **Duration:** 6–10 weeks before review.
- **Not for:** beginners, returners, users cutting aggressively, or anyone selecting two short sessions.
- **Cover vibe:** serious bodybuilding training in a premium gym, controlled hard set, close detail, no cartoonish mass or oil/posing-stage treatment.

## B. Strength and lift-skill plans

### 7. Strength Builder

- **For:** users who want broadly stronger squat, hinge, press, and pull patterns.
- **Prescription:** priority work 3–6 reps at 2–3 RIR, back-offs 5–8, supporting muscle work 8–15.
- **Coach behavior:** novice double progression; trained users receive heavy/moderate undulation.
- **Duration:** 8–12 weeks.
- **Cover vibe:** focused lifter in rack or platform space, dark contrast, load visibly matters, confident rather than aggressive.

### 8. Squat Builder

- **For:** intermediate lifters who choose squat strength as a concrete outcome.
- **Prescription:** two squat-pattern exposures weekly—one heavier, one technical/volume—plus posterior chain, unilateral work, and trunk strength.
- **Coach behavior:** specificity without forcing one squat variation; equipment and anatomy can select high-bar, low-bar, front, hack, or safety-bar emphasis.
- **Duration:** 8–10 weeks.
- **Cover vibe:** bottom or ascent of a technically strong squat, side three-quarter angle, rack architecture, red plate accent.

### 9. Bench Builder

- **For:** intermediate lifters targeting horizontal-press strength.
- **Prescription:** two to three press exposures distributed across the week; one heavier bench-specific exposure plus volume and shoulder/triceps support.
- **Coach behavior:** manage elbow/shoulder fatigue, vary grip or implement only with purpose.
- **Duration:** 8–10 weeks.
- **Cover vibe:** tight bench setup from low side angle, clean bar path, spotter/rack context, high-contrast editorial.

### 10. Deadlift Builder

- **For:** intermediate lifters targeting hinge/deadlift strength.
- **Prescription:** one primary deadlift exposure, one lower-fatigue hinge/technique exposure, upper-back, hamstring, glute, and trunk support.
- **Coach behavior:** do not create two maximal-fatigue deadlift days; manage total lower-body stress.
- **Duration:** 8–10 weeks.
- **Cover vibe:** bar breaking from floor with chalk and plate detail, wide grounded composition, intense but technically controlled.

### 11. Pull-Up Project

- **For:** users pursuing a first strict pull-up or more clean repetitions.
- **Prescription:** two to three weekly vertical-pull practices using assisted, eccentric, full-rep, and lat/upper-back strength at an appropriate level.
- **Coach behavior:** progress assistance, range, and reps before adding external load; maintain pressing and lower-body balance.
- **Duration:** 6–10 weeks.
- **Cover vibe:** real pull-up in a bright industrial gym, visible full-body tension, aspirational but attainable.

## C. Foundation, return, and consistency plans

### 12. Lifting Foundations

- **For:** true beginners and users with little structured resistance-training experience.
- **Prescription:** 1–2 work sets, mostly 6–12 reps at 3–4 RIR, stable movement-pattern curriculum, usually 2–3 full-body days.
- **Coach behavior:** teach squat, hinge, push, pull, carry, and bracing through scalable variations; no 1RM testing or failure.
- **Duration:** 6–8 weeks, then graduate by goal.
- **Cover vibe:** approachable first-session confidence, uncluttered modern gym, coach-like clarity, moderate weights, no intimidation.

### 13. Return to Lifting

- **For:** previously trained users who have not lifted consistently for at least several weeks.
- **Prescription:** weeks 1–2 use 1–2 sets at 3–4 RIR; volume returns before high effort; old loads are reference only.
- **Coach behavior:** establish current baseline, manage soreness, graduate into the user's goal plan.
- **Duration:** 4–6 weeks.
- **Important:** recommendation triggered by recency, not shown as an onboarding goal.
- **Cover vibe:** candid, positive gym return with moderate dumbbells or machines, human and achievable, not a dramatic comeback montage.

### 14. Consistency

- **For:** users whose biggest constraint is keeping a repeatable habit.
- **Prescription:** 2–3 stable full-body sessions, 6–8 effective sets per major muscle, mostly 6–12 reps at 3 RIR.
- **Coach behavior:** if completion falls below 60%, shorten the plan before changing exercises; no volume debt after missed sessions.
- **Duration:** rolling 8-week check-ins rather than a dramatic endpoint.
- **Cover vibe:** relatable everyday lifter with headphones/water bottle in natural daylight; the emotion is “I showed up.”

### 15. Express 30

- **For:** users with a reliable 25–35 minute window.
- **Prescription:** 4–6 movements, non-competing supersets, multi-joint emphasis, 4–8 effective weekly sets per muscle.
- **Coach behavior:** preserve meaningful rest for the priority lift, cut setup time and redundancy rather than quality.
- **Duration:** rolling 8-week blocks.
- **Cover vibe:** compact, kinetic urban-gym session, watch/timer detail, purposeful transitions, never frantic bootcamp imagery.

### 16. Weekend Strength

- **For:** users who can only guarantee two weekly sessions, often close together.
- **Prescription:** two full-body sessions with alternating emphasis; balanced weekly coverage and managed overlap if days are consecutive.
- **Coach behavior:** make two days complete and credible, not an apology for missing five.
- **Duration:** rolling 8–12 week blocks.
- **Cover vibe:** daylight weekend gym, spacious scene, duffel and barbell, calm commitment rather than high-performance theatre.

## D. Equipment-led plans

### 17. Dumbbell Only

- **For:** home or gym users with adjustable/fixed dumbbells and a bench or floor.
- **Prescription:** unilateral and bilateral patterns, rep progression, ROM and set progression when load jumps are coarse.
- **Coach behavior:** use higher reps and single-limb work intelligently; never call dumbbells inferior.
- **Duration:** 8–12 weeks.
- **Cover vibe:** premium home or small studio setup, one athlete, dumbbells clearly visible, warm natural light and minimal clutter.

### 18. Home Strength

- **For:** users with bodyweight, bands, and limited load.
- **Prescription:** leverage, unilateral progressions, bands, tempo used sparingly, and near-failure stable movements where safe.
- **Coach behavior:** progress mechanical difficulty and reps before novelty; clearly state when equipment limits a strength-specific outcome.
- **Duration:** 8–10 weeks.
- **Cover vibe:** real apartment/garage training with clean daylight, bands and mat, athletic rather than influencer-lifestyle staging.

### 19. Machine Confidence

- **For:** beginners, returners, or anyone preferring stable machine/cable training.
- **Prescription:** full-body or upper/lower machine patterns with simple setup cues and measurable stack progression.
- **Coach behavior:** use stability to teach effort and consistency; free weights are optional, not graduation requirements.
- **Duration:** 6–10 weeks.
- **Cover vibe:** bright premium machine floor, calm focused athlete, clean lines and visible selector stack, welcoming rather than clinical.

### 20. Travel Strength

- **For:** users with changing hotel gyms or weeks away from normal equipment.
- **Prescription:** substitution-first templates for dumbbells, cables, bands, and bodyweight; minimum effective dose.
- **Coach behavior:** maintain strength habits and movement exposure; never promise uninterrupted peak progress with unpredictable equipment.
- **Duration:** 2–6 weeks or used as a temporary mode inside another plan.
- **Cover vibe:** refined hotel gym or compact travel setup, duffel/luggage cue, early-morning light, composed and resourceful.

## E. Muscle-focus plans

### 21. Lower Body & Glutes

- **For:** users selecting glutes, quads, and/or hamstrings as their primary visual or performance focus.
- **Prescription:** priority lower work appears first; combines squat/knee-extension and hip-extension patterns plus unilateral work; upper body stays at maintenance-to-moderate volume.
- **Coach behavior:** exercise mix reflects the selected focus; no claim that one “magic” glute movement is universally best.
- **Duration:** 8–12 weeks.
- **Cover vibe:** powerful lower-body movement—split squat, hip thrust, or squat—athletic composition, strong legs in action, no sexualized crop.

### 22. Upper Body Builder

- **For:** users prioritizing chest, back, shoulders, and arms while maintaining lower-body strength.
- **Prescription:** 10–14 effective sets for selected upper regions, 4–8 maintenance-to-moderate lower sets.
- **Coach behavior:** balanced pressing and pulling, shoulder fatigue management, priority muscles early.
- **Duration:** 8–12 weeks.
- **Cover vibe:** strong upper-body cable or dumbbell movement, three-quarter torso, premium directional light, proportion and control.

### 23. Back & Width

- **For:** users prioritizing lats, upper back, rear delts, and pulling strength.
- **Prescription:** vertical and horizontal pulls, lengthened/stable lat work, rear-delt/scapular work, optional pull-up track.
- **Coach behavior:** use grips and implements to improve fit, not to invent anatomical “confusion.”
- **Duration:** 8–10 weeks.
- **Cover vibe:** back-focused row or pulldown from rear three-quarter angle, strong silhouette, cable/plate detail, deep charcoal with red accent.

### 24. Chest, Shoulders & Arms

- **For:** users explicitly prioritizing pressing musculature and arms.
- **Prescription:** presses plus direct deltoid, biceps, and triceps work; pulling remains sufficient for balance; volume distributed to protect elbows and shoulders.
- **Coach behavior:** no endless junk sets; use stable isolation work for close-to-failure effort.
- **Duration:** 8–10 weeks.
- **Cover vibe:** controlled incline press or cable lateral raise, sharp upper-body framing, confident editorial gym portrait without mirror-selfie energy.

## F. Performance and longevity plans

### 25. Athletic Strength & Power

- **For:** experienced users whose priority is force, jump/sprint support, and explosive intent rather than maximum muscle size.
- **Prescription:** low-fatigue jumps/throws where appropriate, heavy strength work, fast-intent moderate loads, unilateral and trunk work.
- **Coach behavior:** quality ends the set; avoid fatigue-chasing circuits; coordinate with sport days.
- **Duration:** 8–10 weeks.
- **Not for:** unsupervised novices performing Olympic-lift variations.
- **Cover vibe:** athlete driving a sled, jumping, or moving a bar fast; wide dynamic frame, performance facility, crisp motion and red marker detail.

### 26. Strong for Life

- **For:** generally healthy older adults or any user prioritizing long-term function, confidence, and resilience.
- **Prescription:** 2–3 full-body days, stable machine/free-weight choices, 2–3 sets, moderate reps, carries/balance, and optional fast-intent concentric work after competency.
- **Coach behavior:** progressive and ambitious without infantilizing; account for recovery and medical context; no age-based tiny-weight ceiling.
- **Duration:** rolling 12-week blocks.
- **Cover vibe:** genuinely strong older adult training with purpose in a contemporary gym, natural expression, upright confident posture, never medical-stock-photo energy.

## Plans intentionally excluded from the general catalog

- **Pregnancy and postpartum:** requires obstetric context, stage-specific contraindications, pelvic-health considerations, and clinical governance.
- **Injury rehabilitation or “pain cure” plans:** requires assessment and diagnosis outside Recon's general-fitness scope.
- **Cardiac, cancer, neurologic, post-operative, osteoporosis-treatment, or eating-disorder plans:** requires condition-specific qualified oversight.
- **Olympic weightlifting, strongman, or competition peaking:** higher technical and context demands; can be a future coached product, not an unsupervised generic preset.
- **Gendered “women's toning” or “men's mass” plans:** the evidence does not justify sex stereotypes as programming logic.

## Dynamic recommendation examples

### Example 1

Goal: cut; lifting consistently; 4 days; 60 minutes; full gym; chest focus.

- Primary: Lean Strength — 4-day upper/lower with chest priority.
- Alternative: Body Recomposition — if weight-loss pace is intentionally slow.
- Alternative: Powerbuilding — if strength is more important than maximizing the deficit.

### Example 2

Goal: build muscle; last consistent lifting 4 months ago; 3 days; dumbbells at home.

- Primary: Return to Lifting — dumbbell delivery for 4–6 weeks.
- Next plan: Dumbbell Only or Balanced Muscle after the return ramp.
- Alternative: Consistency if schedule adherence is the dominant constraint.

### Example 3

Goal: get stronger; 5 days selected; true beginner; 45 minutes; commercial gym.

- Primary: Lifting Foundations on 3 primary days, with two optional low-fatigue practice/activity days.
- The app explains why five hard lifting days are not the first recommendation.
- Graduation: Strength Builder when technique and completion are stable.

### Example 4

Goal: muscle; intermediate; 4 days; 75 minutes; glutes selected; runs 3 days weekly.

- Primary: Lower Body & Glutes with upper/lower delivery and lower-volume cardio-aware leg sessions.
- Hard running and demanding lower sessions are separated when availability allows.
- Alternative: Balanced Muscle if recovery data deteriorates.

## Cover-image rules for the user's sourced photography

- Real documentary/editorial fitness photography, not AI-perfect anatomy.
- One clear subject or small natural group; exercise and equipment must be legible at phone size.
- Leave dark negative space in the lower third for title and description.
- Prefer black, graphite, neutral concrete, and a restrained Recon-red visual detail.
- Avoid logos, watermarks, mirrors full of bystanders, text baked into the image, sexualized crops, before/after imagery, and unsafe technique.
- Use consistent contrast and grading across the catalog so different photographers still feel like one product.
- Confirm commercial-use rights before shipping; a Pinterest pin is discovery, not a usage license.
