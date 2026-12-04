-- Önemli Anlar (kurtarış, direk, kıl payı aut) için sezon ayarları — Faz 1.
--   seasons.ai_moments_enabled : maç bitince önemli anlar taransın (varsayılan kapalı)
--   seasons.has_commentary     : sezonun yayınlarında spiker var (tarama yolu:
--                                spikerli → önce ses; spikersiz → tüm maç görüntü+ses)
-- İkisini de yalnız admin değiştirir (mevcut seasons_ai_flags_guard genişletilir;
-- admin olmayanın değişikliği sessizce eski değerde kalır). Eski sürümler bu
-- sütunları hiç okumaz/göndermez: etkisi yok.
-- Geri alma: supabase/manual/rollback_20261129200000_ai_moments_settings.sql

alter table public.seasons
  add column if not exists ai_moments_enabled boolean not null default false,
  add column if not exists has_commentary boolean not null default false;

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
    new.ai_moments_enabled := false;
    new.has_commentary := false;
  else
    new.ai_esame_enabled := old.ai_esame_enabled;
    new.ai_clips_enabled := old.ai_clips_enabled;
    new.ai_moments_enabled := old.ai_moments_enabled;
    new.has_commentary := old.has_commentary;
  end if;
  return new;
end $function$;
