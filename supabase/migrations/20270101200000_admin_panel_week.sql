-- Yönetim Paneli · Hafta Panosu (2027-01-01): hafta bazlı maç listesi.
-- admin_panel_matches ile aynı satır biçimi; yalnız maç seçimi haftaya göre.
-- Eski sürümler admin_panel_matches / admin_panel_upcoming kullanmaya devam eder.
-- p_played=false: Oynanacak (p_week boşsa oynanmamış maçı kalan en yakın hafta)
-- p_played=true : Oynanan   (p_week boşsa maç oynanan son hafta)
create or replace function public.admin_panel_week(
  p_league_id uuid,
  p_region_id uuid default null,
  p_week int default null,
  p_played boolean default false
) returns jsonb
language plpgsql stable security definer
set search_path to ''
as $fn$
declare
  v_week int;
  v_first int;
  v_last int;
  v_next int;
  v_played int;
  v_played_end date;
  v_rows jsonb;
  v_ids uuid[];
begin
  if auth.uid() is null then
    return null;
  end if;

  -- Yetkili olunan maçlar (admin_panel_matches ile aynı süzgeç).
  with sc as (
    select m.id, m.week, m.status, m.match_date
      from public.matches m
      join public.seasons s on s.id = m.season_id
      left join public.groups g on g.id = m.group_id
     where m.league_id = p_league_id
       and m.deleted_at is null
       and coalesce(s.is_active, true) and s.deleted_at is null
       and (p_region_id is null or g.region_id = p_region_id)
       and (public.owns_league(m.league_id) or exists (
             select 1 from public.region_owners ro
              where ro.region_id = g.region_id and ro.user_id = auth.uid()))
  )
  select min(week), max(week),
         max(week) filter (where status = 'finished'),
         array_agg(id)
    into v_first, v_last, v_played, v_ids
    from sc;

  -- Oynanacak hafta: oynanan son haftadan başlayarak oynanmamış maçı kalan
  -- en yakın hafta. Eski haftalarda sonucu girilmemiş (tarihi geçmiş) maçlar
  -- ve tarih bekleyen ertelenenler haftayı geriye çekmez.
  select min(m.week) into v_next
    from public.matches m
   where m.id = any(coalesce(v_ids, '{}'))
     and m.week >= coalesce(v_played, 0)
     and (m.status in ('live', 'halftime')
          or (m.status in ('notStarted', 'postponed')
              and m.match_date >= (now() at time zone 'Europe/Istanbul')::date)
          or (m.status = 'notStarted' and m.match_date is null));

  v_week := coalesce(p_week,
                     case when p_played then v_played else coalesce(v_next, v_played) end);

  select array_agg(m.id)
    into v_ids
    from public.matches m
   where m.id = any(coalesce(v_ids, '{}'))
     and (
       -- Oynanacak: haftanın bütün maçları (tarihi olmayan ertelenenler ayrı)
       (not p_played and m.week = v_week
          and not (m.status = 'postponed' and m.match_date is null))
       -- Oynanan: haftanın oynanmış maçları
       or (p_played and m.week = v_week and m.status = 'finished')
       -- Canlı maçlar her zaman (üst şerit)
       or m.status in ('live', 'halftime')
       -- Tarih bekleyen ertelenen maçlar (Oynanacak'ın en üstü)
       or (not p_played and m.status = 'postponed' and m.match_date is null)
     );

  with ms as (
    select m.*, g.region_id, r.name as region_name,
           s.starting_player_count as need_xi,
           s.ai_moments_enabled as moments_on,
           s.motm_tracked
      from public.matches m
      join public.seasons s on s.id = m.season_id
      left join public.groups g on g.id = m.group_id
      left join public.season_regions r on r.id = g.region_id
     where m.id = any(coalesce(v_ids, '{}'))
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', ms.id,
      'status', ms.status,
      'date', ms.match_date,
      'postpone_reason', ms.postpone_reason,
      'postpone_note', ms.postpone_note,
      'time', ms.match_time,
      'week', ms.week,
      'region', ms.region_name,
      'home_id', ms.home_team_id,
      'away_id', ms.away_team_id,
      'home', h.name, 'home_logo', h.logo_url,
      'away', a.name, 'away_logo', a.logo_url,
      'home_color', h.first_color, 'away_color', a.first_color,
      'home_score', ms.home_score,
      'away_score', ms.away_score,
      'kickoff_at', ms.kickoff_at,
      'pitch', pt.name,
      'youtube_url', coalesce(nullif(trim(ms.youtube_url), ''), (
        select mm.url from public.match_media mm
         where mm.match_id = ms.id and mm.media_type = 'Maç Yayın Linki'
         order by mm.created_at desc limit 1)),
      'referee', coalesce(nullif(trim(ms.referee_name), ''), (
        select trim(rf.name) from public.referees rf where rf.id = ms.referee_id)),
      'need_xi', coalesce(ms.need_xi, 11),
      'xi_home', (select count(*) from public.match_rosters x
                   where x.match_id = ms.id and x.team_id = ms.home_team_id
                     and x.is_starting),
      'xi_away', (select count(*) from public.match_rosters x
                   where x.match_id = ms.id and x.team_id = ms.away_team_id
                     and x.is_starting),
      'controller', (
        select coalesce(nullif(trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), ''), 'Bir yönetici')
          from public.match_control c
          left join public.players p on p.auth_uid = c.user_id
         where c.match_id = ms.id limit 1),
      'controller_me', exists (select 1 from public.match_control c
                                where c.match_id = ms.id and c.user_id = auth.uid()),
      'photo_home', exists (select 1 from public.match_media mm
                             where mm.match_id = ms.id and mm.team_id = ms.home_team_id
                               and mm.media_type = 'Takım Fotosu'),
      'photo_away', exists (select 1 from public.match_media mm
                             where mm.match_id = ms.id and mm.team_id = ms.away_team_id
                               and mm.media_type = 'Takım Fotosu'),
      'moments', (select count(*) from public.match_media mm
                   where mm.match_id = ms.id and mm.media_type = 'Önemli An'),
      'videos', (select count(*) from public.videos v where v.match_id = ms.id),
      'preview_news', exists (select 1 from public.news n
                               where n.match_id = ms.id and n.auto_kind = 'match_preview'
                                 and n.is_published),
      'result_news', (select case when count(*) = 0 then
                                    case when (select l.auto_result_news from public.leagues l
                                                where l.id = p_league_id) is false
                                         then 'off' end
                                  when bool_or(n.is_published) then 'published'
                                  else 'pending' end
                        from public.news n
                       where n.match_id = ms.id and n.auto_kind = 'match_result'),
      'motm', exists (select 1 from public.match_events e
                       where e.match_id = ms.id and e.event_type = 'man_of_the_match'),
      'clips', (select count(*) from public.match_highlights hl
                 where hl.match_id = ms.id and hl.status = 'approved'),
      'clip_status', public.highlights_auto_status_v2(ms.id)
    ) || jsonb_build_object(
      -- Kesit kontrolü + önemli anlar (2026-12-07).
      'clips_pending', (select count(*) from public.match_highlights hl
                         where hl.match_id = ms.id and hl.status = 'pending'),
      'km', (select count(*) from public.key_moments k
              where k.match_id = ms.id and k.status = 'approved'),
      'km_pending', (select count(*) from public.key_moments k
                      where k.match_id = ms.id and k.status = 'pending'),
      'moments_on', coalesce(ms.moments_on, false),
      'motm_tracked', coalesce(ms.motm_tracked, true),
      'clips_checked', exists (select 1 from public.match_highlight_jobs j
                                where j.match_id = ms.id and j.checked_at is not null)
    ) order by ms.match_date, ms.match_time), '[]'::jsonb)
  from ms
  join public.teams h on h.id = ms.home_team_id
  join public.teams a on a.id = ms.away_team_id
  left join public.pitches pt on pt.id = ms.pitch_id
  into v_rows;

  select max(m.match_date) into v_played_end
    from public.matches m
   where m.league_id = p_league_id and m.deleted_at is null
     and m.status = 'finished' and m.week = v_played;

  return jsonb_build_object(
    'week', v_week,
    'first', v_first,
    'last', v_last,
    'next', v_next,
    'played', v_played,
    'played_end', v_played_end,
    'matches', coalesce(v_rows, '[]'::jsonb)
  );
end;
$fn$;

revoke all on function public.admin_panel_week(uuid, uuid, int, boolean) from public, anon;
grant execute on function public.admin_panel_week(uuid, uuid, int, boolean) to authenticated;
