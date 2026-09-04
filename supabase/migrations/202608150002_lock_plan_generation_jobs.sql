revoke insert, update, delete on public.plan_generation_jobs from authenticated;

drop policy if exists "plan generation jobs are private" on public.plan_generation_jobs;
create policy "plan generation jobs are private"
    on public.plan_generation_jobs
    for select
    to authenticated
    using ((select auth.uid()) = user_id);
