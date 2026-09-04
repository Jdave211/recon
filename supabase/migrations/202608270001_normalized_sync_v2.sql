begin;

do $$
begin
    if to_regclass('public.profiles') is not null
       and not exists (
           select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'profiles' and column_name = 'user_id'
       ) then
        alter table public.profiles rename to legacy_profiles_pre_sync_v2;
    end if;
end $$;

create or replace function public.recon_set_server_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if tg_op = 'UPDATE' then
        if new.id <> old.id or new.user_id <> old.user_id then
            raise exception 'Recon row identity is immutable';
        end if;
        if new.updated_at < old.updated_at then
            return old;
        end if;
    end if;
    new.server_updated_at = clock_timestamp();
    return new;
end;
$$;

create or replace function public.recon_reject_immutable_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if (to_jsonb(new) - 'server_updated_at') = (to_jsonb(old) - 'server_updated_at') then
        return old;
    end if;
    raise exception 'Recon historical record is immutable';
end;
$$;

create or replace function public.recon_lock_completed_session()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if old.completed_at is not null
       and (to_jsonb(new) - 'server_updated_at') <> (to_jsonb(old) - 'server_updated_at') then
        raise exception 'Completed workout sessions are immutable';
    end if;
    return new;
end;
$$;

create table public.profiles (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    biological_sex text not null check (biological_sex in ('male', 'female')),
    age_years integer not null check (age_years between 18 and 100),
    height_inches numeric(6,2) not null check (height_inches between 36 and 96),
    training_experience text not null default 'beginner' check (training_experience in ('beginner', 'intermediate', 'advanced')),
    baseline_activity_level text not null default 'moderate' check (baseline_activity_level in ('sedentary', 'light', 'moderate', 'active', 'veryActive')),
    preferred_session_minutes integer not null default 60 check (preferred_session_minutes between 20 and 180),
    wants_cardio boolean not null default true,
    allows_conditioning_suggestions boolean not null default true,
    unit_system text not null default 'us' check (unit_system in ('us', 'metric')),
    time_zone text not null default 'UTC',
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(),
    deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id),
    unique (user_id, id)
);

create table public.goal_cycles (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    profile_id uuid not null,
    goal_type text not null check (goal_type in ('cut', 'bulk')),
    status text not null default 'active' check (status in ('active', 'completed', 'abandoned')),
    difficulty text check (difficulty in ('easy', 'medium', 'hard', 'elite')),
    starting_weight_pounds numeric(7,2) not null check (starting_weight_pounds between 50 and 1000),
    target_weight_pounds numeric(7,2) not null check (target_weight_pounds between 50 and 1000),
    plan_start_date date not null,
    desired_timeline_weeks integer check (desired_timeline_weeks between 1 and 260),
    effective_timeline_weeks integer check (effective_timeline_weeks between 1 and 260),
    completed_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(),
    deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, profile_id) references public.profiles(user_id, id) on delete cascade
);
create unique index goal_cycles_one_active_per_user_idx
    on public.goal_cycles (user_id) where status = 'active' and deleted_at is null;

create table public.profile_training_days (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    profile_id uuid not null,
    weekday smallint not null check (weekday between 1 and 7),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, profile_id) references public.profiles(user_id, id) on delete cascade
);
create unique index profile_training_days_active_unique_idx
    on public.profile_training_days (user_id, profile_id, weekday) where deleted_at is null;

create table public.profile_equipment (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    profile_id uuid not null,
    equipment text not null check (equipment in ('fullGym', 'dumbbells', 'bodyweight', 'cardio')),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, profile_id) references public.profiles(user_id, id) on delete cascade
);
create unique index profile_equipment_active_unique_idx
    on public.profile_equipment (user_id, profile_id, equipment) where deleted_at is null;

create table public.profile_activity_preferences (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    profile_id uuid not null,
    preference_kind text not null check (preference_kind in ('conditioning', 'sport')),
    preference_value text not null check (length(preference_value) between 1 and 80),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, profile_id) references public.profiles(user_id, id) on delete cascade
);
create unique index profile_activity_preferences_active_unique_idx
    on public.profile_activity_preferences (user_id, profile_id, preference_kind, preference_value) where deleted_at is null;

