-- Maç özeti hazırlığı (2026-12-31, kullanıcı): Yönetim Paneli / Maç Masası'nda maç sonu
-- "Özeti Hazırla" akışı.
--   * Eksik / onaysız gol ve oylanmamış an varsa özet kendiliğinden başlamaz; yetkili uyarıyı görür.
--   * "Eksik Golü Bul": Mac yalnız eksik golün önceki ve sonraki gol arasındaki bölümünü tarar;
--     bulunan gol MP4'üyle ONAYA düşer (yayına çıkmaz).
--   * "Yine De Hazırla": yayın kaynaklı sorunda özet eldeki onaylı kesitlerle hazırlanır;
--     görüntüsü olmayan gol özette yer almaz.
-- Yalnız ekleme: yeni tablo + yeni fonksiyonlar + match_clips'e bir sütun (görünümün sonuna).
-- Eski uygulama sürümleri bunları çağırmaz. Geri alma: supabase/manual/rollback_mac_ozeti_hazirla_20261231.sql

-- 1) Bulunan eksik golün onaydan önceki inceleme videosu (yayına açılmaz; yalnız onay ekranı).
alter table public.match_clips add column if not exists review_clip_url text;

create or replace view public.match_highlights
with (security_invoker = true) as
 select id, match_id, kind, match_event_id, team_id, minute, video_id, start_sec, end_sec,
        description, confidence, status, source, reviewed_by, reviewed_at, created_at, player_id,
        added_minute, clip_url, story_url, clip_tries, clip_error, clip_notified_at, clip_alerted_at,
        staged_clip_url, staged_story_url, clip_released_at, like_count, comment_count, review_label,
        review_clip_url
   from public.match_clips
  where kind = 'goal'::text
   with local check option;

-- 2) Yetkilinin istekleri (Mac okur; uygulama yalnız aşağıdaki fonksiyonlarla).
create table if not exists public.match_summary_requests (
  match_id uuid primary key references public.matches(id) on delete cascade,
  find_requested_at timestamptz,
  find_requested_by uuid references auth.users(id) on delete set null,
  find_started_at timestamptz,
  find_finished_at timestamptz,
  find_result jsonb,
  force_at timestamptz,
  force_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now()
);
alter table public.match_summary_requests enable row level security;
revoke all on public.match_summary_requests from public, anon, authenticated;

-- 3) Tek maçın özet durumu (özet penceresi).
create or replace function public.match_summary_state(p_match uuid)
returns jsonb
language plpgsql
stable security definer
set search_path to ''
as $$
declare
  v jsonb;
begin
  if not public.match_summary_can_review(p_match) then
    raise exception 'Bu maçın özetini görme yetkiniz yok.';
  end if;
  with ev as (
    select e.id, e.minute, e.added_minute, e.team_id, e.is_own_goal, e.player_id,
           row_number() over (order by e.minute, coalesce(e.added_minute, 0), e.created_at) as n
      from public.match_events e
     where e.match_id = p_match and e.event_type = 'goal'
  ), cl as (
    select distinct on (c.match_event_id) c.match_event_id, c.id, c.status, c.review_label
      from public.match_clips c
     where c.match_id = p_match and c.kind = 'goal' and c.status <> 'rejected'
       and c.match_event_id is not null
     order by c.match_event_id, (c.status = 'approved') desc, c.created_at desc
  )
  select jsonb_build_object(
    'match_id', m.id,
    'status', m.status,
    'score', coalesce(m.home_score, 0) + coalesce(m.away_score, 0),
    'goals', coalesce((
      select jsonb_agg(jsonb_build_object(
               'event_id', ev.id, 'minute', ev.minute, 'added', ev.added_minute,
               'own', coalesce(ev.is_own_goal, false),
               'player', nullif(trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), ''),
               'team', coalesce(nullif(t.short_name, ''), t.name),
               'clip_id', cl.id,
               'clip', case when cl.id is null then null
                            when cl.status = 'approved' then 'approved'
                            when cl.review_label = 'unsure' then 'unsure'
                            else 'pending' end)
             order by ev.n)
        from ev
        left join cl on cl.match_event_id = ev.id
        left join public.players p on p.id = ev.player_id
        left join public.teams t on t.id = ev.team_id), '[]'::jsonb),
    'moments_pending', (select count(*) from public.match_clips c
                         where c.match_id = m.id and c.kind <> 'goal' and c.status = 'pending'
                           and c.review_label is distinct from 'unsure'),
    'moments_unsure', (select count(*) from public.match_clips c
                        where c.match_id = m.id and c.kind <> 'goal' and c.status = 'pending'
                          and c.review_label = 'unsure'),
    'moments_approved', (select count(*) from public.match_clips c
                          where c.match_id = m.id and c.kind <> 'goal' and c.status = 'approved'),
    'scan', j.status,
    'stream', coalesce(j.status = 'done' and j.stream_deleted_at is null and j.video_id is not null, false),
    'summary', (select jsonb_build_object('status', s.status, 'error', s.error,
                                          'youtube', coalesce(s.youtube_id, '') <> '',
                                          'updated_at', s.updated_at)
                  from public.match_summaries s where s.match_id = m.id),
    'request', (select jsonb_build_object('find_requested_at', r.find_requested_at,
                                          'find_started_at', r.find_started_at,
                                          'find_finished_at', r.find_finished_at,
                                          'find_result', r.find_result,
                                          'force_at', r.force_at)
                  from public.match_summary_requests r where r.match_id = m.id)
  ) into v
    from public.matches m
    left join public.match_highlight_jobs j on j.match_id = m.id
   where m.id = p_match;
  return v;
