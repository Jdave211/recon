begin;

create or replace function public.recon_all_active_devices_acknowledged(
    owner_id uuid,
    table_key text,
    row_server_updated_at timestamptz
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select not exists (
        select 1
        from public.app_devices d
        where d.user_id = owner_id
          and d.deleted_at is null
          and d.last_seen_at >= now() - interval '90 days'
          and coalesce(
              nullif(split_part(d.sync_cursors ->> table_key, '|', 1), '')::timestamptz,
              '-infinity'::timestamptz
          ) < row_server_updated_at
    );
$$;

create or replace function public.recon_purge_expired_sync_data()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    delete from public.diagnostic_events where expires_at < now();

    delete from public.profile_training_days r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'profile_training_days', r.server_updated_at);
    delete from public.profile_equipment r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'profile_equipment', r.server_updated_at);
    delete from public.profile_activity_preferences r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'profile_activity_preferences', r.server_updated_at);
    delete from public.goal_muscle_priorities r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'goal_muscle_priorities', r.server_updated_at);
    delete from public.schedule_items r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'schedule_items', r.server_updated_at);
    delete from public.workout_set_logs r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'workout_set_logs', r.server_updated_at);
    delete from public.workout_exercise_logs r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'workout_exercise_logs', r.server_updated_at);
    delete from public.workout_sessions r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'workout_sessions', r.server_updated_at);
    delete from public.workout_item_completions r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'workout_item_completions', r.server_updated_at);
    delete from public.exercise_substitution_preferences r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'exercise_substitution_preferences', r.server_updated_at);
    delete from public.manual_activity_logs r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'manual_activity_logs', r.server_updated_at);
    delete from public.food_entries r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'food_entries', r.server_updated_at);
    delete from public.nutrition_days r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'nutrition_days', r.server_updated_at);
    delete from public.weight_logs r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'weight_logs', r.server_updated_at);
    delete from public.body_measurements r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'body_measurements', r.server_updated_at);
    delete from public.body_checkins r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'body_checkins', r.server_updated_at);
    delete from public.daily_checkins r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'daily_checkins', r.server_updated_at);
    delete from public.progress_scores r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'progress_scores', r.server_updated_at);
    delete from public.weekly_reviews r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'weekly_reviews', r.server_updated_at);
    delete from public.plan_adjustments r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'plan_adjustments', r.server_updated_at);
    delete from public.achievements r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'achievements', r.server_updated_at);
    delete from public.workout_program_substitutions r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'workout_program_substitutions', r.server_updated_at);
    delete from public.workout_program_exercises r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'workout_program_exercises', r.server_updated_at);
    delete from public.workout_program_sessions r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'workout_program_sessions', r.server_updated_at);
    delete from public.workout_programs r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'workout_programs', r.server_updated_at);
    delete from public.plan_revisions r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'plan_revisions', r.server_updated_at);
    delete from public.goal_cycles r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'goal_cycles', r.server_updated_at);
    delete from public.profiles r where r.deleted_at < now() - interval '90 days' and public.recon_all_active_devices_acknowledged(r.user_id, 'profiles', r.server_updated_at);
end;
$$;

revoke all on function public.recon_all_active_devices_acknowledged(uuid, text, timestamptz) from public, anon, authenticated;
revoke all on function public.recon_purge_expired_sync_data() from public, anon, authenticated;

commit;
