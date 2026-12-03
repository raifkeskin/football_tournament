begin;
alter table public.match_media drop column if exists drive_shared_at, drop column if exists drive_file_id;
commit;