create table public.goal_muscle_priorities (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    goal_cycle_id uuid not null,
    muscle_region text not null,
    priority text not null check (priority in ('maintain', 'prioritize', 'highPriority')),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, goal_cycle_id) references public.goal_cycles(user_id, id) on delete cascade
);
create unique index goal_muscle_priorities_active_unique_idx
    on public.goal_muscle_priorities (user_id, goal_cycle_id, muscle_region) where deleted_at is null;

create table public.plan_revisions (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    goal_cycle_id uuid not null,
    source text not null check (source in ('initial', 'weeklyReview', 'manual', 'anatomyGoal')),
    effective_date date not null,
    goal_type text not null check (goal_type in ('cut', 'bulk')),
    training_calories integer not null check (training_calories between 800 and 10000),
    training_protein_grams integer not null check (training_protein_grams between 0 and 1000),
    training_carbs_grams integer not null check (training_carbs_grams between 0 and 2000),
    training_fat_grams integer not null check (training_fat_grams between 0 and 1000),
    rest_calories integer not null check (rest_calories between 800 and 10000),
    rest_protein_grams integer not null check (rest_protein_grams between 0 and 1000),
    rest_carbs_grams integer not null check (rest_carbs_grams between 0 and 2000),
    rest_fat_grams integer not null check (rest_fat_grams between 0 and 1000),
    target_weekly_change_pounds numeric(7,3) not null,
    daily_step_target integer not null check (daily_step_target between 0 and 50000),
    weekly_cardio_minutes integer not null check (weekly_cardio_minutes between 0 and 2000),
    rationale text not null default '',
    policy_version integer not null default 1,
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, goal_cycle_id) references public.goal_cycles(user_id, id) on delete cascade
);
create index plan_revisions_goal_effective_idx on public.plan_revisions (user_id, goal_cycle_id, effective_date desc);

create table public.workout_programs (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    goal_cycle_id uuid not null,
    profile_id uuid not null,
    effective_date date not null,
    policy_version integer not null,
    catalog_version text not null,
    model_name text not null,
    provider_request_id text,
    request_hash text not null check (length(request_hash) = 64),
    split_id text not null,
    split_name text not null,
    rationale text not null default '',
    source_ids text[] not null default '{}',
    training_weekdays smallint[] not null default '{}',
    is_active boolean not null default true,
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, goal_cycle_id) references public.goal_cycles(user_id, id) on delete cascade,
    foreign key (user_id, profile_id) references public.profiles(user_id, id) on delete cascade
);
create unique index workout_programs_one_active_goal_idx
    on public.workout_programs (user_id, goal_cycle_id) where is_active and deleted_at is null;

create table public.workout_program_sessions (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    program_id uuid not null,
    local_key text not null,
    title text not null,
    session_order integer not null check (session_order >= 0),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, program_id) references public.workout_programs(user_id, id) on delete cascade
);
create unique index workout_program_sessions_key_idx
    on public.workout_program_sessions (user_id, program_id, local_key) where deleted_at is null;

create table public.workout_program_exercises (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    program_session_id uuid not null,
    slot_id text not null,
    catalog_exercise_id text not null references public.exercise_catalog(id),
    title text not null,
    category text not null,
    detail text not null default '',
    exercise_order integer not null check (exercise_order >= 0),
    estimated_minutes integer not null check (estimated_minutes between 0 and 180),
    prescribed_sets integer not null check (prescribed_sets between 0 and 20),
    minimum_reps integer not null check (minimum_reps between 0 and 200),
    maximum_reps integer not null check (maximum_reps between 0 and 200 and maximum_reps >= minimum_reps),
    load_basis text not null check (load_basis in ('total', 'perHand', 'bodyweight', 'none')),
    progression_increment_pounds numeric(6,2) not null default 0,
    selection_reason text not null default '',
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, program_session_id) references public.workout_program_sessions(user_id, id) on delete cascade
);
create index workout_program_exercises_session_order_idx on public.workout_program_exercises (user_id, program_session_id, exercise_order);

create table public.workout_program_substitutions (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    program_exercise_id uuid not null,
    catalog_exercise_id text not null references public.exercise_catalog(id),
    substitution_order integer not null check (substitution_order >= 0),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, program_exercise_id) references public.workout_program_exercises(user_id, id) on delete cascade
);

