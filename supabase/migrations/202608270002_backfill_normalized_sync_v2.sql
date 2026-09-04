begin;

create or replace function public.recon_try_decode_program(value text)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
begin
    if value is null or value = '' then return null; end if;
    return convert_from(decode(value, 'base64'), 'utf8')::jsonb;
exception when others then
    return null;
end;
$$;

create or replace function public.recon_legacy_payload_is_well_formed(payload jsonb)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare value text;
begin
    if payload is null or jsonb_typeof(payload) <> 'object' then return false; end if;
    for value in select v from jsonb_each_text(coalesce(payload->'numbers','{}'::jsonb)) as x(k,v) loop perform value::numeric; end loop;
    for value in select v from jsonb_each_text(coalesce(payload->'integers','{}'::jsonb)) as x(k,v) loop perform value::bigint; end loop;
    for value in select v from jsonb_each_text(coalesce(payload->'booleans','{}'::jsonb)) as x(k,v) loop perform value::boolean; end loop;
    for value in select v from jsonb_each_text(coalesce(payload->'dates','{}'::jsonb)) as x(k,v) loop perform value::timestamptz; end loop;
    for value in select v from jsonb_each_text(coalesce(payload->'uuids','{}'::jsonb)) as x(k,v) loop perform value::uuid; end loop;
    return true;
exception when others then
    return false;
end;
$$;

create temporary table recon_valid_legacy_records on commit drop as
select * from public.recon_records
where public.recon_legacy_payload_is_well_formed(payload);

with candidates as (
    select distinct on (user_id)
        r.*
    from pg_temp.recon_valid_legacy_records r
    where r.record_type = 'user_profile' and r.deleted_at is null
    order by user_id, r.updated_at desc
)
insert into public.profiles (
    id, user_id, biological_sex, age_years, height_inches,
    training_experience, baseline_activity_level, preferred_session_minutes,
    wants_cardio, allows_conditioning_suggestions, time_zone,
    created_at, updated_at, server_updated_at, schema_version
)
select
    id,
    user_id,
    case when payload->'strings'->>'sexRaw' in ('male','female') then payload->'strings'->>'sexRaw' else 'male' end,
    greatest(18, least(100, coalesce((payload->'integers'->>'age')::integer, 28))),
    greatest(36, least(96, coalesce((payload->'numbers'->>'heightInches')::numeric, 68))),
    case when payload->'strings'->>'experienceRaw' in ('beginner','intermediate','advanced') then payload->'strings'->>'experienceRaw' else 'beginner' end,
    case when payload->'strings'->>'activityLevelRaw' in ('sedentary','light','moderate','active','veryActive') then payload->'strings'->>'activityLevelRaw' else 'moderate' end,
    greatest(20, least(180, coalesce((payload->'integers'->>'gymSessionMinutes')::integer, 60))),
    coalesce((payload->'booleans'->>'wantsCardio')::boolean, true),
    coalesce((payload->'booleans'->>'openToConditioningSuggestions')::boolean, true),
    'UTC',
    coalesce((payload->'dates'->>'createdAt')::timestamptz, created_at),
    updated_at,
    now(),
    2
from candidates
on conflict (id) do nothing;

insert into public.goal_cycles (
    id, user_id, profile_id, goal_type, status, difficulty,
    starting_weight_pounds, target_weight_pounds, plan_start_date, desired_timeline_weeks,
    created_at, updated_at, server_updated_at, schema_version
)
select
    p.id,
    p.user_id,
    p.id,
    case when r.payload->'strings'->>'goalRaw' = 'bulk' then 'bulk' else 'cut' end,
    'active',
    nullif(r.payload->'strings'->>'paceDifficultyRaw', ''),
    greatest(50, least(1000, coalesce((r.payload->'numbers'->>'startingWeightPounds')::numeric, (r.payload->'numbers'->>'currentWeightPounds')::numeric, 180))),
    greatest(50, least(1000, coalesce(
        (r.payload->'numbers'->>'targetWeightPounds')::numeric,
        (r.payload->'numbers'->>'currentWeightPounds')::numeric + case when r.payload->'strings'->>'goalRaw' = 'bulk' then 10 else -10 end,
        170
    ))),
    coalesce((r.payload->'dates'->>'planStartDate')::date, p.created_at::date),
    nullif(r.payload->'integers'->>'desiredTimelineWeeks', '')::integer,
    p.created_at,
    p.updated_at,
    now(),
    2
