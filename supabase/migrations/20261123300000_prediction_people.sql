-- Maç tahmini ("Kim kazanır?") verenler: yalnız admin, turnuvanın kurucu
-- başkanı ve haberin sezonunda (bölgesi varsa o bölgede) bölge sorumlusu.
create or replace function public.news_prediction_people(p_news_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_match uuid;
  v_season uuid;
  v_region uuid;
  v_league uuid;
begin
  select n.match_id, n.season_id, n.region_id, s.league_id
    into v_match, v_season, v_region, v_league
    from public.news n
    left join public.seasons s on s.id = n.season_id
   where n.id = p_news_id;

  if auth.uid() is null or not (
       public.is_admin()
       or (v_league is not null and public.owns_league(v_league))
       or exists (
            select 1 from public.region_owners ro
              join public.season_regions r on r.id = ro.region_id
             where ro.user_id = auth.uid()
               and r.season_id = v_season
               and (v_region is null or r.id = v_region))
     ) then
    raise exception 'Yalnız turnuva yetkilileri görebilir.';
  end if;

  if v_match is null then
    return '[]'::jsonb;
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'pick', mp.pick,
             'name', public.person_display_name(mp.user_id),
             'team', (select t.name
                        from public.players p
                        join public.season_team_players stp
                          on stp.player_id = p.id and stp.is_active is not false
                        join public.teams t on t.id = stp.team_id
                       where p.auth_uid = mp.user_id
                         and stp.season_id = v_season
                       limit 1),
             'at', mp.created_at)
           order by mp.created_at desc)
      from public.match_predictions mp
     where mp.match_id = v_match), '[]'::jsonb);
end;
$$;

revoke all on function public.news_prediction_people(uuid) from public, anon;
grant execute on function public.news_prediction_people(uuid) to authenticated;
