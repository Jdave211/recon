begin;

create or replace function public.recon_purge_expired_sync_data()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    table_name text;
    tombstone_tables text[] := array[
        'profile_training_days','profile_equipment','profile_activity_preferences','goal_muscle_priorities',
        'schedule_items','workout_set_logs','workout_exercise_logs','workout_sessions','workout_item_completions',
        'exercise_substitution_preferences','manual_activity_logs','food_entries','nutrition_days','weight_logs',
        'body_measurements','body_checkins','daily_checkins','progress_scores','weekly_reviews','plan_adjustments',
        'achievements','workout_program_substitutions','workout_program_exercises','workout_program_sessions',
        'workout_programs','plan_revisions','goal_cycles','profiles'
    ];
begin
    delete from public.diagnostic_events where expires_at < now();

    foreach table_name in array tombstone_tables loop
        execute format(
            'delete from public.%I r where r.deleted_at < now() - interval ''90 days'' and not exists (' ||
            'select 1 from public.app_devices d where d.user_id = r.user_id and d.deleted_at is null ' ||
            'and d.last_seen_at >= now() - interval ''90 days'' ' ||
            'and coalesce(split_part(d.sync_cursors ->> %L, ''|'', 1)::timestamptz, ''-infinity''::timestamptz) < r.server_updated_at)',
            table_name,
            table_name
        );
    end loop;
end;
$$;

create or replace function public.recon_try_decode_program(value text)
returns jsonb
language plpgsql
stable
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
stable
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

revoke all on function public.recon_purge_expired_sync_data() from public, anon, authenticated;
revoke all on function public.recon_try_decode_program(text) from public, anon, authenticated;
revoke all on function public.recon_legacy_payload_is_well_formed(jsonb) from public, anon, authenticated;

commit;