from public.profiles p
join pg_temp.recon_valid_legacy_records r on r.user_id = p.user_id and r.id = p.id and r.record_type = 'user_profile'
on conflict (id) do nothing;

insert into public.profile_training_days (id, user_id, profile_id, weekday, created_at, updated_at)
select
    md5(p.id::text || ':weekday:' || value)::uuid,
    p.user_id, p.id, value::smallint, p.created_at, p.updated_at
from public.profiles p
join pg_temp.recon_valid_legacy_records r on r.user_id = p.user_id and r.id = p.id and r.record_type = 'user_profile'
cross join lateral regexp_split_to_table(coalesce(r.payload->'strings'->>'preferredTrainingWeekdaysRaw',''), ',') value
where value ~ '^[1-7]$'
on conflict (id) do nothing;

insert into public.profile_equipment (id, user_id, profile_id, equipment, created_at, updated_at)
select
    md5(p.id::text || ':equipment:' || value)::uuid,
    p.user_id, p.id, value, p.created_at, p.updated_at
from public.profiles p
join pg_temp.recon_valid_legacy_records r on r.user_id = p.user_id and r.id = p.id and r.record_type = 'user_profile'
cross join lateral regexp_split_to_table(coalesce(r.payload->'strings'->>'equipmentRaw',''), ',') value
where value in ('fullGym','dumbbells','bodyweight','cardio')
on conflict (id) do nothing;

insert into public.profile_activity_preferences (id, user_id, profile_id, preference_kind, preference_value, created_at, updated_at)
select md5(p.id::text || ':conditioning:' || value)::uuid, p.user_id, p.id, 'conditioning', value, p.created_at, p.updated_at
from public.profiles p
join pg_temp.recon_valid_legacy_records r on r.user_id = p.user_id and r.id = p.id and r.record_type = 'user_profile'
cross join lateral regexp_split_to_table(coalesce(r.payload->'strings'->>'preferredConditioningRaw',''), ',') value
where value <> ''
on conflict (id) do nothing;

insert into public.profile_activity_preferences (id, user_id, profile_id, preference_kind, preference_value, created_at, updated_at)
select md5(p.id::text || ':sport:' || value)::uuid, p.user_id, p.id, 'sport', value, p.created_at, p.updated_at
from public.profiles p
join pg_temp.recon_valid_legacy_records r on r.user_id = p.user_id and r.id = p.id and r.record_type = 'user_profile'
cross join lateral regexp_split_to_table(coalesce(r.payload->'strings'->>'preferredSportRaw',''), ',') value
where value <> ''
on conflict (id) do nothing;

insert into public.goal_muscle_priorities (id, user_id, goal_cycle_id, muscle_region, priority, created_at, updated_at)
select
    md5(g.id::text || ':muscle:' || split_part(value, ':', 1))::uuid,
    g.user_id, g.id, split_part(value, ':', 1), split_part(value, ':', 2), g.created_at, g.updated_at
from public.goal_cycles g
join pg_temp.recon_valid_legacy_records r on r.user_id = g.user_id and r.id = g.profile_id and r.record_type = 'user_profile'
cross join lateral regexp_split_to_table(coalesce(r.payload->'strings'->>'anatomyPrioritiesRaw',''), ',') value
where split_part(value, ':', 1) <> '' and split_part(value, ':', 2) in ('maintain','prioritize','highPriority')
on conflict (id) do nothing;

