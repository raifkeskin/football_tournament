-- Yetki kapsamı sertleştirme (2026-12-29): kurucu / bölge sorumlusu elle
-- hazırlanmış bir istekle de başka turnuvaya kayıt yazamasın.
--
-- 1) match_rosters.league_id artık maçtan alınır (önceden istemcinin
--    gönderdiği değerdi; RLS owns_league(league_id) bu değere bakıyordu).
-- 2) matches: league_id sezondan alınır; grup başka sezona aitse reddedilir.
-- 3) season_teams / season_registrations: grup başka sezona aitse reddedilir.
-- Canlı veride uyumsuz kayıt yok (hepsi 0 kontrol edildi), mevcut akışlar
-- etkilenmez. Geri alma: rollback/admin-yetki-kapsam-2026-12-29/geri_al.sql

-- 1) Maç kadrosu: turnuva maçtan.
create or replace function public.match_rosters_scope_from_match()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  select coalesce(m.league_id, s.league_id)
    into new.league_id
    from public.matches m
    left join public.seasons s on s.id = m.season_id
   where m.id = new.match_id;
  return new;
end;
$$;

drop trigger if exists match_rosters_scope on public.match_rosters;
create trigger match_rosters_scope
  before insert or update of match_id, league_id on public.match_rosters
  for each row execute function public.match_rosters_scope_from_match();

-- 2) Maç: turnuva sezondan; grup aynı sezondan olmalı.
create or replace function public.matches_scope_consistency()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_league uuid;
  v_group_season uuid;
begin
  if new.season_id is not null then
    select s.league_id into v_league from public.seasons s
     where s.id = new.season_id;
    if v_league is not null then
      new.league_id := v_league;
    end if;
  end if;
  if new.group_id is not null and new.season_id is not null then
    select g.season_id into v_group_season from public.groups g
     where g.id = new.group_id;
    if v_group_season is distinct from new.season_id then
      raise exception 'Grup bu sezona ait değil.' using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists a_matches_scope_consistency on public.matches;
create trigger a_matches_scope_consistency
  before insert or update of league_id, season_id, group_id on public.matches
  for each row execute function public.matches_scope_consistency();

-- 3) Sezon takımı / kayıt: grup aynı sezondan olmalı.
create or replace function public.group_season_consistency()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_group_season uuid;
begin
  if new.group_id is not null then
    select g.season_id into v_group_season from public.groups g
     where g.id = new.group_id;
    if v_group_season is distinct from new.season_id then
      raise exception 'Grup bu sezona ait değil.' using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists a_season_teams_group_season on public.season_teams;
create trigger a_season_teams_group_season
  before insert or update of season_id, group_id on public.season_teams
  for each row execute function public.group_season_consistency();

drop trigger if exists a_season_registrations_group_season on public.season_registrations;
create trigger a_season_registrations_group_season
  before insert or update of season_id, group_id on public.season_registrations
  for each row execute function public.group_season_consistency();

revoke execute on function public.match_rosters_scope_from_match() from public, anon, authenticated;
revoke execute on function public.matches_scope_consistency() from public, anon, authenticated;
revoke execute on function public.group_season_consistency() from public, anon, authenticated;
