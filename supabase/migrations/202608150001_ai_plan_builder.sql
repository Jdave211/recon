create table if not exists public.exercise_catalog (
    id text primary key,
    name text not null,
    category text not null,
    equipment text not null,
    difficulty text,
    movement_pattern text,
    exercise_family text,
    primary_muscles text[] not null default '{}',
    secondary_muscles text[] not null default '{}',
    instructions text not null default '',
    local_image_names text[] not null default '{}',
    source text not null,
    license text not null,
    attribution text not null,
    plan_eligible boolean not null default false,
    quality_score double precision not null default 0,
    review_status text not null default 'unreviewed'
        check (review_status in ('unreviewed', 'reviewed', 'rejected')),
    catalog_version text not null,
    updated_at timestamptz not null default now()
);

create index if not exists exercise_catalog_plan_candidates_idx
    on public.exercise_catalog (catalog_version, movement_pattern, equipment, quality_score desc)
    where plan_eligible and review_status = 'reviewed';

alter table public.exercise_catalog enable row level security;
revoke all on public.exercise_catalog from anon;
revoke insert, update, delete on public.exercise_catalog from authenticated;
grant select on public.exercise_catalog to authenticated;

drop policy if exists "authenticated users can read reviewed exercise catalog" on public.exercise_catalog;
create policy "authenticated users can read reviewed exercise catalog"
    on public.exercise_catalog
    for select
    to authenticated
    using (plan_eligible and review_status = 'reviewed');

create table if not exists public.plan_generation_jobs (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    profile_id uuid not null,
    request_hash text not null check (length(request_hash) = 64),
    status text not null default 'queued'
        check (status in ('queued', 'running', 'completed', 'failed')),
    attempt_count integer not null default 0 check (attempt_count >= 0),
    model text,
    used_fallback boolean not null default false,
    latency_ms integer,
    provider_request_id text,
    sanitized_error_category text,
    result jsonb,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    completed_at timestamptz,
    unique (user_id, request_hash)
);

create index if not exists plan_generation_jobs_user_updated_idx
    on public.plan_generation_jobs (user_id, updated_at desc);

create index if not exists plan_generation_jobs_monitoring_idx
    on public.plan_generation_jobs (status, created_at desc, used_fallback);

alter table public.plan_generation_jobs enable row level security;
revoke all on public.plan_generation_jobs from anon;
revoke insert, update, delete on public.plan_generation_jobs from authenticated;
grant select on public.plan_generation_jobs to authenticated;

drop policy if exists "plan generation jobs are private" on public.plan_generation_jobs;
create policy "plan generation jobs are private"
    on public.plan_generation_jobs
    for select
    to authenticated
    using ((select auth.uid()) = user_id);

create or replace function public.recon_plan_job_identity_is_immutable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if new.id <> old.id
       or new.user_id <> old.user_id
       or new.profile_id <> old.profile_id
       or new.request_hash <> old.request_hash then
        raise exception 'Plan generation job identity is immutable';
    end if;
    new.updated_at = now();
    return new;
end;
$$;

drop trigger if exists plan_generation_job_identity on public.plan_generation_jobs;
create trigger plan_generation_job_identity
before update on public.plan_generation_jobs
for each row execute function public.recon_plan_job_identity_is_immutable();

update public.recon_records
set schema_version = greatest(schema_version, 1)
where record_type = 'workout_program';

create or replace function public.recon_prefer_newest_record()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if new.user_id <> old.user_id or new.id <> old.id or new.record_type <> old.record_type then
        raise exception 'Recon record identity is immutable';
    end if;

    if new.updated_at < old.updated_at then
        return old;
    end if;

    if old.record_type in ('plan_revision', 'workout_session', 'workout_program')
       and new.payload is distinct from old.payload then
        return old;
    end if;

    return new;
end;
$$;
