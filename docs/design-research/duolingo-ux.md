# Recon Engagement Design Research

## Product Principle

Recon borrows proven interaction patterns from Duolingo, not its brand assets. The fitness plan remains deterministic and safety-led; gamification exists to make the next healthy action obvious and satisfying.

## Research Findings

- Duolingo's guided path reduces choice overload by ordering the next useful action and folding practice into forward progress.
- Its current visual system uses a small type hierarchy, clear headers, and whitespace instead of putting every section inside a container.
- A streak works best when the minimum daily action is achievable. Duolingo's experiments found that separating streak maintenance from a harder daily goal improved engagement.
- Daily quests should escalate from easy to meaningful and reward behavior connected to the desired outcome. Pure XP grinding is a weaker signal.
- Character animation and expressive shape language can guide attention and lower intimidation when they are used around instructions and milestones.
- Leaderboards can motivate some users but can also optimize behavior around point accumulation. That tradeoff is unsuitable for Recon's first release.

## Recon Translation

- Overall target-weight progress remains the first Home surface.
- A three-step daily path provides one active action at a time: show up, log fuel, finish the prescribed plan.
- A meaningful food entry, completed workout item, or weight check-in secures the streak. Rest days still contain an appropriate recovery plan.
- Recon Points reward effort. Food-entry points are capped, workout items are deduplicated, and no points are awarded for eating less or performing extra exercise.
- The original Recon companion is a red training puck and compass marker. It appears at the daily path and can support later coaching and milestone states.
- Completion uses tactile feedback and clear state changes. Reduced Motion disables the companion's idle animation.

## Exclusions

- No copied Duolingo characters, illustrations, screenshots, templates, sounds, or product copy are bundled.
- No public leaderboard in V1.
- No punitive messaging for missed workouts, rest days, or a broken streak.
- No calorie-restriction rewards, body-comparison ranks, or infinite point farming.

## Sources

- https://blog.duolingo.com/core-tabs-redesign/
- https://blog.duolingo.com/new-duolingo-home-screen-design/
- https://blog.duolingo.com/improving-the-streak/
- https://blog.duolingo.com/time-spent-learning-well/
- https://blog.duolingo.com/shape-language-duolingos-art-style/
- https://blog.duolingo.com/world-character-visemes/
- https://blog.duolingo.com/product-highlights/
- https://blog.duolingo.com/duolingo-leagues-leaderboards/
- https://blog.duolingo.com/how-duolingo-streak-builds-habit/

Official screenshots were used for visual analysis only and are not included in the app.

## Asset Provenance

`Recon/Resources/recon-companion.png` was generated specifically for Recon, then locally processed to remove its chroma background and resize it for the app bundle. Prompt direction: an original friendly anthropomorphic red training puck and compass marker, pointing forward, with warm-white eyes, small limbs, polished 2D mobile-game rendering, and no animal or Duolingo resemblance.