create table public.schedule_items (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    goal_cycle_id uuid not null,
    program_session_id uuid,
    plan_revision_id uuid,
    local_day date not null,
    time_zone text not null,
    item_type text not null check (item_type in ('strength', 'conditioning', 'steps', 'rest')),
    title text not null default '',
    target_value numeric(9,2),
    target_unit text,
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, goal_cycle_id) references public.goal_cycles(user_id, id) on delete cascade,
    foreign key (user_id, program_session_id) references public.workout_program_sessions(user_id, id) on delete set null (program_session_id),
    foreign key (user_id, plan_revision_id) references public.plan_revisions(user_id, id) on delete set null (plan_revision_id)
);
create index schedule_items_calendar_idx on public.schedule_items (user_id, local_day, item_type) where deleted_at is null;

create table public.workout_sessions (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    goal_cycle_id uuid not null,
    schedule_item_id uuid,
    program_session_id uuid,
    local_day date not null,
    time_zone text not null,
    title text not null,
    logging_mode text not null default 'full' check (logging_mode in ('quick', 'full', 'externalConfirmed')),
    started_at timestamptz not null,
    completed_at timestamptz,
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, goal_cycle_id) references public.goal_cycles(user_id, id) on delete cascade,
    foreign key (user_id, schedule_item_id) references public.schedule_items(user_id, id) on delete set null (schedule_item_id),
    foreign key (user_id, program_session_id) references public.workout_program_sessions(user_id, id) on delete set null (program_session_id)
);
create index workout_sessions_calendar_idx on public.workout_sessions (user_id, local_day desc) where deleted_at is null;

create table public.workout_exercise_logs (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    workout_session_id uuid not null,
    program_exercise_id uuid,
    catalog_exercise_id text,
    item_key text not null,
    title text not null,
    exercise_order integer not null check (exercise_order >= 0),
    prescribed_sets integer not null check (prescribed_sets between 0 and 20),
    minimum_reps integer not null check (minimum_reps between 0 and 200),
    maximum_reps integer not null check (maximum_reps between 0 and 200),
    load_basis text not null check (load_basis in ('total', 'perHand', 'bodyweight', 'none')),
    progression_increment_pounds numeric(6,2) not null default 0,
    status text not null check (status in ('done', 'missed')),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, workout_session_id) references public.workout_sessions(user_id, id) on delete cascade,
    foreign key (user_id, program_exercise_id) references public.workout_program_exercises(user_id, id) on delete set null (program_exercise_id),
    foreign key (catalog_exercise_id) references public.exercise_catalog(id) on delete set null
);

create table public.workout_set_logs (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    exercise_log_id uuid not null,
    set_index integer not null check (set_index between 0 and 30),
    reps integer not null check (reps between 0 and 500),
    load_pounds numeric(8,2) not null check (load_pounds between 0 and 3000),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, exercise_log_id) references public.workout_exercise_logs(user_id, id) on delete cascade
);
create unique index workout_set_logs_active_set_idx on public.workout_set_logs (user_id, exercise_log_id, set_index) where deleted_at is null;

create table public.workout_item_completions (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    goal_cycle_id uuid not null,
    workout_session_id uuid,
    local_day date not null,
    time_zone text not null,
    item_key text not null,
    workout_title text not null,
    item_title text not null,
    status text not null check (status in ('done', 'missed')),
    completed_at timestamptz not null,
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, goal_cycle_id) references public.goal_cycles(user_id, id) on delete cascade,
    foreign key (user_id, workout_session_id) references public.workout_sessions(user_id, id) on delete set null (workout_session_id)
);

create table public.exercise_substitution_preferences (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    original_exercise_id text not null references public.exercise_catalog(id),
    replacement_exercise_id text not null references public.exercise_catalog(id),
    use_count integer not null default 1 check (use_count >= 0),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id)
);
create unique index exercise_substitution_preferences_active_idx
    on public.exercise_substitution_preferences (user_id, original_exercise_id) where deleted_at is null;

create table public.manual_activity_logs (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    goal_cycle_id uuid,
    local_day date not null,
    time_zone text not null,
    activity_type text not null,
    steps integer check (steps between 0 and 100000),
    minutes numeric(7,2) check (minutes between 0 and 1440),
    distance_miles numeric(9,3) check (distance_miles between 0 and 1000),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, goal_cycle_id) references public.goal_cycles(user_id, id) on delete set null (goal_cycle_id)
);

