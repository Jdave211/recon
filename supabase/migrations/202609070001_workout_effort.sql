-- Optional: old logs remain unknown, never assumed to demonstrate spare capacity.
alter table public.workout_exercise_logs
    add column if not exists reported_reps_in_reserve integer
    check (reported_reps_in_reserve between 0 and 5);
