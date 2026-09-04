begin;

alter table public.progress_scores
    add constraint progress_scores_source_device_fk
    foreign key (user_id, source_device_id)
    references public.app_devices(user_id, id)
    on delete set null (source_device_id);

commit;
