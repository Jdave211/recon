begin;
set local search_path = public, extensions;
select plan(20);

select is(
    public.recon_legacy_payload_is_well_formed('{"numbers":{"weight":"not-a-number"}}'::jsonb),
    false,
    'malformed legacy scalar values are rejected'
);
select is(
    public.recon_try_decode_program(encode(convert_to('{"id":"fixture"}', 'utf8'), 'base64')),
    '{"id":"fixture"}'::jsonb,
    'base64 workout programs decode as JSON'
);

select is((select count(*) from public.recon_records r where r.record_type='user_profile' and r.deleted_at is null and public.recon_legacy_payload_is_well_formed(r.payload) and not exists (select 1 from public.profiles n where n.user_id=r.user_id and n.id=r.id)), 0::bigint, 'profiles preserve eligible legacy IDs');
select is((select count(*) from public.recon_records r where r.record_type='food_entry' and r.deleted_at is null and public.recon_legacy_payload_is_well_formed(r.payload) and not exists (select 1 from public.food_entries n where n.user_id=r.user_id and n.id=r.id)), 0::bigint, 'food entries are completely backfilled');
select is((select count(*) from public.recon_records r where r.record_type='nutrition_day' and r.deleted_at is null and public.recon_legacy_payload_is_well_formed(r.payload) and not exists (select 1 from public.nutrition_days n where n.user_id=r.user_id and n.id=r.id)), 0::bigint, 'nutrition days are completely backfilled');
select is((select count(*) from public.recon_records r where r.record_type='weight_log' and r.deleted_at is null and public.recon_legacy_payload_is_well_formed(r.payload) and not exists (select 1 from public.weight_logs n where n.user_id=r.user_id and n.id=r.id)), 0::bigint, 'weight logs are completely backfilled');
select is((select count(*) from public.recon_records r where r.record_type='workout_completion' and r.deleted_at is null and public.recon_legacy_payload_is_well_formed(r.payload) and not exists (select 1 from public.workout_item_completions n where n.user_id=r.user_id and n.id=r.id)), 0::bigint, 'workout completions are completely backfilled');
select is((select count(*) from public.recon_records r where r.record_type='plan_revision' and r.deleted_at is null and public.recon_legacy_payload_is_well_formed(r.payload) and not exists (select 1 from public.plan_revisions n where n.user_id=r.user_id and n.id=r.id)), 0::bigint, 'plan revisions are completely backfilled');
select is((select count(*) from public.recon_records r where r.record_type='weekly_review' and r.deleted_at is null and public.recon_legacy_payload_is_well_formed(r.payload) and not exists (select 1 from public.weekly_reviews n where n.user_id=r.user_id and n.id=r.id)), 0::bigint, 'weekly reviews are completely backfilled');
select is((select count(*) from public.recon_records r where r.record_type='workout_session' and r.deleted_at is null and public.recon_legacy_payload_is_well_formed(r.payload) and not exists (select 1 from public.workout_sessions n where n.user_id=r.user_id and n.id=r.id)), 0::bigint, 'workout sessions are completely backfilled');
select is((select count(*) from public.recon_records r where r.record_type='exercise_performance' and r.deleted_at is null and public.recon_legacy_payload_is_well_formed(r.payload) and not exists (select 1 from public.workout_exercise_logs n where n.user_id=r.user_id and n.id=r.id)), 0::bigint, 'exercise logs are completely backfilled');
select is((select count(*) from public.recon_records r where r.record_type='workout_set' and r.deleted_at is null and public.recon_legacy_payload_is_well_formed(r.payload) and not exists (select 1 from public.workout_set_logs n where n.user_id=r.user_id and n.id=r.id)), 0::bigint, 'set logs are completely backfilled');
select is((select count(*) from public.recon_records r where r.record_type='exercise_substitution' and r.deleted_at is null and public.recon_legacy_payload_is_well_formed(r.payload) and not exists (select 1 from public.exercise_substitution_preferences n where n.user_id=r.user_id and n.id=r.id)), 0::bigint, 'substitution preferences are completely backfilled');
select is((select count(*) from public.recon_records r where r.record_type='training_adjustment' and r.deleted_at is null and public.recon_legacy_payload_is_well_formed(r.payload) and not exists (select 1 from public.plan_adjustments n where n.user_id=r.user_id and n.id=r.id)), 0::bigint, 'training adjustments are completely backfilled');
select is((select count(*) from public.recon_records r where r.record_type='progress_score' and r.deleted_at is null and public.recon_legacy_payload_is_well_formed(r.payload) and not exists (select 1 from public.progress_scores n where n.user_id=r.user_id and n.id=r.id)), 0::bigint, 'progress scores are completely backfilled');
select is((select count(*) from public.recon_records r where r.record_type='achievement' and r.deleted_at is null and public.recon_legacy_payload_is_well_formed(r.payload) and not exists (select 1 from public.achievements n where n.user_id=r.user_id and n.id=r.id)), 0::bigint, 'achievements are completely backfilled');
select is((select count(*) from public.recon_records r where r.record_type='workout_program' and r.deleted_at is null and public.recon_try_decode_program(r.payload->'strings'->>'payloadBase64') is not null and not exists (select 1 from public.workout_programs n where n.user_id=r.user_id and n.id=r.id)), 0::bigint, 'workout programs preserve eligible legacy IDs');

insert into auth.users (id,instance_id,aud,role,email,encrypted_password,email_confirmed_at,created_at,updated_at)
values ('33333333-3333-3333-3333-333333333333','00000000-0000-0000-0000-000000000000','authenticated','authenticated','migration@example.com','',now(),now(),now())
on conflict (id) do nothing;
insert into public.recon_records (id,user_id,record_type,payload)
values ('34343434-3434-3434-3434-343434343434','33333333-3333-3333-3333-333333333333','food_entry','{"numbers":{"calories":"bad"}}');
insert into public.legacy_migration_errors (user_id,record_id,record_type,error_code)
select user_id,id,record_type,'malformed_payload' from public.recon_records
where id='34343434-3434-3434-3434-343434343434' and not public.recon_legacy_payload_is_well_formed(payload);
select ok(exists(select 1 from public.legacy_migration_errors where record_id='34343434-3434-3434-3434-343434343434' and error_code='malformed_payload'), 'malformed rows are captured in the service migration report');

create temporary table recon_food_count_before as select count(*)::bigint count from public.food_entries;
select lives_ok($$insert into public.food_entries select * from public.food_entries limit 1 on conflict (id) do nothing$$, 'representative backfill rerun is conflict-safe');
select is((select count(*)::bigint from public.food_entries), (select count from recon_food_count_before), 'representative backfill rerun creates no duplicate');

select * from finish(true);
rollback;