insert into public.plan_revisions (
    id, user_id, goal_cycle_id, source, effective_date, goal_type,
    training_calories, training_protein_grams, training_carbs_grams, training_fat_grams,
    rest_calories, rest_protein_grams, rest_carbs_grams, rest_fat_grams,
    target_weekly_change_pounds, daily_step_target, weekly_cardio_minutes, rationale,
    created_at, updated_at, server_updated_at, schema_version
)
select
    r.id, r.user_id, g.id,
    coalesce(nullif(r.payload->'strings'->>'sourceRaw',''), 'initial'),
    coalesce((r.payload->'dates'->>'effectiveDate')::date, r.created_at::date),
    case when r.payload->'strings'->>'goalRaw' = 'bulk' then 'bulk' else 'cut' end,
    greatest(800, coalesce((r.payload->'integers'->>'trainingCalories')::integer, 2000)),
    greatest(0, coalesce((r.payload->'integers'->>'trainingProteinGrams')::integer, 0)),
    greatest(0, coalesce((r.payload->'integers'->>'trainingCarbsGrams')::integer, 0)),
    greatest(0, coalesce((r.payload->'integers'->>'trainingFatGrams')::integer, 0)),
    greatest(800, coalesce((r.payload->'integers'->>'restCalories')::integer, 2000)),
    greatest(0, coalesce((r.payload->'integers'->>'restProteinGrams')::integer, 0)),
    greatest(0, coalesce((r.payload->'integers'->>'restCarbsGrams')::integer, 0)),
    greatest(0, coalesce((r.payload->'integers'->>'restFatGrams')::integer, 0)),
    coalesce((r.payload->'numbers'->>'targetWeeklyChangePounds')::numeric, 0),
    greatest(0, coalesce((r.payload->'integers'->>'dailyStepTarget')::integer, 0)),
    greatest(0, coalesce((r.payload->'integers'->>'weeklyCardioMinutes')::integer, 0)),
    coalesce(r.payload->'strings'->>'rationale',''),
    coalesce((r.payload->'dates'->>'createdAt')::timestamptz, r.created_at), r.updated_at, now(), 2
from pg_temp.recon_valid_legacy_records r
join public.goal_cycles g on g.user_id = r.user_id and g.status = 'active'
where r.record_type = 'plan_revision' and r.deleted_at is null
on conflict (id) do nothing;

insert into public.nutrition_days (id, user_id, goal_cycle_id, local_day, time_zone, status, finished_at, created_at, updated_at)
select
    r.id, r.user_id, g.id,
    coalesce((r.payload->'dates'->>'date')::date, r.created_at::date), 'UTC',
    case when r.payload->'strings'->>'statusRaw' = 'finished' then 'finished' else 'open' end,
    nullif(r.payload->'dates'->>'finishedAt','')::timestamptz,
    r.created_at, r.updated_at
from pg_temp.recon_valid_legacy_records r
left join public.goal_cycles g on g.user_id = r.user_id and g.status = 'active'
where r.record_type = 'nutrition_day' and r.deleted_at is null
on conflict (id) do nothing;

insert into public.food_entries (
    id, user_id, nutrition_day_id, logged_at, local_day, time_zone, name, source,
    calories, protein_grams, carbs_grams, fat_grams, serving_description, notes,
    provider_id, provider_name, was_confirmed, created_at, updated_at
)
select
    r.id, r.user_id, nd.id,
    coalesce((r.payload->'dates'->>'date')::timestamptz, r.created_at),
    coalesce((r.payload->'dates'->>'date')::date, r.created_at::date), 'UTC',
    coalesce(nullif(r.payload->'strings'->>'name',''), 'Food'),
    case when r.payload->'strings'->>'sourceRaw' in ('manual','photo','barcode','text') then r.payload->'strings'->>'sourceRaw' else 'manual' end,
    greatest(0, coalesce((r.payload->'integers'->>'calories')::integer, 0)),
    greatest(0, coalesce((r.payload->'numbers'->>'proteinGrams')::numeric, 0)),
    greatest(0, coalesce((r.payload->'numbers'->>'carbsGrams')::numeric, 0)),
    greatest(0, coalesce((r.payload->'numbers'->>'fatGrams')::numeric, 0)),
    coalesce(r.payload->'strings'->>'servingDescription',''), coalesce(r.payload->'strings'->>'notes',''),
    nullif(r.payload->'strings'->>'providerID',''), nullif(r.payload->'strings'->>'providerName',''),
    coalesce((r.payload->'booleans'->>'wasConfirmed')::boolean, true), r.created_at, r.updated_at
