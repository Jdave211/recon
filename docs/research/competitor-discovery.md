# Recon product discovery — evidence and pending audit

Date: September 15, 2026. Status: **in progress; not an approved implementation plan**.

## Objective

Define one coherent strength-training product before another UI rebuild. Inspect
Hevy and Fitbod on the user's physical phone through iPhone Mirroring, compare
their complete flows, and use the findings to specify Recon. Preserve the user's
GitHub-style consistency grid, with better semantics if needed.

No subscription, saved routine changes, fake workout records or health permissions
are authorized by this audit. Unsaved inspection must not alter the user's history.

## Evidence boundary

Both apps were opened on the physical phone via Mirroring and Spotlight. Screenshots
are live, but coordinate tapping and scrolling currently fail with
`noWindowsAvailable`. Keyboard navigation works. Restarting Mirroring did not fix it.
**An extensive hands-on audit has not yet been completed.** Web documentation below
supplements the investigation; it is not evidence that a flow was tested.

### Observed on the phone

**Hevy, Workout tab:** three-tab navigation (Home, Workout, Profile); collapsible
routine folders; a Beginner Push/Pull/Legs folder containing separate Push, Pull,
and Legs cards; exercise previews; one Start Routine action per card; overflow
menus. This screen prioritizes selecting an established routine, not explanatory
coaching prose. Routine detail, logger, rest timer and progress screens remain untested.

**Fitbod, Workout tab:** four tabs (Workout, Body, Targets, Log); vertically ordered
exercise rows; demonstration thumbnails and muscle illustrations on the left;
exact sets, reps and kg beneath names; a labeled Focus Exercise; overflow menus;
persistent Start Workout action. A notice explicitly calls starting weights estimates
and says workout updates help calibrate future sessions. The current screen alone
does not establish the full planning model or how logging feels.

### Verified in official documentation, not tested on phone

- [Hevy Trainer](https://www.hevyapp.com/features/workout-plan-generator/): adaptive
  programs, working-weight adjustments, suggested alternatives, and explicit
  session-only versus permanent exercise replacements. Trainer is a Pro feature.
  Do not position Hevy as only a passive logger.
- [Hevy routines](https://www.hevyapp.com/features/gym-routines/): reusable templates
  separated from performed workouts; modifications during a session can be applied
  back to the original routine with a choice.
- [Fitbod workout editing](https://help.fitbod.me/hc/en-us/articles/360006335593-Editing-Workouts-in-Fitbod):
  replacement ranking and equipment filters; editable set prescriptions before and
  during sessions; custom workout creation alongside generation.
- [Fitbod's recommendation model](https://help.fitbod.me/hc/en-us/sections/360001078993-How-Fitbod-Works):
  goal, experience, equipment, split, preferences and logged performance influence
  prescriptions. Starting loads are estimates refined through actual performance.
  These are vendor descriptions, not independent validation of its algorithm.
- [Hevy consistency calendar](https://www.hevyapp.com/features/gym-consistency/):
  official reference located; detailed comparison remains pending.

## Hands-on audit still required for BOTH apps

1. Entry point, primary navigation, returning-user state, and back behavior.
2. Program/routine selection, schedule, equipment, goals and preference controls.
3. Workout overview: hierarchy, density, thumbnails, prescription clarity, actions.
4. Exercise detail: demonstration, instructions, history, load basis, dismiss behavior.
5. Unsaved active workout: set editing, previous values, completion, rest flow,
   exercise switching, pause/resume and safe exit. Do not save fake performance.
6. Replacement picker: discovery, defaults, filters, ranking and scope of change.
7. Progress: consistency calendar, per-exercise trends, records and empty states.
8. Recovery/adaptation explanations: what is shown as known versus estimated.
9. Plan changes, missed sessions and returning after a break, insofar as previewable
   without changing the user's actual configuration.
10. Paywalls and onboarding boundaries: record blocked surfaces rather than purchase
    or reset an account. No VoiceOver or contrast compliance claims without tests.

## Recon source findings to resolve in the eventual plan

- `RootView.swift` has Today, Plan, Activities, Food and More destinations. Decide
  core hierarchy first; do not keep every existing feature equally prominent by default.
- `ReconActivitiesView.currentStreak` counts consecutive **calendar days** containing
  activity. Planned rest days break this streak. A lifting plan should not imply daily
  workouts are required for consistency.
- `dailyActivity` assigns different weights to Recon sessions, imported workouts and
  legacy completion records. Grid darkness currently mixes data source and quantity,
  rather than expressing a consistent user-understandable meaning.
- Activity counts combine Recon and Apple Health records in this view. Verify upstream
  deduplication before reporting any double-counting defect; the view alone is not proof.
- `WorkoutSessionRecorder` already distinguishes a completion acknowledgement from
  measured set performance. Preserve this: checking a whole workout must not fabricate
  lifted weights, records or evidence for automatic progression.
- Existing design documents conflict: an older Duolingo brief prioritizes body-weight
  goals, fuel logging, points and a red mascot; newer workout requirements prioritize
  a calm, teal, day-focused training experience. Supersede these explicitly in one brief.

## Working product hypothesis — not a final decision

Recon could be a **clear, adaptive strength plan that becomes effortless to follow
in the gym**, rather than a general-purpose wellness dashboard. Its product loop:

**Know today's session → train and log with minimal friction → see what improved →
understand the next adjustment → return on the next planned day.**

This must be tested against the remaining phone audit and discussed with the user.
Do not claim adaptive programming alone is a unique differentiator: both competitors
already describe it.

### Consistency direction to explore

Keep the contribution-grid visual language, but separate three concepts:

- **Training history:** actual training days, with tap-through details and deduplicated
  records. Darker cells must have a clear legend, not silently reward excess volume.
- **Plan adherence:** completed planned sessions over the committed weekly target.
  Rest days are neutral. A moved session keeps its identity and counts once.
- **Weekly consistency streak:** consecutive completed target weeks; the current week
  remains in progress until finished. Explicit pause weeks neither earn a week nor
  erase prior history. Target changes must not rewrite historical expectations.

Show a compact recent grid on the progress surface, with an expanded year view and
accessible date labels/list alternative. Do not use food logging or steps to pretend
a prescribed lifting session happened. Keep steps as a separate optional signal.

## Required output after the phone audit

One product brief and phased implementation plan containing:

- Target user, job, positioning and tradeoffs; explicit in/out of first release.
- Information architecture and responsibility of every screen.
- Overview and active-session interaction contracts, including real back navigation.
- Planning, exact prescription, load estimation, adjustment and substitution contracts.
- Consistency/progress semantics, source of truth and migration behavior.
- Visual hierarchy, visual style, accessibility, navigation and usability findings.
- Failure, offline, interruption, rescheduling and partial-completion states.
- Measurable acceptance tests and device performance gates.
- Prioritized implementation slices, preserving existing data and useful engine work.
- A clear recommendation and the small number of decisions needed from the user.

No Recon runtime code changed during this discovery session.
