-- 20261129200000_ai_moments_settings geri alma: koruma eski haline, sütunlar silinir.
begin;
create or replace function public.seasons_ai_flags_guard()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
begin
  if auth.uid() is null or public.is_admin() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.ai_esame_enabled := true;
    new.ai_clips_enabled := true;
  else
    new.ai_esame_enabled := old.ai_esame_enabled;
    new.ai_clips_enabled := old.ai_clips_enabled;
  end if;
  return new;
end $function$;
alter table public.seasons drop column if exists ai_moments_enabled, drop column if exists has_commentary;
commit;