from pg_temp.recon_valid_legacy_records r
left join public.nutrition_days nd on nd.user_id = r.user_id
    and nd.local_day = coalesce((r.payload->'dates'->>'date')::date, r.created_at::date) and nd.deleted_at is null
where r.record_type = 'food_entry' and r.deleted_at is null
on conflict (id) do nothing;

insert into public.weight_logs (id, user_id, goal_cycle_id, measured_at, local_day, time_zone, weight_pounds, source_name, created_at, updated_at)
select r.id, r.user_id, g.id,
    coalesce((r.payload->'dates'->>'date')::timestamptz, r.created_at),
    coalesce((r.payload->'dates'->>'date')::date, r.created_at::date), 'UTC',
    greatest(50, least(1000, coalesce((r.payload->'numbers'->>'weightPounds')::numeric, 180))),
    nullif(r.payload->'strings'->>'sourceName',''), r.created_at, r.updated_at
from pg_temp.recon_valid_legacy_records r
left join public.goal_cycles g on g.user_id = r.user_id and g.status = 'active'
where r.record_type = 'weight_log' and r.deleted_at is null
on conflict (id) do nothing;

insert into public.workout_sessions (
    id, user_id, goal_cycle_id, local_day, time_zone, title, logging_mode,
    started_at, completed_at, created_at, updated_at
)
select r.id, r.user_id, g.id,
    coalesce((r.payload->'dates'->>'date')::date, r.created_at::date), 'UTC',
    coalesce(nullif(r.payload->'strings'->>'title',''), 'Workout'), 'full',
    coalesce((r.payload->'dates'->>'startedAt')::timestamptz, r.created_at),
    nullif(r.payload->'dates'->>'completedAt','')::timestamptz,
    r.created_at, r.updated_at
from pg_temp.recon_valid_legacy_records r
join public.goal_cycles g on g.user_id = r.user_id and g.status = 'active'
where r.record_type = 'workout_session' and r.deleted_at is null
on conflict (id) do nothing;

insert into public.workout_exercise_logs (
    id, user_id, workout_session_id, item_key, title, exercise_order, prescribed_sets,
    minimum_reps, maximum_reps, load_basis, progression_increment_pounds, status,
    created_at, updated_at
)
select r.id, r.user_id, s.id,
    coalesce(nullif(r.payload->'strings'->>'itemID',''), r.id::text),
    coalesce(nullif(r.payload->'strings'->>'title',''), 'Exercise'),
    greatest(0, coalesce((r.payload->'integers'->>'itemOrder')::integer, 0)),
    greatest(0, coalesce((r.payload->'integers'->>'prescribedSets')::integer, 0)),
    greatest(0, coalesce((r.payload->'integers'->>'minimumReps')::integer, 0)),
    greatest(0, coalesce((r.payload->'integers'->>'maximumReps')::integer, 0)),
    case when r.payload->'strings'->>'loadBasisRaw' in ('total','perHand','bodyweight','none') then r.payload->'strings'->>'loadBasisRaw' else 'none' end,
    greatest(0, coalesce((r.payload->'numbers'->>'progressionIncrementPounds')::numeric, 0)),
    case when r.payload->'strings'->>'statusRaw' = 'done' then 'done' else 'missed' end,
    r.created_at, r.updated_at
from pg_temp.recon_valid_legacy_records r
join public.workout_sessions s on s.user_id = r.user_id and s.id = (r.payload->'uuids'->>'sessionID')::uuid
where r.record_type = 'exercise_performance' and r.deleted_at is null
on conflict (id) do nothing;

insert into public.workout_set_logs (id, user_id, exercise_log_id, set_index, reps, load_pounds, created_at, updated_at)
select r.id, r.user_id, e.id,
    greatest(0, coalesce((r.payload->'integers'->>'setIndex')::integer, 0)),
    greatest(0, coalesce((r.payload->'integers'->>'reps')::integer, 0)),
    greatest(0, coalesce((r.payload->'numbers'->>'loadPounds')::numeric, 0)),
    r.created_at, r.updated_at
