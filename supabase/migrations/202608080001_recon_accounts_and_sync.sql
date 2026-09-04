create table if not exists public.recon_records (
    id uuid not null,
    user_id uuid not null references auth.users(id) on delete cascade,
    record_type text not null check (length(record_type) between 1 and 80),
    payload jsonb not null default '{}'::jsonb,
    schema_version integer not null default 1 check (schema_version > 0),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    deleted_at timestamptz,
    primary key (user_id, record_type, id)
);

create index if not exists recon_records_user_updated_idx
    on public.recon_records (user_id, updated_at desc);

create index if not exists recon_records_active_type_idx
    on public.recon_records (user_id, record_type, updated_at desc)
    where deleted_at is null;

alter table public.recon_records enable row level security;

revoke all on public.recon_records from anon;
grant select, insert, update, delete on public.recon_records to authenticated;

drop policy if exists "recon records are private" on public.recon_records;
create policy "recon records are private"
    on public.recon_records
    for all
    to authenticated
    using ((select auth.uid()) = user_id)
    with check ((select auth.uid()) = user_id);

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

    if old.record_type in ('plan_revision', 'workout_session')
       and new.payload is distinct from old.payload then
        return old;
    end if;

    return new;
end;
$$;

drop trigger if exists recon_records_prefer_newest on public.recon_records;
create trigger recon_records_prefer_newest
before update on public.recon_records
for each row execute function public.recon_prefer_newest_record();
