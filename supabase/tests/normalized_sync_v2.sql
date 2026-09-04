begin;
set local search_path = public, extensions;
select plan(17);
create temporary table tap_output(result text) on commit drop;
grant insert, select on tap_output to authenticated;

insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at)
values
  ('11111111-1111-1111-1111-111111111111', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'one@example.com', '', now(), now(), now()),
  ('22222222-2222-2222-2222-222222222222', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'two@example.com', '', now(), now(), now())
on conflict (id) do nothing;

insert into public.app_devices (id,user_id,installation_id,app_version)
values
  ('41414141-4141-4141-4141-414141414141','11111111-1111-1111-1111-111111111111','41414141-4141-4141-4141-414141414141','test'),
  ('42424242-4242-4242-4242-424242424242','22222222-2222-2222-2222-222222222222','42424242-4242-4242-4242-424242424242','test');

insert into tap_output select results_eq(
  $$select c.relname::text from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname = any(array[
      'profiles','goal_cycles','profile_training_days','profile_equipment','profile_activity_preferences',
      'goal_muscle_priorities','plan_revisions','workout_programs','workout_program_sessions',
      'workout_program_exercises','workout_program_substitutions','schedule_items','workout_sessions',
      'workout_exercise_logs','workout_set_logs','workout_item_completions','exercise_substitution_preferences',
      'manual_activity_logs','nutrition_days','food_entries','weight_logs','body_checkins','body_measurements',
      'daily_checkins','progress_scores','weekly_reviews','plan_adjustments','achievements','app_devices',
      'diagnostic_events','knowledge_sources','knowledge_claims','legacy_migration_errors'
    ]) and not c.relrowsecurity order by c.relname$$,
  $$select null::text where false$$,
  'RLS is enabled on every normalized and backend-owned table'
);

set local role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);

insert into tap_output select lives_ok($$insert into public.profiles (id,user_id,biological_sex,age_years,height_inches) values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','11111111-1111-1111-1111-111111111111','male',28,70)$$, 'user can insert an owned profile');
insert into tap_output select throws_ok($$insert into public.profiles (id,user_id,biological_sex,age_years,height_inches) values ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','22222222-2222-2222-2222-222222222222','male',28,70)$$, '42501', null, 'user cannot insert another account profile');
insert into tap_output select is((select count(*)::integer from public.profiles where user_id='22222222-2222-2222-2222-222222222222'), 0, 'cross-account profiles are invisible');

insert into tap_output select lives_ok($$insert into public.goal_cycles (id,user_id,profile_id,goal_type,starting_weight_pounds,target_weight_pounds,plan_start_date) values ('cccccccc-cccc-cccc-cccc-cccccccccccc','11111111-1111-1111-1111-111111111111','aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','cut',200,180,current_date)$$, 'owned goal can reference owned profile');
insert into tap_output select throws_ok($$insert into public.goal_cycles (id,user_id,profile_id,goal_type,status,starting_weight_pounds,target_weight_pounds,plan_start_date) values ('dddddddd-dddd-dddd-dddd-dddddddddddd','11111111-1111-1111-1111-111111111111','bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','cut','abandoned',200,180,current_date)$$, '23503', null, 'composite parent reference rejects another user profile');
insert into tap_output select throws_ok($$insert into public.goal_cycles (id,user_id,profile_id,goal_type,starting_weight_pounds,target_weight_pounds,plan_start_date) values ('eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee','11111111-1111-1111-1111-111111111111','aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','bulk',180,190,current_date)$$, '23505', null, 'only one active goal is allowed');

insert into tap_output select lives_ok($$update public.profiles set age_years=29,updated_at=now()+interval '1 minute' where id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'$$, 'newer editable write is accepted');
insert into tap_output select lives_ok($$update public.profiles set age_years=20,updated_at=now()-interval '1 day' where id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'$$, 'stale write is ignored without destroying the newer row');
insert into tap_output select is((select age_years from public.profiles where id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'), 29, 'stale write preserves latest value');

insert into public.plan_revisions (id,user_id,goal_cycle_id,source,effective_date,goal_type,training_calories,training_protein_grams,training_carbs_grams,training_fat_grams,rest_calories,rest_protein_grams,rest_carbs_grams,rest_fat_grams,target_weekly_change_pounds,daily_step_target,weekly_cardio_minutes)
values ('ffffffff-ffff-ffff-ffff-ffffffffffff','11111111-1111-1111-1111-111111111111','cccccccc-cccc-cccc-cccc-cccccccccccc','initial',current_date,'cut',2200,180,220,65,2000,180,170,65,-1,8000,60);
insert into tap_output select throws_ok($$update public.plan_revisions set rationale='rewritten' where id='ffffffff-ffff-ffff-ffff-ffffffffffff'$$, 'P0001', null, 'accepted plan revisions are immutable');
insert into tap_output select lives_ok($$update public.plan_revisions set deleted_at=now(),updated_at=now() where id='ffffffff-ffff-ffff-ffff-ffffffffffff'$$, 'immutable plan revisions allow tombstone propagation');

insert into public.workout_sessions (id,user_id,goal_cycle_id,local_day,time_zone,title,started_at,completed_at)
values ('12121212-1212-1212-1212-121212121212','11111111-1111-1111-1111-111111111111','cccccccc-cccc-cccc-cccc-cccccccccccc',current_date,'UTC','Full body',now(),now());
insert into tap_output select throws_ok($$update public.workout_sessions set title='Changed' where id='12121212-1212-1212-1212-121212121212'$$, 'P0001', null, 'completed workout session is immutable');
insert into tap_output select lives_ok($$update public.workout_sessions set deleted_at=now(),updated_at=now() where id='12121212-1212-1212-1212-121212121212'$$, 'completed workout sessions allow tombstone propagation');

insert into public.workout_programs (id,user_id,goal_cycle_id,profile_id,effective_date,policy_version,catalog_version,model_name,request_hash,split_id,split_name,is_active)
values ('56565656-5656-5656-5656-565656565656','11111111-1111-1111-1111-111111111111','cccccccc-cccc-cccc-cccc-cccccccccccc','aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',current_date,2,'fixture','fixture',repeat('a',64),'full-body','Full body',true);
insert into tap_output select lives_ok($$update public.workout_programs set is_active=false,updated_at=now() where id='56565656-5656-5656-5656-565656565656'$$, 'accepted workout programs can be deactivated without mutating their payload');
insert into tap_output select throws_ok($$insert into public.progress_scores (id,user_id,goal_cycle_id,source_device_id,local_day,time_zone,policy_version,evidence_start_date,evidence_end_date,physical_outcome_progress,execution_progress,performance_progress,raw_combined_progress,combined_progress,is_provisional,confidence) values ('61616161-6161-6161-6161-616161616161','11111111-1111-1111-1111-111111111111','cccccccc-cccc-cccc-cccc-cccccccccccc','42424242-4242-4242-4242-424242424242',current_date,'UTC',2,current_date,current_date,0,0,0,0,0,true,'low')$$, '23503', null, 'progress evidence cannot reference another user device');

reset role;
delete from auth.users where id='11111111-1111-1111-1111-111111111111';
insert into tap_output select is((select count(*)::integer from public.goal_cycles where user_id='11111111-1111-1111-1111-111111111111'), 0, 'account deletion cascades normalized records');
select * from finish();
select * from tap_output;
rollback;