from pg_temp.recon_valid_legacy_records r
join public.workout_exercise_logs e on e.user_id = r.user_id and e.id = (r.payload->'uuids'->>'exerciseLogID')::uuid
where r.record_type = 'workout_set' and r.deleted_at is null
on conflict (id) do nothing;

insert into public.workout_item_completions (
    id, user_id, goal_cycle_id, local_day, time_zone, item_key, workout_title,
    item_title, status, completed_at, created_at, updated_at
)
select r.id, r.user_id, g.id,
    coalesce((r.payload->'dates'->>'date')::date, r.created_at::date), 'UTC',
    coalesce(nullif(r.payload->'strings'->>'itemID',''), r.id::text),
    coalesce(r.payload->'strings'->>'workoutTitle',''), coalesce(r.payload->'strings'->>'itemTitle',''),
    case when r.payload->'strings'->>'statusRaw' = 'done' then 'done' else 'missed' end,
    coalesce((r.payload->'dates'->>'completedAt')::timestamptz, r.created_at), r.created_at, r.updated_at
from pg_temp.recon_valid_legacy_records r
join public.goal_cycles g on g.user_id = r.user_id and g.status = 'active'
where r.record_type = 'workout_completion' and r.deleted_at is null
on conflict (id) do nothing;

insert into public.exercise_substitution_preferences (
    id, user_id, original_exercise_id, replacement_exercise_id, use_count, created_at, updated_at
)
select r.id, r.user_id,
    r.payload->'strings'->>'originalExerciseID', r.payload->'strings'->>'replacementExerciseID',
    greatest(0, coalesce((r.payload->'integers'->>'useCount')::integer, 1)), r.created_at, r.updated_at
from pg_temp.recon_valid_legacy_records r
where r.record_type = 'exercise_substitution' and r.deleted_at is null
  and exists (select 1 from public.exercise_catalog e where e.id = r.payload->'strings'->>'originalExerciseID')
  and exists (select 1 from public.exercise_catalog e where e.id = r.payload->'strings'->>'replacementExerciseID')
on conflict (id) do nothing;

insert into public.weekly_reviews (
    id, user_id, goal_cycle_id, period_start, period_end, observed_weekly_change_pounds,
    target_weekly_change_pounds, logging_coverage, calorie_adherence, protein_adherence,
    training_adherence, activity_adherence, confidence, recommendation, decision,
    proposed_calorie_delta, proposed_step_delta, title, detail, decided_at, applied_revision_id,
    created_at, updated_at
)
select r.id, r.user_id, g.id,
    (r.payload->'dates'->>'periodStart')::date, (r.payload->'dates'->>'periodEnd')::date,
    nullif(r.payload->'numbers'->>'observedWeeklyChangePounds','')::numeric,
    coalesce((r.payload->'numbers'->>'targetWeeklyChangePounds')::numeric,0),
    coalesce((r.payload->'numbers'->>'loggingCoverage')::numeric,0),
    coalesce((r.payload->'numbers'->>'calorieAdherence')::numeric,0),
    coalesce((r.payload->'numbers'->>'proteinAdherence')::numeric,0),
    coalesce((r.payload->'numbers'->>'trainingAdherence')::numeric,0),
    nullif(r.payload->'numbers'->>'activityAdherence','')::numeric,
    coalesce(nullif(r.payload->'strings'->>'confidenceRaw',''),'low'),
    coalesce(r.payload->'strings'->>'recommendationRaw','hold'),
    coalesce(nullif(r.payload->'strings'->>'decisionRaw',''),'pending'),
    coalesce((r.payload->'integers'->>'proposedCalorieDelta')::integer,0),
    coalesce((r.payload->'integers'->>'proposedStepDelta')::integer,0),
    coalesce(r.payload->'strings'->>'title',''), coalesce(r.payload->'strings'->>'detail',''),
    nullif(r.payload->'dates'->>'decidedAt','')::timestamptz,
    nullif(r.payload->'uuids'->>'appliedRevisionID','')::uuid,
    coalesce((r.payload->'dates'->>'createdAt')::timestamptz,r.created_at), r.updated_at
