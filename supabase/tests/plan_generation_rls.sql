begin;
set local search_path = public, extensions;

select plan(5);

insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at)
values
  ('11111111-1111-1111-1111-111111111111', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'one@example.com', '', now(), now(), now()),
  ('22222222-2222-2222-2222-222222222222', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'two@example.com', '', now(), now(), now())
on conflict (id) do nothing;

insert into public.plan_generation_jobs (id, user_id, profile_id, request_hash)
values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-1111-1111-1111-111111111111', 'cccccccc-cccc-cccc-cccc-cccccccccccc', repeat('a', 64)),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', '22222222-2222-2222-2222-222222222222', 'dddddddd-dddd-dddd-dddd-dddddddddddd', repeat('b', 64));

set local role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);

select is(
  (select count(*)::integer from public.plan_generation_jobs where user_id = '11111111-1111-1111-1111-111111111111'),
  1,
  'a user can read an owned generation job'
);

select is(
  (select count(*)::integer from public.plan_generation_jobs where user_id = '22222222-2222-2222-2222-222222222222'),
  0,
  'another user generation jobs are invisible'
);

select throws_ok(
  $$insert into public.plan_generation_jobs (id, user_id, profile_id, request_hash)
    values (
      'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee',
      '11111111-1111-1111-1111-111111111111',
      'ffffffff-ffff-ffff-ffff-ffffffffffff',
      repeat('e', 64)
    )$$,
  '42501',
  null,
  'clients cannot create generation jobs directly'
);

select throws_ok(
  $$insert into public.plan_generation_jobs (id, user_id, profile_id, request_hash)
    values (
      '99999999-9999-9999-9999-999999999999',
      '22222222-2222-2222-2222-222222222222',
      'dddddddd-dddd-dddd-dddd-dddddddddddd',
      repeat('b', 64)
    )$$,
  '42501',
  null,
  'clients cannot create another user generation job'
);

select throws_ok(
  $$update public.plan_generation_jobs
    set status = 'completed'
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'$$,
  '42501',
  null,
  'clients cannot modify generation results'
);

select * from finish();
rollback;