end;
$$;

-- 4) Turnuvanın son 10 günde biten, yayını taranmış maçları: özet hazırlığı özeti
--    (panel maç sonu kartı + Maç Masası listesi). Yalnız özetini onaylayabildiği maçlar.
create or replace function public.match_summary_waiting(p_league uuid)
returns jsonb
language sql
stable security definer
set search_path to ''
as $$
  select coalesce(jsonb_agg(to_jsonb(x) order by x.match_date desc nulls last, x.home), '[]'::jsonb)
    from (
      select m.id as match_id, m.match_date, m.home_score, m.away_score,
             coalesce(nullif(th.short_name, ''), th.name) as home,
             coalesce(nullif(ta.short_name, ''), ta.name) as away,
             th.logo_url as home_logo, ta.logo_url as away_logo,
             (select count(*) from public.match_events e
               where e.match_id = m.id and e.event_type = 'goal') as goals,
             (select count(*) from public.match_events e
               where e.match_id = m.id and e.event_type = 'goal'
                 and not exists (select 1 from public.match_clips c
                                  where c.match_event_id = e.id and c.kind = 'goal'
                                    and c.status <> 'rejected')) as missing,
             (select count(*) from public.match_clips c
               where c.match_id = m.id and c.kind = 'goal' and c.status = 'pending') as goals_pending,
             (select count(*) from public.match_clips c
               where c.match_id = m.id and c.kind <> 'goal' and c.status = 'pending'
                 and c.review_label is distinct from 'unsure') as moments_pending,
             (select s.status from public.match_summaries s where s.match_id = m.id) as summary,
             (j.status = 'done' and j.stream_deleted_at is null and j.video_id is not null) as stream,
             (r.find_requested_at is not null
                and (r.find_finished_at is null or r.find_finished_at < r.find_requested_at)) as finding,
             r.force_at
        from public.matches m
        join public.match_highlight_jobs j on j.match_id = m.id
        join public.teams th on th.id = m.home_team_id
        join public.teams ta on ta.id = m.away_team_id
        left join public.match_summary_requests r on r.match_id = m.id
       where m.league_id = p_league
         and m.deleted_at is null
         and m.status = 'finished'
         and m.match_date >= current_date - 10
         and public.match_summary_can_review(m.id)
    ) x
$$;

-- 5) "Eksik Golü Bul": Mac sıradaki turda (≤2 dk) arar.
create or replace function public.match_summary_find_missing(p_match uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
begin
  if not public.match_summary_can_review(p_match) then
    raise exception 'Bu maçın özetini değiştirme yetkiniz yok.';
  end if;
  if not exists (select 1 from public.match_highlight_jobs j
                  where j.match_id = p_match and j.status = 'done'
                    and j.stream_deleted_at is null and j.video_id is not null) then
    raise exception 'Maçın yayın kaydı artık bilgisayarda yok; eksik gol aranamaz.';
  end if;
  if not exists (select 1 from public.match_events e
                  where e.match_id = p_match and e.event_type = 'goal'
                    and not exists (select 1 from public.match_clips c
                                     where c.match_event_id = e.id and c.kind = 'goal'
                                       and c.status <> 'rejected')) then
    raise exception 'Videosu eksik gol yok.';
  end if;
  insert into public.match_summary_requests (match_id, find_requested_at, find_requested_by)
  values (p_match, now(), auth.uid())
  on conflict (match_id) do update
     set find_requested_at = now(), find_requested_by = auth.uid(),
         find_started_at = null, find_finished_at = null, find_result = null, updated_at = now()
   where public.match_summary_requests.find_requested_at is null
      or public.match_summary_requests.find_finished_at is not null;
end;
$$;

-- 6) "Yine De Hazırla": onaysız / videosu olmayan goller ve oylanmamış anlar beklenmez.
create or replace function public.match_summary_prepare_anyway(p_match uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
begin
  if not public.match_summary_can_review(p_match) then
    raise exception 'Bu maçın özetini değiştirme yetkiniz yok.';
  end if;
  if exists (select 1 from public.match_summaries s
              where s.match_id = p_match and s.status = 'approved') then
    raise exception 'Bu maçın özeti zaten onaylandı.';
  end if;
  if not exists (select 1 from public.match_highlight_jobs j
                  where j.match_id = p_match and j.status = 'done'
                    and j.stream_deleted_at is null and j.video_id is not null) then
    raise exception 'Maçın yayın kaydı artık bilgisayarda yok; özet hazırlanamaz.';
  end if;
  insert into public.match_summary_requests (match_id, force_at, force_by)
  values (p_match, now(), auth.uid())
  on conflict (match_id) do update
     set force_at = now(), force_by = auth.uid(), updated_at = now();
  -- Daha önce hazırlanmış (onay bekleyen) özet eldeki onaylı kesitlerle yeniden hazırlanır.
  update public.match_summaries
     set status = 'regenerate', error = null, requested_by = auth.uid(), updated_at = now()
   where match_id = p_match and status = 'pending';
end;
$$;

revoke all on function public.match_summary_state(uuid) from public, anon;
revoke all on function public.match_summary_waiting(uuid) from public, anon;
revoke all on function public.match_summary_find_missing(uuid) from public, anon;
revoke all on function public.match_summary_prepare_anyway(uuid) from public, anon;
grant execute on function public.match_summary_state(uuid) to authenticated, service_role;
grant execute on function public.match_summary_waiting(uuid) to authenticated, service_role;
grant execute on function public.match_summary_find_missing(uuid) to authenticated, service_role;
grant execute on function public.match_summary_prepare_anyway(uuid) to authenticated, service_role;