from pg_temp.recon_valid_legacy_records r
join public.goal_cycles g on g.user_id = r.user_id and g.status = 'active'
where r.record_type = 'weekly_review' and r.deleted_at is null
on conflict (id) do nothing;

insert into public.plan_adjustments (
    id, user_id, goal_cycle_id, signature, effective_date, applied_at, adjustment_kind,
    decision, title, evidence, proposed_change, current_session_minutes,
    proposed_session_minutes, from_weekday, to_weekday, created_at, updated_at
)
select r.id, r.user_id, g.id,
    coalesce(nullif(r.payload->'strings'->>'signature',''),r.id::text),
    coalesce((r.payload->'dates'->>'effectiveDate')::date,r.created_at::date),
    nullif(r.payload->'dates'->>'appliedAt','')::timestamptz,
    coalesce(r.payload->'strings'->>'kindRaw','shortenSessions'),
    coalesce(r.payload->'strings'->>'decisionRaw','dismissed'),
    coalesce(r.payload->'strings'->>'title',''), coalesce(r.payload->'strings'->>'evidence',''),
    coalesce(r.payload->'strings'->>'proposedChange',''),
    nullif(r.payload->'integers'->>'currentSessionMinutes','')::integer,
    nullif(r.payload->'integers'->>'proposedSessionMinutes','')::integer,
    nullif(r.payload->'integers'->>'fromWeekday','')::smallint,
    nullif(r.payload->'integers'->>'toWeekday','')::smallint,
    coalesce((r.payload->'dates'->>'createdAt')::timestamptz,r.created_at), r.updated_at
from pg_temp.recon_valid_legacy_records r
join public.goal_cycles g on g.user_id = r.user_id and g.status = 'active'
where r.record_type = 'training_adjustment' and r.deleted_at is null
on conflict (id) do nothing;

insert into public.progress_scores (
    id, user_id, goal_cycle_id, plan_revision_id, local_day, time_zone, policy_version,
    evidence_start_date, evidence_end_date, physical_outcome_progress, execution_progress,
    performance_progress, raw_combined_progress, combined_progress, is_provisional,
    confidence, has_device_only_evidence, created_at, updated_at
)
select r.id, r.user_id, g.id,
    nullif(r.payload->'uuids'->>'planRevisionID','')::uuid,
    coalesce((r.payload->'dates'->>'date')::date,r.created_at::date), 'UTC',
    greatest(1,coalesce((r.payload->'integers'->>'policyVersion')::integer,2)),
    coalesce((r.payload->'dates'->>'evidenceStartDate')::date,r.created_at::date),
    coalesce((r.payload->'dates'->>'evidenceEndDate')::date,r.created_at::date),
    greatest(0,least(1,coalesce((r.payload->'numbers'->>'physicalOutcomeProgress')::numeric,0))),
    greatest(0,least(1,coalesce((r.payload->'numbers'->>'executionProgress')::numeric,0))),
    greatest(0,least(1,coalesce((r.payload->'numbers'->>'performanceProgress')::numeric,0))),
    greatest(0,least(1.5,coalesce((r.payload->'numbers'->>'rawCombinedProgress')::numeric,0))),
    greatest(0,least(1,coalesce((r.payload->'numbers'->>'combinedProgress')::numeric,0))),
    coalesce((r.payload->'booleans'->>'isProvisional')::boolean,true),
    coalesce(nullif(r.payload->'strings'->>'confidenceRaw',''),'low'), true,
    coalesce((r.payload->'dates'->>'createdAt')::timestamptz,r.created_at), r.updated_at
from pg_temp.recon_valid_legacy_records r
join public.goal_cycles g on g.user_id = r.user_id and g.status = 'active'
where r.record_type = 'progress_score' and r.deleted_at is null
on conflict (id) do nothing;

