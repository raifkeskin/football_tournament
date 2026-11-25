-- Kulüp bağlantısı: alt takımı ana takıma bağlama / kaldırma (RPC).
-- Yetki: admin ya da alt takımın oynadığı bir turnuvanın kurucusu; kapı
-- sub_teams_on() (kapalıyken yalnız admin). Tek kademe: ana takım başka
-- bir takımın alt takımı olamaz, alt takımın kendi alt takımı olamaz.
-- Yalnız yeni fonksiyonlar; mevcut veri / eski sürüm etkilenmez.
-- Geri alma: supabase/manual/rollback_20261125180000_sub_teams_link.sql
-- Dosyada begin/commit yok.

create or replace function public.can_link_team(p_team uuid)
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select public.sub_teams_on() and (
    public.is_admin() or exists (
      select 1 from public.season_teams st
        join public.seasons s on s.id = st.season_id
        join public.league_owners o on o.league_id = s.league_id
       where st.team_id = p_team and o.user_id = auth.uid()))
$$;

grant execute on function public.can_link_team(uuid) to authenticated;

create or replace function public.team_parent_set(
  p_team uuid, p_parent uuid, p_category text)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_cat text := upper(trim(coalesce(p_category, '')));
begin
  if not public.can_link_team(p_team) then
    raise exception 'Bu takımı bağlama yetkin yok.';
  end if;
  if p_team = p_parent then
    raise exception 'Takım kendine bağlanamaz.';
  end if;
  if v_cat !~ '^U[0-9]{1,2}$' then
    raise exception 'Kategori U ve yaş olmalı (ör. U19).';
  end if;
  if exists (select 1 from public.team_parents where team_id = p_parent) then
    raise exception 'Seçilen takım zaten bir kulübün alt takımı.';
  end if;
  if exists (select 1 from public.team_parents where parent_team_id = p_team) then
    raise exception 'Bu takımın kendi alt takımları var; alt takım yapılamaz.';
  end if;
  insert into public.team_parents (team_id, parent_team_id, category)
  values (p_team, p_parent, v_cat)
  on conflict (team_id) do update
    set parent_team_id = excluded.parent_team_id,
        category = excluded.category;
end;
$$;

create or replace function public.team_parent_remove(p_team uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
begin
  if not public.can_link_team(p_team) then
    raise exception 'Bu takımın bağlantısını kaldırma yetkin yok.';
  end if;
  delete from public.team_parents where team_id = p_team;
end;
$$;

revoke all on function public.team_parent_set(uuid, uuid, text) from public, anon;
revoke all on function public.team_parent_remove(uuid) from public, anon;
grant execute on function public.team_parent_set(uuid, uuid, text) to authenticated;
grant execute on function public.team_parent_remove(uuid) to authenticated;

-- Demo U kategorisi sezonlarına en erken doğum yılı (U19 → 2008, U15 →
-- 2012). youth_demo_reset() sonrası yeniden: select public.youth_demo_rules();
create or replace function public.youth_demo_rules()
returns integer
language sql
security definer
set search_path to ''
as $$
  with u as (
    update public.seasons s
       set age_rules = jsonb_build_object(
             'player_min_year',
             extract(year from current_date)::int
               - substring(s.subtitle from '^U([0-9]+)')::int + 1,
             'quotas', '[]'::jsonb)
     where s.league_id in ('d0000000-0000-4000-8000-0000000000c1',
                           'd0000000-0000-4000-8000-0000000000b1')
       and s.subtitle ~ '^U[0-9]+'
    returning 1)
  select count(*)::int from u
$$;

revoke all on function public.youth_demo_rules() from public, anon, authenticated;

select public.youth_demo_rules();