create table public.nutrition_days (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    goal_cycle_id uuid,
    local_day date not null,
    time_zone text not null,
    status text not null default 'open' check (status in ('open', 'finished')),
    finished_at timestamptz,
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, goal_cycle_id) references public.goal_cycles(user_id, id) on delete set null (goal_cycle_id)
);
create unique index nutrition_days_active_day_idx on public.nutrition_days (user_id, local_day) where deleted_at is null;

create table public.food_entries (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    nutrition_day_id uuid,
    logged_at timestamptz not null,
    local_day date not null,
    time_zone text not null,
    name text not null check (length(name) between 1 and 240),
    source text not null check (source in ('manual', 'photo', 'barcode', 'text')),
    calories integer not null check (calories between 0 and 20000),
    protein_grams numeric(8,2) not null check (protein_grams between 0 and 2000),
    carbs_grams numeric(8,2) not null check (carbs_grams between 0 and 4000),
    fat_grams numeric(8,2) not null check (fat_grams between 0 and 2000),
    serving_amount numeric(9,3),
    serving_unit text,
    serving_description text not null default '',
    notes text not null default '',
    provider_id text,
    provider_name text,
    was_confirmed boolean not null default true check (was_confirmed),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, nutrition_day_id) references public.nutrition_days(user_id, id) on delete set null (nutrition_day_id)
);
create index food_entries_calendar_idx on public.food_entries (user_id, local_day, logged_at) where deleted_at is null;

create table public.weight_logs (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    goal_cycle_id uuid,
    measured_at timestamptz not null,
    local_day date not null,
    time_zone text not null,
    weight_pounds numeric(7,2) not null check (weight_pounds between 50 and 1000),
    source_name text,
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, goal_cycle_id) references public.goal_cycles(user_id, id) on delete set null (goal_cycle_id)
);
create index weight_logs_goal_date_idx on public.weight_logs (user_id, goal_cycle_id, measured_at desc) where deleted_at is null;

create table public.body_checkins (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    goal_cycle_id uuid,
    weight_log_id uuid,
    checked_in_at timestamptz not null,
    local_day date not null,
    time_zone text not null,
    weight_pounds numeric(7,2) check (weight_pounds between 50 and 1000),
    notes text not null default '',
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, goal_cycle_id) references public.goal_cycles(user_id, id) on delete set null (goal_cycle_id),
    foreign key (user_id, weight_log_id) references public.weight_logs(user_id, id) on delete set null (weight_log_id)
);

create table public.body_measurements (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    body_checkin_id uuid not null,
    measurement_kind text not null check (measurement_kind in ('chest', 'waist', 'hips', 'arm', 'thigh')),
    value_inches numeric(7,2) not null check (value_inches between 1 and 200),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, body_checkin_id) references public.body_checkins(user_id, id) on delete cascade
);
create unique index body_measurements_active_kind_idx on public.body_measurements (user_id, body_checkin_id, measurement_kind) where deleted_at is null;

create table public.daily_checkins (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    goal_cycle_id uuid,
    local_day date not null,
    time_zone text not null,
    energy_level integer not null check (energy_level between 1 and 5),
    note text not null default '',
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, goal_cycle_id) references public.goal_cycles(user_id, id) on delete set null (goal_cycle_id)
);
create unique index daily_checkins_active_day_idx on public.daily_checkins (user_id, local_day) where deleted_at is null;

create table public.progress_scores (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    goal_cycle_id uuid not null,
    plan_revision_id uuid,
    source_device_id uuid,
    local_day date not null,
    time_zone text not null,
    policy_version integer not null,
    evidence_start_date date not null,
    evidence_end_date date not null,
    physical_outcome_progress numeric(7,4) not null check (physical_outcome_progress between 0 and 1),
    execution_progress numeric(7,4) not null check (execution_progress between 0 and 1),
    performance_progress numeric(7,4) not null check (performance_progress between 0 and 1),
    raw_combined_progress numeric(7,4) not null check (raw_combined_progress between 0 and 1.5),
    combined_progress numeric(7,4) not null check (combined_progress between 0 and 1),
    is_provisional boolean not null,
    confidence text not null check (confidence in ('low', 'medium', 'high')),
    has_device_only_evidence boolean not null default false,
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, goal_cycle_id) references public.goal_cycles(user_id, id) on delete cascade,
    foreign key (user_id, plan_revision_id) references public.plan_revisions(user_id, id) on delete set null (plan_revision_id)
);
create unique index progress_scores_active_day_idx on public.progress_scores (user_id, goal_cycle_id, local_day, policy_version) where deleted_at is null;