insert into public.achievements (id, user_id, goal_cycle_id, achievement_key, awarded_at, points, created_at, updated_at)
select r.id, r.user_id, g.id,
    coalesce(nullif(r.payload->'strings'->>'key',''),r.id::text),
    coalesce((r.payload->'dates'->>'awardedAt')::timestamptz,r.created_at),
    greatest(0,coalesce((r.payload->'integers'->>'points')::integer,0)), r.created_at, r.updated_at
from pg_temp.recon_valid_legacy_records r
left join public.goal_cycles g on g.user_id = r.user_id and g.status = 'active'
where r.record_type = 'achievement' and r.deleted_at is null
on conflict (id) do nothing;

with decoded as (
    select r.*, public.recon_try_decode_program(r.payload->'strings'->>'payloadBase64') program
    from pg_temp.recon_valid_legacy_records r
    where r.record_type = 'workout_program' and r.deleted_at is null
)
insert into public.workout_programs (
    id,user_id,goal_cycle_id,profile_id,effective_date,policy_version,catalog_version,
    model_name,provider_request_id,request_hash,split_id,split_name,rationale,source_ids,
    training_weekdays,is_active,created_at,updated_at
)
select d.id,d.user_id,g.id,g.profile_id,
    coalesce((d.program->>'effectiveDate')::date,d.created_at::date),
    coalesce((d.program->>'policyVersion')::integer,1),
    coalesce(d.program->>'catalogVersion',d.payload->'strings'->>'catalogVersion','legacy'),
    coalesce(d.program->>'model',d.payload->'strings'->>'modelName','legacy'),
    nullif(coalesce(d.program->>'providerRequestID',d.payload->'strings'->>'providerRequestID'),'') ,
    coalesce(d.program->>'requestHash',d.payload->'strings'->>'requestHash',repeat('0',64)),
    coalesce(d.program->>'splitID','legacy'),coalesce(d.program->>'splitName','Legacy plan'),
    coalesce(d.program->>'rationale',''),
    coalesce(array(select jsonb_array_elements_text(d.program->'sourceIDs')),'{}'),
    coalesce(array(select jsonb_array_elements_text(d.program->'trainingWeekdays'))::smallint[],'{}'),
    coalesce((d.payload->'booleans'->>'isActive')::boolean,true),
    coalesce((d.program->>'createdAt')::timestamptz,d.created_at),d.updated_at
from decoded d
join public.goal_cycles g on g.user_id=d.user_id and g.status='active'
where d.program is not null
on conflict (id) do nothing;

with decoded as (
    select r.id program_id,r.user_id,public.recon_try_decode_program(r.payload->'strings'->>'payloadBase64') program
    from pg_temp.recon_valid_legacy_records r where r.record_type='workout_program' and r.deleted_at is null
), sessions as (
    select d.program_id,d.user_id,s.value session_json,(s.ordinality-1)::integer session_order
    from decoded d cross join lateral jsonb_array_elements(d.program->'sessions') with ordinality s(value,ordinality)
    where d.program is not null
)
insert into public.workout_program_sessions (id,user_id,program_id,local_key,title,session_order,created_at,updated_at)
select md5(concat(program_id::text,':session:',session_json->>'id'))::uuid,user_id,program_id,
    session_json->>'id',coalesce(session_json->>'title','Workout'),session_order,now(),now()
from sessions
on conflict (id) do nothing;

