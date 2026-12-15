-- Kategori bazlı afiş tasarımı seçimi (2026-12-16).
-- leagues.poster_designs: { "<kategori>": { "on": ["template","cross"],
--   "def": "template", "tpl": "arena" } }
--   on  : pencerede görünen tasarımlar (boş/yok: hepsi, bugünkü gibi)
--   def : ilk sırada ve seçili gelen tasarım
--   tpl : bu kategorinin turnuva tasarımı (yoksa leagues.poster_template)
-- Kategoriler: match_day, match_result, fixture, results, standings, king,
-- team_result. Eski sürümler sütunu tanımaz, bütün tasarımları gösterir.
-- Yalnız ekleme. Geri alma: supabase/rollback/20261216120000_poster_designs_rollback.sql

alter table public.leagues
  add column if not exists poster_designs jsonb not null default '{}'::jsonb;

-- Afiş arka planı koruması kategori seçimini de kapsar (admin + kurucu).
create or replace function public.guard_league_poster_bg()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
begin
  if (new.poster_bg_url is distinct from old.poster_bg_url
      or new.poster_bgs is distinct from old.poster_bgs
      or new.poster_template is distinct from old.poster_template
      or new.poster_designs is distinct from old.poster_designs)
     and coalesce(auth.role(), '') in ('authenticated', 'anon')
     and not (public.is_admin() or public.owns_league(new.id)) then
    raise exception 'Afiş arka planını yalnızca admin ve kurucu başkan değiştirebilir.'
      using errcode = '42501';
  end if;
  return new;
end;
$function$;

-- Arena: puan durumu ve krallık yerleşimleri (yeni sürüm okur; eski sürüm
-- bilmediği yerleşimi yok sayar).
update public.poster_templates
set spec = jsonb_set(
  jsonb_set(spec, '{layouts,standings}', '{"post":[{"type":"head","rect":[0.07,0.035,0.86,0.17]},{"type":"table","rect":[0.06,0.215,0.88,0.665]},{"type":"brand","rect":[0.0,0.89,1.0,0.05]}],"story":[{"type":"head","rect":[0.07,0.05,0.86,0.14]},{"type":"table","rect":[0.06,0.205,0.88,0.67]},{"type":"brand","rect":[0.0,0.89,1.0,0.035]}]}'::jsonb),
  '{layouts,king}', '{"post":[{"type":"head","rect":[0.07,0.035,0.86,0.17]},{"type":"king","rect":[0.07,0.22,0.86,0.655]},{"type":"brand","rect":[0.0,0.89,1.0,0.05]}],"story":[{"type":"head","rect":[0.07,0.05,0.86,0.14]},{"type":"king","rect":[0.07,0.21,0.86,0.665]},{"type":"brand","rect":[0.0,0.89,1.0,0.035]}]}'::jsonb)
where key = 'arena';
