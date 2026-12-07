-- Kesitler kontrol edildi: sorumlu işaretleyince bilgisayardaki tam yayın
-- (bekleyen MP4 kalmadıysa) maçtan sonraki gün 18:00'i beklemeden silinir.
-- Yönetim Paneli maç sonu kartına önemli an sayıları.
alter table public.match_highlight_jobs
  add column if not exists checked_at timestamptz,
  add column if not exists checked_by uuid;

create or replace function public.clips_mark_checked(p_match_id uuid)
returns boolean
language plpgsql security definer set search_path to ''
as $$
begin
  if not public.owns_match(p_match_id) then
    raise exception 'Bu işlem için yetkiniz yok.' using errcode = '42501';
  end if;
  update public.match_highlight_jobs
     set checked_at = now(), checked_by = auth.uid()
   where match_id = p_match_id;
  return found;
end $$;
revoke all on function public.clips_mark_checked(uuid) from public, anon;
grant execute on function public.clips_mark_checked(uuid) to authenticated;

CREATE OR REPLACE FUNCTION public.admin_panel_matches(p_league_id uuid, p_region_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with today as (
    select (now() at time zone 'Europe/Istanbul')::date as d
  ),
  ms as (
    select m.*, g.region_id, r.name as region_name,
           s.starting_player_count as need_xi,
           s.ai_moments_enabled as moments_on
      from public.matches m
      join public.seasons s on s.id = m.season_id
      left join public.groups g on g.id = m.group_id
      left join public.season_regions r on r.id = g.region_id
      cross join today t
     where m.league_id = p_league_id
       and m.deleted_at is null
       and coalesce(s.is_active, true) and s.deleted_at is null
       and (p_region_id is null or g.region_id = p_region_id)
       and (public.owns_league(m.league_id) or exists (
             select 1 from public.region_owners ro
              where ro.region_id = g.region_id and ro.user_id = auth.uid()))
       and (
         m.status in ('live', 'halftime')
         or (m.status in ('notStarted', 'postponed')
             and m.match_date = t.d)
         or (m.status = 'finished' and m.match_date between t.d - 3 and t.d)
       )
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', ms.id,
      'status', ms.status,
      'date', ms.match_date,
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
      'result_news', (select case when bool_or(n.is_published) then 'published'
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
      'clips_checked', exists (select 1 from public.match_highlight_jobs j
                                where j.match_id = ms.id and j.checked_at is not null)
    ) order by ms.match_date, ms.match_time), '[]'::jsonb)
  from ms
  join public.teams h on h.id = ms.home_team_id
  join public.teams a on a.id = ms.away_team_id
  left join public.pitches pt on pt.id = ms.pitch_id
  where auth.uid() is not null
$function$;

-- Geri alma: admin_panel_matches'in önceki tanımı 20261108120000 ve sonrası
-- göçlerde; drop function public.clips_mark_checked(uuid);
-- alter table public.match_highlight_jobs drop column checked_at, drop column checked_by;