with decoded as (
    select r.id program_id,r.user_id,public.recon_try_decode_program(r.payload->'strings'->>'payloadBase64') program
    from pg_temp.recon_valid_legacy_records r where r.record_type='workout_program' and r.deleted_at is null
), exercises as (
    select d.program_id,d.user_id,s.value session_json,e.value exercise_json,(e.ordinality-1)::integer exercise_order
    from decoded d
    cross join lateral jsonb_array_elements(d.program->'sessions') s(value)
    cross join lateral jsonb_array_elements(s.value->'exercises') with ordinality e(value,ordinality)
    where d.program is not null
)
insert into public.workout_program_exercises (
    id,user_id,program_session_id,slot_id,catalog_exercise_id,title,category,detail,exercise_order,
    estimated_minutes,prescribed_sets,minimum_reps,maximum_reps,load_basis,
    progression_increment_pounds,selection_reason,created_at,updated_at
)
select
    md5(concat(program_id::text,':exercise:',session_json->>'id',':',exercise_json->>'slotID'))::uuid,
    x.user_id,md5(concat(program_id::text,':session:',session_json->>'id'))::uuid,
    exercise_json->>'slotID',exercise_json->>'catalogExerciseID',
    coalesce(exercise_json->>'title','Exercise'),coalesce(exercise_json->>'category','strength'),
    coalesce(exercise_json->>'detail',''),exercise_order,
    coalesce((exercise_json->>'estimatedMinutes')::integer,0),coalesce((exercise_json->>'prescribedSets')::integer,0),
    coalesce((exercise_json->>'minimumReps')::integer,0),coalesce((exercise_json->>'maximumReps')::integer,0),
    coalesce(exercise_json->>'loadBasis','none'),coalesce((exercise_json->>'progressionIncrementPounds')::numeric,0),
    coalesce(exercise_json->>'selectionReason',''),now(),now()
from exercises x
where exists(select 1 from public.exercise_catalog c where c.id=x.exercise_json->>'catalogExerciseID')
on conflict (id) do nothing;

with decoded as (
    select r.id program_id,r.user_id,public.recon_try_decode_program(r.payload->'strings'->>'payloadBase64') program
    from pg_temp.recon_valid_legacy_records r where r.record_type='workout_program' and r.deleted_at is null
), substitutions as (
    select d.program_id,d.user_id,s.value session_json,e.value exercise_json,sub.value catalog_id,(sub.ordinality-1)::integer sub_order
    from decoded d
    cross join lateral jsonb_array_elements(d.program->'sessions') s(value)
    cross join lateral jsonb_array_elements(s.value->'exercises') e(value)
    cross join lateral jsonb_array_elements_text(e.value->'substitutionIDs') with ordinality sub(value,ordinality)
    where d.program is not null
)
insert into public.workout_program_substitutions (
    id,user_id,program_exercise_id,catalog_exercise_id,substitution_order,created_at,updated_at
)
select md5(concat(program_id::text,':sub:',session_json->>'id',':',exercise_json->>'slotID',':',catalog_id))::uuid,
    s.user_id,md5(concat(program_id::text,':exercise:',session_json->>'id',':',exercise_json->>'slotID'))::uuid,
    catalog_id,sub_order,now(),now()
from substitutions s
where exists(select 1 from public.exercise_catalog c where c.id=s.catalog_id)
  and exists(select 1 from public.workout_program_exercises pe where pe.id=md5(concat(program_id::text,':exercise:',session_json->>'id',':',exercise_json->>'slotID'))::uuid)
on conflict (id) do nothing;

insert into public.legacy_migration_errors (user_id,record_id,record_type,error_code)
select user_id,id,record_type,'malformed_payload'
from public.recon_records
where deleted_at is null and not public.recon_legacy_payload_is_well_formed(payload);

insert into public.legacy_migration_errors (user_id,record_id,record_type,error_code)
select user_id,id,record_type,
    case when record_type='workout_program' then 'invalid_program_payload' else 'unsupported_record_type' end
from pg_temp.recon_valid_legacy_records r
where r.deleted_at is null and (
    (record_type='workout_program' and public.recon_try_decode_program(payload->'strings'->>'payloadBase64') is null)
    or record_type not in (
        'user_profile','food_entry','nutrition_day','weight_log','workout_completion','plan_revision',
        'weekly_review','workout_session','exercise_performance','workout_set','exercise_substitution',
        'training_adjustment','progress_score','achievement','workout_program'
    )
);

revoke insert, update, delete on public.recon_records from authenticated;
drop policy if exists "recon records are private" on public.recon_records;
create policy "legacy recon records are owner readable"
    on public.recon_records for select to authenticated
    using ((select auth.uid()) = user_id);

revoke all on function public.recon_try_decode_program(text) from public, anon, authenticated;
revoke all on function public.recon_legacy_payload_is_well_formed(jsonb) from public, anon, authenticated;

commit;
