-- Futbol sezonu: 1 Temmuz – 30 Haziran. season_year başlangıç tarihinden
-- (Temmuz ve sonrası o yıl, öncesi bir önceki yıl); ad "2026/27 Sezonu".
-- Geri alma: rollback/sezon-2026-27/geri_al.sql
begin;

drop index if exists public.seasons_league_year_idx;
alter table public.seasons drop column season_year;
alter table public.seasons
  add column season_year integer
    generated always as (
      (extract(year from start_date)::integer
       - case when extract(month from start_date) < 7 then 1 else 0 end)
    ) stored;
create index seasons_league_year_idx on public.seasons (league_id, season_year);

create or replace function public.seasons_standard_name()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  y int := extract(year from new.start_date)::integer
           - case when extract(month from new.start_date) < 7 then 1 else 0 end;
begin
  new.name := y || '/' || lpad(((y + 1) % 100)::text, 2, '0') || ' Sezonu'
    || case when trim(coalesce(new.subtitle, '')) ~ '^(\+[0-9]+|[Uu][0-9]+)'
            then ' ' || trim(new.subtitle) else '' end;
  return new;
end;
$$;

-- Adları yeni kurala göre yeniden yaz (tetikleyici adı üretir).
update public.seasons set start_date = start_date;

commit;
