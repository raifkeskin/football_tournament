-- Yeni alt yaş takımı oluşturma: kulübün (ana takımın) adı + kategori,
-- logo ve renkleri kopyalanır, bağlanır; istenirse kategori sezonuna eklenir.
-- Yetki: can_link_team(ana takım) (admin ya da kulübün turnuvasının
-- kurucusu; kapı sub_teams_on). Sezona ekleme yalnız owns_season ise.
-- Yalnız yeni fonksiyon; mevcut veri / eski sürüm etkilenmez.
-- Geri alma: supabase/manual/rollback_20261125190000_sub_team_create.sql
-- Dosyada begin/commit yok.

create or replace function public.team_sub_create(
  p_parent uuid, p_category text, p_season uuid default null)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_cat text := upper(trim(coalesce(p_category, '')));
  v_team uuid;
  v_group uuid;
  v_added boolean := false;
  v_name text;
begin
  if not public.can_link_team(p_parent) then
    raise exception 'Bu kulübe alt takım ekleme yetkin yok.';
  end if;
  if v_cat !~ '^U[0-9]{1,2}$' then
    raise exception 'Kategori U ve yaş olmalı (ör. U19).';
  end if;
  if exists (select 1 from public.team_parents where team_id = p_parent) then
    raise exception 'Bu takım zaten bir kulübün alt takımı.';
  end if;
  if exists (select 1 from public.team_parents
              where parent_team_id = p_parent and category = v_cat) then
    raise exception 'Bu kulübün % takımı zaten var.', v_cat;
  end if;

  insert into public.teams (name, short_name, logo_url, first_color, second_color, jersey_style)
  select t.name || ' ' || v_cat, t.short_name, t.logo_url,
         t.first_color, t.second_color, t.jersey_style
    from public.teams t where t.id = p_parent
  returning id, name into v_team, v_name;
  if v_team is null then
    raise exception 'Kulüp bulunamadı.';
  end if;

  insert into public.team_parents (team_id, parent_team_id, category)
  values (v_team, p_parent, v_cat);

  if p_season is not null and public.owns_season(p_season) then
    -- Tek grup varsa o gruba.
    select case when count(*) = 1 then (array_agg(g.id))[1] end into v_group
      from public.groups g
     where g.season_id = p_season and g.deleted_at is null;
    insert into public.season_teams (season_id, team_id, group_id)
    values (p_season, v_team, v_group);
    v_added := true;
  end if;

  return jsonb_build_object('team_id', v_team, 'name', v_name, 'added', v_added);
end;
$$;

revoke all on function public.team_sub_create(uuid, text, uuid) from public, anon;
grant execute on function public.team_sub_create(uuid, text, uuid) to authenticated;
