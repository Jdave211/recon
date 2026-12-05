alter table public.workout_programs
    add column program_key text not null default 'strengthBase',
    add column duration_weeks integer not null default 8 check (duration_weeks between 2 and 52),
    add column block_payload text not null default '';

alter table public.workout_program_exercises
    add column target_reps_in_reserve integer check (target_reps_in_reserve between 0 and 10),
    add column exercise_role text not null default 'support'
        check (exercise_role in ('anchor', 'support', 'signature'));

comment on column public.workout_programs.block_payload is
    'Base64-encoded GeneratedProgramBlock array. The normalized first-block rows remain queryable fallbacks.';
