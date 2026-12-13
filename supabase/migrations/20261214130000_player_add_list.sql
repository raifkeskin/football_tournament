-- Futbolcu Ekle (tek ekran): takım seçmeden futbolcu listesi. Satırda
-- yetkilinin turnuvalarındaki (player_add_targets sezonları) takımı; yoksa
-- başka turnuvadaki son takımının turnuvası ya da boşta.
begin;
create or replace function public.player_add_list(
  p_q text default null,
  p_offset integer default 0,
  p_limit integer default 40)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_words text[];
  v_seasons uuid[];
  v_res jsonb;
begin
  if auth.uid() is null or not public.player_add_allowed() then
    raise exception 'Futbolcu ekleme yetkiniz yok.';
  end if;
  v_seasons := array(
    select distinct (e->>'season_id')::uuid
      from jsonb_array_elements(public.player_add_targets()) e);
  v_words := array_remove(regexp_split_to_array(
    public.tr_fold(trim(coalesce(p_q, ''))), '\s+'), '');

  with base as (
    select p.id, p.name, p.surname, p.birth_date, p.main_position, p.photo_url
      from public.players p
     where not exists (
             select 1 from unnest(v_words) w
              where position(w in public.tr_fold(p.name || ' ' || coalesce(p.surname, ''))) = 0)
  ), page as (
    select * from base
     order by name, surname
     offset greatest(p_offset, 0)
     limit least(greatest(p_limit, 1), 100)
  ), rows as (
    select pg.*,
           exists (select 1 from public.player_verifications v
                    where v.player_id = pg.id) as verified,
           cur.season_id, cur.team_id, cur.team_name, cur.team_logo, cur.team_color,
           case when cur.team_id is null then (
             select l.name
               from public.season_team_players o
               join public.seasons s on s.id = o.season_id
               join public.leagues l on l.id = s.league_id
              where o.player_id = pg.id and o.is_active
                and s.deleted_at is null
                and l.is_active is not false
                and coalesce(l.status, '') <> 'passive'
              order by s.season_year desc, l.name
              limit 1) end as other_league
      from page pg
      left join lateral (
        select o.season_id, o.team_id, t.name as team_name,
               t.logo_url as team_logo, t.first_color as team_color
          from public.season_team_players o
          join public.teams t on t.id = o.team_id
         where o.player_id = pg.id and o.is_active
           and o.season_id = any(v_seasons)
         order by t.name
         limit 1) cur on true
  )
  select jsonb_build_object(
    'total', (select count(*) from base),
    'rows', coalesce((select jsonb_agg(to_jsonb(r) order by r.name, r.surname)
                        from rows r), '[]'::jsonb))
  into v_res;
  return v_res;
end;
$function$;
revoke all on function public.player_add_list(text, integer, integer) from public, anon;
grant execute on function public.player_add_list(text, integer, integer) to authenticated;
commit;
