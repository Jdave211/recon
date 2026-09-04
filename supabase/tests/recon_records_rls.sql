begin;
set local search_path = public, extensions;
select plan(4);
insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at)
values
  ('11111111-1111-1111-1111-111111111111', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'one@example.com', '', now(), now(), now()),
  ('22222222-2222-2222-2222-222222222222', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'two@example.com', '', now(), now(), now())
on conflict (id) do nothing;
insert into public.recon_records (id, user_id, record_type, payload)
values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-1111-1111-1111-111111111111', 'food_entry', '{}'::jsonb),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', '22222222-2222-2222-2222-222222222222', 'food_entry', '{}'::jsonb)
on conflict do nothing;
set local role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);
select is((select count(*)::integer from public.recon_records), 1, 'legacy owner can read only their own row');
select is((select count(*)::integer from public.recon_records where user_id = '22222222-2222-2222-2222-222222222222'), 0, 'another user legacy rows are hidden');
select throws_ok($$insert into public.recon_records (id, user_id, record_type, payload) values ('cccccccc-cccc-cccc-cccc-cccccccccccc', '11111111-1111-1111-1111-111111111111', 'food_entry', '{}'::jsonb)$$, '42501', null, 'legacy writes are revoked');
select throws_ok($$update public.recon_records set payload = '{"changed":true}' where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'$$, '42501', null, 'legacy updates are revoked');
select * from finish();
rollback;