create table public.weekly_reviews (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    goal_cycle_id uuid not null,
    period_start date not null,
    period_end date not null,
    observed_weekly_change_pounds numeric(7,3),
    target_weekly_change_pounds numeric(7,3) not null,
    logging_coverage numeric(7,4) not null,
    calorie_adherence numeric(7,4) not null,
    protein_adherence numeric(7,4) not null,
    training_adherence numeric(7,4) not null,
    activity_adherence numeric(7,4),
    confidence text not null check (confidence in ('low', 'medium', 'high')),
    recommendation text not null,
    decision text not null default 'pending' check (decision in ('pending', 'applied', 'dismissed')),
    proposed_calorie_delta integer not null default 0,
    proposed_step_delta integer not null default 0,
    title text not null,
    detail text not null,
    decided_at timestamptz,
    applied_revision_id uuid,
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, goal_cycle_id) references public.goal_cycles(user_id, id) on delete cascade,
    foreign key (user_id, applied_revision_id) references public.plan_revisions(user_id, id) on delete set null (applied_revision_id)
);
create unique index weekly_reviews_active_period_idx on public.weekly_reviews (user_id, goal_cycle_id, period_start, period_end) where deleted_at is null;

create table public.plan_adjustments (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    goal_cycle_id uuid not null,
    signature text not null,
    effective_date date not null,
    applied_at timestamptz,
    adjustment_kind text not null,
    decision text not null check (decision in ('accepted', 'dismissed', 'applied')),
    title text not null,
    evidence text not null,
    proposed_change text not null,
    current_session_minutes integer,
    proposed_session_minutes integer,
    from_weekday smallint,
    to_weekday smallint,
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, goal_cycle_id) references public.goal_cycles(user_id, id) on delete cascade
);
create unique index plan_adjustments_active_signature_idx on public.plan_adjustments (user_id, goal_cycle_id, signature) where deleted_at is null;

create table public.achievements (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    goal_cycle_id uuid,
    achievement_key text not null,
    awarded_at timestamptz not null,
    points integer not null check (points >= 0),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, goal_cycle_id) references public.goal_cycles(user_id, id) on delete set null (goal_cycle_id)
);
create unique index achievements_active_key_idx on public.achievements (user_id, achievement_key) where deleted_at is null;

create table public.app_devices (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    installation_id uuid not null,
    platform text not null default 'ios',
    app_version text not null,
    schema_version integer not null default 2 check (schema_version > 0),
    sync_cursors jsonb not null default '{}'::jsonb,
    last_seen_at timestamptz not null default now(),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    unique (user_id, id),
    unique (user_id, installation_id)
);

create table public.diagnostic_events (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    device_id uuid,
    category text not null check (category in ('sync', 'plan_generation', 'migration', 'service')),
    error_code text not null check (length(error_code) between 1 and 100),
    operation text not null check (length(operation) between 1 and 100),
    retry_count integer not null default 0 check (retry_count between 0 and 100),
    app_version text not null,
    metadata jsonb not null default '{}'::jsonb,
    expires_at timestamptz not null default (now() + interval '30 days'),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    server_updated_at timestamptz not null default now(), deleted_at timestamptz,
    schema_version integer not null default 2 check (schema_version > 0),
    unique (user_id, id),
    foreign key (user_id, device_id) references public.app_devices(user_id, id) on delete set null (device_id),
    check (jsonb_typeof(metadata) = 'object' and metadata - array['context']::text[] = '{}'::jsonb)
);

