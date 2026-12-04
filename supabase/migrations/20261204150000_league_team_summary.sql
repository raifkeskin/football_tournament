-- Not 34: Yönetim Paneli › Takım Özeti. Takım takım kadro, uygulamada olan
-- (hesap), kimlik (mavi NFC / turuncu ibraz), sağlık/KVKK onayı (son onay
-- kayıtları ya da bu sezonun beyanı), fotoğraf izni, aktif cezalı; eksiklerin
-- adları (yalnız panel yetkilisine).
-- Görür: admin, kurucu (tamamı), bölge sorumlusu (kendi bölgeleri).
-- Geri alma: supabase/manual/rollback_20261204150000_league_team_summary.sql
begin;

create or replace function public.league_team_summary(p_season_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_league uuid;
  v_all boolean;
begin
  select league_id into v_league from public.seasons where id = p_season_id;
  if v_league is null then
    return '[]'::jsonb;
  end if;
  v_all := public.owns_season(p_season_id);
  if not v_all and not public.is_region_owner_of_league(v_league) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  return coalesce((
    with roster as (
      select st.team_id, p.id as player_id,
             btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')) as name,
             p.auth_uid is not null as app,
             v.method as id_method,
             (exists (select 1 from public.player_season_declarations d
                       where d.player_id = p.id and d.season_id = p_season_id)
              or (coalesce((select c.granted from public.player_consents c
                             where c.player_id = p.id and c.consent_type = 'privacy_notice'
                             order by c.created_at desc limit 1), false)
                  and coalesce((select c.granted from public.player_consents c
                                 where c.player_id = p.id and c.consent_type = 'health_declaration'
                                 order by c.created_at desc limit 1), false))) as consent,
             -- Açık fotoğraf yayın izni (son kayıt); hesabı olmayanda yok.
             coalesce((select c.granted from public.player_consents c
                        where c.player_id = p.id and c.consent_type = 'photo_publish'
                        order by c.created_at desc limit 1), false) as photo,
             exists (select 1 from public.player_penalties pp
                      where pp.player_id = p.id and pp.season_id = p_season_id
                        and pp.is_active and pp.status = 'approved'
                        and coalesce(pp.remaining_matches, 0) > 0) as penalized
        from public.season_teams st
        left join public.groups g on g.id = st.group_id
        join public.season_team_players stp
          on stp.season_id = st.season_id and stp.team_id = st.team_id
         and coalesce(stp.is_active, true)
        join public.players p on p.id = stp.player_id
        left join public.player_verifications v on v.player_id = p.id
       where st.season_id = p_season_id
         and (v_all or (g.region_id is not null and public.owns_region(g.region_id)))
    ), teams as (
      select st.team_id, t.name, t.logo_url, t.first_color, r.name as region_name
        from public.season_teams st
        join public.teams t on t.id = st.team_id
        left join public.groups g on g.id = st.group_id
        left join public.season_regions r on r.id = g.region_id
       where st.season_id = p_season_id
         and (v_all or (g.region_id is not null and public.owns_region(g.region_id)))
    )
    select jsonb_agg(x order by (x->>'score')::numeric, x->>'team_name')
    from (
      select jsonb_build_object(
        'team_id', tm.team_id, 'team_name', tm.name, 'logo_url', tm.logo_url,
        'color', tm.first_color, 'region_name', tm.region_name,
        'total', count(r.player_id),
        'app', count(*) filter (where r.app),
        'id_blue', count(*) filter (where r.id_method = 'nfc'),
        'id_orange', count(*) filter (where r.id_method is not null and r.id_method <> 'nfc'),
        'consent', count(*) filter (where r.consent),
        'photo', count(*) filter (where r.photo),
        'penalized', count(*) filter (where r.penalized),
        -- Sıralama: dört ölçünün ortalaması (düşük olan üstte); kadrosuz en üstte.
        'score', case when count(r.player_id) = 0 then -1 else round((
          count(*) filter (where r.app) + count(*) filter (where r.id_method is not null)
          + count(*) filter (where r.consent) + count(*) filter (where r.photo)
        )::numeric / (4 * count(r.player_id)), 4) end,
        'missing', jsonb_build_object(
          'app', coalesce(jsonb_agg(r.name order by r.name) filter (where r.player_id is not null and not r.app), '[]'::jsonb),
          'id', coalesce(jsonb_agg(r.name order by r.name) filter (where r.player_id is not null and r.id_method is null), '[]'::jsonb),
          'consent', coalesce(jsonb_agg(r.name order by r.name) filter (where r.player_id is not null and not r.consent), '[]'::jsonb),
          'photo', coalesce(jsonb_agg(r.name order by r.name) filter (where r.player_id is not null and not r.photo), '[]'::jsonb),
          'penalized', coalesce(jsonb_agg(r.name order by r.name) filter (where r.penalized), '[]'::jsonb))
      ) as x
      from teams tm
      left join roster r on r.team_id = tm.team_id
      group by tm.team_id, tm.name, tm.logo_url, tm.first_color, tm.region_name
    ) q
  ), '[]'::jsonb);
end;
$function$;

grant execute on function public.league_team_summary(uuid) to authenticated;

commit;
