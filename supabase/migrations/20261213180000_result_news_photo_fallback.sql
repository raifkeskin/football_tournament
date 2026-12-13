-- Maç sonu haberi: o maçta takım fotoğrafı yoksa takımın bir önceki
-- maçındaki en son takım fotoğrafı kullanılır.
begin;
create or replace function public.result_news_photos(p_match_id uuid)
 returns text[]
 language sql
 stable security definer
 set search_path to ''
as $function$
  with m as (
    select id, home_team_id, away_team_id,
           coalesce(home_score, 0) hs, coalesce(away_score, 0) aws,
           coalesce(kickoff_at, match_date::timestamptz, created_at) at
      from public.matches where id = p_match_id
  ), teams as (
    select m.home_team_id as team_id from m
    union select m.away_team_id from m
  ), photos as (
    select t.team_id,
           coalesce(
             (select mm.url from public.match_media mm
               where mm.match_id = p_match_id
                 and mm.media_type = 'Takım Fotosu'
                 and mm.team_id = t.team_id
                 and coalesce(trim(mm.url), '') <> ''
               order by mm.created_at desc limit 1),
             (select mm.url from public.match_media mm
                join public.matches pm on pm.id = mm.match_id
               where mm.media_type = 'Takım Fotosu'
                 and mm.team_id = t.team_id
                 and pm.id <> p_match_id
                 and pm.deleted_at is null
                 and coalesce(pm.kickoff_at, pm.match_date::timestamptz, pm.created_at)
                     < (select at from m)
                 and coalesce(trim(mm.url), '') <> ''
               order by coalesce(pm.kickoff_at, pm.match_date::timestamptz, pm.created_at) desc,
                        mm.created_at desc
               limit 1)) as url
      from teams t
  )
  select coalesce(array_agg(p.url order by
           case
             when m.aws > m.hs then (p.team_id = m.away_team_id)::int
             else (p.team_id = m.home_team_id)::int
           end desc), '{}')
    from photos p cross join m
   where p.url is not null
$function$;
commit;
