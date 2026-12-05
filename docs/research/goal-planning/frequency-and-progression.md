# Frequency, focus and progression audit

Follow-up investigation, September 9, 2026.

## What the phone actually contained

The inspected plan was Consistency, two sessions per week, eight weeks, with chest, back and shoulders marked as additional priorities. No completed workout sessions were logged. The stored program had three phases:

| Phase | Weeks | Example anchor prescription | Supporting exercises |
|---|---|---|---|
| Establish | 1 | 2 sets of 10, four reps in reserve | Initial variants |
| Build | 2–4 | 3 sets of 8, three reps in reserve | Several planned variations |
| Consolidate | 5–8 | 3 sets of 8, three reps in reserve | Some initial variants return |

There was real progression in workload and effort, but the initial load estimates were repeated in future previews. The adaptive load engine requires two completed, comparable sessions meeting every prescribed set, rep and effort target before adding the configured increment. It reduces excessive first-session estimates and repeated failed loads. Calendar time does not count as completed training. A stable main exercise is intentional; replacing every exercise weekly would make comparison harder.

The presentation was inadequate: generic workout advice hid the actual phase focus, the roadmap emphasized labels over doses, and two-day explanatory copy incorrectly claimed the split was upper/lower even when the saved plan was full body. These are corrected. Workout rows now explain the exact earned increment; calendar and roadmap cards display weekly sets and rep targets. Future estimates remain explicitly estimates, rather than invented future achievements.

## Does four days mean a shorter timeline?

The previous non-weight-goal options were fixed by program family. Their copy claimed to account for weekly availability, but the week options did not directly use frequency. That was a real mismatch.

Training goals now have a frequency-aware **review cadence**. The three-day program baseline is adjusted by a bounded square-root factor, rounded to two-week intervals. This is an explicit product policy, not a scientifically validated prediction of growth. For Consistency, the recommended review block is 10 weeks at two days/week and six weeks at four days/week. Each option also shows scheduled sessions per week and total planned sessions. Changing frequency clears the prior timeline choice so the recommendation is reconsidered.

Cut/bulk weight-target dates continue to derive from the prescribed energy balance and rate limits. More gym visits are not automatically counted as faster scale change. In a randomized 12-week trial in untrained women, two full-body sessions and four upper/lower sessions produced similar improvements when volume was matched. [Original trial](https://pmc.ncbi.nlm.nih.gov/articles/PMC9107721/).

## Is full body appropriate above two days?

Yes. Three full-body days is a legitimate structure. A 2024 meta-analysis of 14 studies and 392 participants found similar strength and hypertrophy outcomes for split and full-body routines when volume was equated. This does not establish one universal best split. [Meta-analysis](https://pubmed.ncbi.nlm.nih.gov/38595233/).

ACSM's 2026 guidance emphasizes regular training, sufficient weekly volume, individual goals and repeatable effort over a supposedly perfect split. It also reports that complex periodization is not consistently necessary for the average healthy adult. [Official guidance](https://acsm.org/resistance-training-guidelines-update-2026/).

Recon's revised default is two-day full body where appropriate, three-day comparison among full body and suitable splits, four-day upper/lower, and five-day push/pull/legs plus upper/lower. The two-day Weekend Strength specialty retains its stated schedule. Four-day upper/lower is a practical product default to organize recovery and focused sessions, not evidence that four-day full body cannot work.

Additional focus areas do not require abandoning full-body training. However, the allocator previously could raise their desired volume without having room in its fixed exercise template to deliver it. Templates now add a compatible focus exercise when session capacity permits, and then the existing optimizer allocates sets within the time and recovery budget. Short sessions still constrain how much extra work can be delivered.

## Inferred activity

The activity question is removed. Recon estimates an initial activity category from scheduled weekly training time and recent steps when already available. Without steps, it uses light or moderate activity and does not infer a physically demanding occupation. These coarse estimates are still starting assumptions; observed weight, food and recovery trends guide later reviews. The retired step IDs remain decodable and redirect to training frequency so unfinished drafts continue safely.

## Verification and rollout

Planning policy is now version 8 and the compiler revision is `2026.09.09-frequency-focus-v7`. Old programs offer a programming update. Tests cover frequency-sensitive review options, bounded activity inference, four-day split structure, actual additional focus volume, and the existing progression gates. Native verification exercises the production Swift compiler, production server assembler and Swift materializer across the catalog. Deployment results are recorded in the task and main verification log.

Live verification also exposed a separate sync defect: Foundation's automatic case conversion encoded `sourceIDs` as `source_i_ds`, while the database column is `source_ids`, and decoded `user_id` to `userId` rather than the model's `userID`. The database codec now handles these acronym fields explicitly and has a wire-format regression test. Embedded program JSON is serialized in stable key order so unchanged blocks do not appear modified merely because dictionary ordering changed. The phone disconnected before this final codec fix could be installed and its live sync verified.