create table public.knowledge_sources (
    id text primary key,
    title text not null,
    source_url text not null,
    publisher text not null,
    evidence_type text not null,
    license text not null,
    attribution text not null,
    confidence numeric(4,3) not null check (confidence between 0 and 1),
    review_status text not null check (review_status in ('unreviewed', 'reviewed', 'rejected')),
    content_hash text,
    reviewed_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table public.knowledge_claims (
    id text primary key,
    source_id text not null references public.knowledge_sources(id) on delete cascade,
    claim text not null,
    goal_types text[] not null default '{}',
    experience_levels text[] not null default '{}',
    equipment text[] not null default '{}',
    routine_pattern text,
    evidence_type text not null,
    confidence numeric(4,3) not null check (confidence between 0 and 1),
    review_status text not null check (review_status in ('unreviewed', 'reviewed', 'rejected')),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
create index knowledge_claims_source_idx on public.knowledge_claims (source_id);

create table public.legacy_migration_errors (
    id bigint generated always as identity primary key,
    user_id uuid,
    record_id uuid,
    record_type text,
    error_code text not null,
    created_at timestamptz not null default now()
);

alter table public.plan_generation_jobs
    add column if not exists goal_cycle_id uuid,
    add column if not exists blueprint jsonb;
create index if not exists plan_generation_jobs_goal_idx on public.plan_generation_jobs (user_id, goal_cycle_id, created_at desc);

do $$
declare
    table_name text;
    sync_tables text[] := array[
        'profiles','goal_cycles','profile_training_days','profile_equipment','profile_activity_preferences',
        'goal_muscle_priorities','plan_revisions','workout_programs','workout_program_sessions',
        'workout_program_exercises','workout_program_substitutions','schedule_items','workout_sessions',
        'workout_exercise_logs','workout_set_logs','workout_item_completions','exercise_substitution_preferences',
        'manual_activity_logs','nutrition_days','food_entries','weight_logs','body_checkins','body_measurements',
        'daily_checkins','progress_scores','weekly_reviews','plan_adjustments','achievements','app_devices'
    ];
begin
    foreach table_name in array sync_tables loop
        execute format('alter table public.%I enable row level security', table_name);
        execute format('revoke all on public.%I from anon', table_name);
        execute format('grant select, insert, update, delete on public.%I to authenticated', table_name);
        execute format('create policy %I on public.%I for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id)', table_name || '_private', table_name);
        execute format('create index %I on public.%I (user_id, server_updated_at, id)', table_name || '_sync_idx', table_name);
        execute format('create trigger %I before insert or update on public.%I for each row execute function public.recon_set_server_updated_at()', table_name || '_server_time', table_name);
    end loop;
end $$;

do $$
declare table_name text;
begin
    foreach table_name in array array['plan_revisions','workout_programs','workout_program_sessions','workout_program_exercises','workout_program_substitutions','achievements'] loop
        execute format('create trigger %I before update on public.%I for each row execute function public.recon_reject_immutable_update()', table_name || '_immutable', table_name);
    end loop;
end $$;
create trigger workout_sessions_completed_lock before update on public.workout_sessions
for each row execute function public.recon_lock_completed_session();

alter table public.diagnostic_events enable row level security;
revoke all on public.diagnostic_events from anon, authenticated;
grant insert on public.diagnostic_events to authenticated;
create policy diagnostic_events_insert_owned on public.diagnostic_events
for insert to authenticated with check ((select auth.uid()) = user_id);

alter table public.knowledge_sources enable row level security;
alter table public.knowledge_claims enable row level security;
alter table public.legacy_migration_errors enable row level security;
revoke all on public.knowledge_sources from anon, authenticated;
revoke all on public.knowledge_claims from anon, authenticated;
revoke all on public.legacy_migration_errors from anon, authenticated;

create or replace function public.recon_purge_expired_sync_data()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare table_name text;
begin
    delete from public.diagnostic_events where expires_at < now();
    foreach table_name in array array[
        'profile_training_days','profile_equipment','profile_activity_preferences','goal_muscle_priorities',
        'schedule_items','workout_set_logs','workout_exercise_logs','workout_sessions','workout_item_completions',
        'exercise_substitution_preferences','manual_activity_logs','food_entries','nutrition_days','weight_logs',
        'body_measurements','body_checkins','daily_checkins','progress_scores','weekly_reviews','plan_adjustments',
        'achievements','workout_program_substitutions','workout_program_exercises','workout_program_sessions',
        'workout_programs','plan_revisions','goal_cycles','profiles'
    ] loop
        execute format(
            'delete from public.%I r where r.deleted_at < now() - interval ''90 days'' and not exists (' ||
            'select 1 from public.app_devices d where d.user_id = r.user_id and d.deleted_at is null ' ||
            'and d.last_seen_at >= now() - interval ''90 days'' ' ||
            'and coalesce(split_part(d.sync_cursors ->> %L, ''|'', 1)::timestamptz, ''-infinity''::timestamptz) < r.server_updated_at)',
            table_name, table_name
        );
    end loop;
end;
$$;
revoke all on function public.recon_purge_expired_sync_data() from public, anon, authenticated;

commit;
