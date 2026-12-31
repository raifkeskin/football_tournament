-- Maç sonu haberi fotoğrafları (2026-12-31):
-- 1) Bu maçın fotoğrafları: önce takım fotoğrafları (takım başına 1); hiç
--    yoksa maçın diğer fotoğrafları (en fazla 2, ilk yüklenenler).
-- 2) Bu maçta hiç fotoğraf yoksa aynı turnuvada haftalar geriye doğru: her
--    takım için Drive'dan gelmiş en güncel fotoğraf (önce takım fotoğrafı,
--    yoksa takımın o maçtaki diğer Drive fotoğrafı). Elle yüklenmiş eski
--    fotoğraflar yedek olarak kullanılmaz.
-- Kazanan takımın fotoğrafı önce. Yetkili elle seçtiyse (photos_manual)
-- çağıranlar fotoğrafa dokunmaz.
create or replace function public.result_news_photos(p_match_id uuid)
 returns text[]
 language sql stable security definer set search_path to ''
as $$
  with m as (
    select id, league_id, home_team_id, away_team_id,
           coalesce(home_score, 0) hs, coalesce(away_score, 0) aws,
           coalesce(kickoff_at, match_date::timestamptz, created_at) at
      from public.matches where id = p_match_id
  ), teams as (
    select m.home_team_id as team_id,
           case when m.hs >= m.aws then 0 else 1 end as rk from m
    union all
    select m.away_team_id, case when m.aws > m.hs then 0 else 1 end from m
  ), cur_team as (
    select t.rk, x.url
      from teams t
      cross join lateral (
        select mm.url from public.match_media mm
         where mm.match_id = p_match_id
           and mm.media_type = 'Takım Fotosu'
           and mm.team_id = t.team_id
           and coalesce(trim(mm.url), '') <> ''
         order by mm.created_at desc limit 1) x
  ), cur_any as (
    select 2 as rk, mm.url
      from public.match_media mm
     where mm.match_id = p_match_id
       and mm.media_type in ('Takım Fotosu', 'Önemli An')
       and coalesce(trim(mm.url), '') <> ''
       and not exists (select 1 from cur_team)
     order by mm.created_at, mm.id
     limit 2
  ), prev as (
    select t.rk, x.url
      from teams t
      cross join lateral (
        select mm.url
          from public.match_media mm
          join public.matches pm on pm.id = mm.match_id
         where mm.drive_file_id is not null
           and mm.media_type in ('Takım Fotosu', 'Önemli An')
           and coalesce(trim(mm.url), '') <> ''
           and pm.id <> p_match_id
           and pm.league_id = (select m.league_id from m)
           and pm.deleted_at is null
           and t.team_id in (pm.home_team_id, pm.away_team_id)
           and (mm.team_id is null or mm.team_id = t.team_id)
           and coalesce(pm.kickoff_at, pm.match_date::timestamptz, pm.created_at)
               < (select at from m)
         order by coalesce(pm.kickoff_at, pm.match_date::timestamptz, pm.created_at) desc,
                  (mm.team_id = t.team_id) desc nulls last,
                  mm.created_at, mm.id
         limit 1) x
     where not exists (select 1 from cur_team)
       and not exists (select 1 from cur_any)
  ), alls as (
    select * from cur_team union all select * from cur_any union all select * from prev
  )
  select coalesce(array_agg(url order by rk), '{}')
    from (select distinct on (url) url, rk from alls order by url, rk) d
$$;

-- Maçın her fotoğrafı (takım fotoğrafı ya da diğer) haberi günceller;
-- değişmediyse yazmaz (Drive'dan toplu gelişte gereksiz güncelleme olmasın).
create or replace function public.match_media_result_news()
 returns trigger language plpgsql security definer set search_path to ''
as $$
declare
  v_match uuid := coalesce(new.match_id, old.match_id);
  v_urls text[];
begin
  if coalesce(new.media_type, old.media_type) in ('Takım Fotosu', 'Önemli An') then
    begin
      if exists (select 1 from public.news
                  where auto_kind = 'match_result' and match_id = v_match
                    and not photos_manual) then
        v_urls := public.result_news_photos(v_match);
        update public.news
           set image_urls = v_urls
         where auto_kind = 'match_result' and match_id = v_match
           and not photos_manual
           and image_urls is distinct from v_urls;
      end if;
    exception when others then
      raise warning 'match_media_result_news: %', sqlerrm;
    end;
  end if;
  return null;
end;
$$;

-- Yetkili haber düzenlemesinde seçim listesi: bu maçın fotoğrafları ve iki
-- takımın aynı turnuvadaki önceki maçlarının fotoğrafları (yeniden eskiye).
-- RLS geçerli (çağıranın görebildiği fotoğraflar).
create or replace function public.result_news_photo_choices(p_match_id uuid, p_limit int default 120)
 returns table (url text, match_id uuid, week int, kickoff timestamptz, is_current boolean,
                home_name text, away_name text)
 language sql stable security invoker set search_path to ''
as $$
  with m as (
    select id, league_id, home_team_id, away_team_id,
           coalesce(kickoff_at, match_date::timestamptz, created_at) at
      from public.matches where id = p_match_id
  ), ms as (
    select pm.id, pm.week, pm.home_team_id, pm.away_team_id,
           coalesce(pm.kickoff_at, pm.match_date::timestamptz, pm.created_at) at
      from public.matches pm, m
     where pm.id = m.id
        or (pm.league_id = m.league_id and pm.deleted_at is null
            and (pm.home_team_id in (m.home_team_id, m.away_team_id)
                 or pm.away_team_id in (m.home_team_id, m.away_team_id))
            and coalesce(pm.kickoff_at, pm.match_date::timestamptz, pm.created_at) < m.at)
  )
  select mm.url, ms.id, ms.week, ms.at, ms.id = p_match_id,
         ht.name, at.name
    from public.match_media mm
    join ms on ms.id = mm.match_id
    left join public.teams ht on ht.id = ms.home_team_id
    left join public.teams at on at.id = ms.away_team_id
   where mm.media_type in ('Takım Fotosu', 'Önemli An')
     and coalesce(trim(mm.url), '') <> ''
   order by (ms.id = p_match_id) desc, ms.at desc, mm.created_at, mm.id
   limit greatest(1, least(coalesce(p_limit, 120), 300))
$$;
grant execute on function public.result_news_photo_choices(uuid, int) to authenticated;
