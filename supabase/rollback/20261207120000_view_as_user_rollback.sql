-- Geri alma: Kullanıcı Gözünden Gör (20261207120000_view_as_user.sql).
-- Önce PostgREST'in istek öncesi fonksiyonu kapatılır, sonra nesneler silinir.
alter role authenticator reset pgrst.db_pre_request;
notify pgrst, 'reload config';

drop function if exists public.pgrst_pre_request();
drop function if exists public.view_as_stop(uuid);
drop function if exists public.view_as_start(uuid);
drop function if exists public.view_as_users();
drop table if exists public.view_as_log;
notify pgrst, 'reload schema';
