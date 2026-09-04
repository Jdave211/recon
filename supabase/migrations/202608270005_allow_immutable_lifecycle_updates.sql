begin;

create or replace function public.recon_reject_immutable_update()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
    old_content jsonb;
    new_content jsonb;
begin
    old_content := to_jsonb(old) - array['server_updated_at','updated_at','deleted_at']::text[];
    new_content := to_jsonb(new) - array['server_updated_at','updated_at','deleted_at']::text[];
    if tg_table_name = 'workout_programs' then
        old_content := old_content - 'is_active';
        new_content := new_content - 'is_active';
    end if;
    if new_content = old_content then
        return new;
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
       and (to_jsonb(new) - array['server_updated_at','updated_at','deleted_at']::text[])
           <> (to_jsonb(old) - array['server_updated_at','updated_at','deleted_at']::text[]) then
        raise exception 'Completed workout sessions are immutable';
    end if;
    return new;
end;
$$;

commit;
