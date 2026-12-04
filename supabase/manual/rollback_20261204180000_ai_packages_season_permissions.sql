-- 20261204180000_ai_packages_season_permissions geri alma: eski sezon
-- anahtarları göç öncesi hâline (yalnız elle kapatılanlar kapalı) döner,
-- gece görevi, fonksiyonlar ve tablolar silinir.
begin;
update public.seasons s
   set ai_esame_enabled = coalesce(st.overrides ->> 'esame', '') <> 'off',
       ai_clips_enabled = coalesce(st.overrides ->> 'clips', '') <> 'off'
  from (select s2.id, coalesce(x.overrides, '{}'::jsonb) as overrides
          from public.seasons s2
          left join public.season_ai_settings x on x.season_id = s2.id) st
 where s.id = st.id
   and (s.ai_esame_enabled is distinct from (coalesce(st.overrides ->> 'esame', '') <> 'off')
        or s.ai_clips_enabled is distinct from (coalesce(st.overrides ->> 'clips', '') <> 'off'));
select cron.unschedule('ai-sync-season-flags')
 where exists (select 1 from cron.job where jobname = 'ai-sync-season-flags');
drop function if exists public.ai_package_delete(uuid);
drop function if exists public.ai_packages_save(jsonb);
drop function if exists public.ai_packages_list();
drop function if exists public.ai_season_set_limit(uuid, numeric);
drop function if exists public.ai_season_set_override(uuid, text, text);
drop function if exists public.ai_season_set_package(uuid, uuid);
drop function if exists public.ai_season_state(uuid);
drop function if exists public.ai_admin_seasons(uuid);
drop function if exists public.ai_admin_leagues();
drop function if exists public.ai_sync_season_flags(uuid);
drop function if exists public.season_ai_features(uuid);
drop function if exists public.season_ai_check(uuid, text, numeric);
drop function if exists public.season_ai_spent(uuid, text);
drop function if exists public.season_ai_finished(uuid);
drop function if exists public.ai_purpose_feature(text);
drop function if exists public.ai_feature_keys();
drop table if exists public.season_ai_settings;
drop table if exists public.ai_packages;
notify pgrst, 'reload schema';
commit;
