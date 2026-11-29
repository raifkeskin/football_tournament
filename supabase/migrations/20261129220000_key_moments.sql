-- Önemli Anlar — Faz 3 uygulama hazırlığı (kurtarış, direk, kıl payı …).
--
-- Anlar gol kesitlerinden (match_highlights) AYRI tabloda: eski sürümler bu
-- tabloyu hiç okumaz; gol listelerine, onay sayfasına, Haftanın Golleri'ne
-- karışmaz. (match_moments adı maç içgörülerinde kullanılıyor; bu ayrı.)
--
--   key_moments           : an kaydı (tarama ya da elle); onaysız kullanıcıya görünmez
--   app_settings.moment_types : tür listesi [{key, label, icon, color}] —
--                           yeni tür eklemek / adını değiştirmek sürüm istemez
--   key_moments_json(match): uygulamanın okuduğu liste (tür adı, oyuncu adı,
--                           forma no ile); match_detail_bundle 'moments' anahtarı
--
-- Görünürlük: onaylı + maç görünür + sezonda ai_moments_enabled açık; maçı
-- yöneten (owns_match: admin, kurucu, bölge sorumlusu) hepsini görür, onaylar.
-- Eski sürüm etkisi yok (bundle'a eklenen anahtarı okumazlar).
-- Geri alma: supabase/manual/rollback_20261129220000_key_moments.sql

create table if not exists public.key_moments (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches(id) on delete cascade,
  moment_type text not null,
  team_id uuid references public.teams(id) on delete set null,
  player_id uuid references public.players(id) on delete set null,
  minute integer,
  added_minute smallint check (added_minute between 1 and 30),
  video_id text not null,
  start_sec integer not null check (start_sec >= 0),
  end_sec integer not null,
  description text,
  confidence text check (confidence in ('high', 'medium', 'low')),
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected')),
  source text not null default 'ai' check (source in ('ai', 'manual', 'provider')),
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  clip_url text,
  story_url text,
  created_at timestamptz not null default now(),
  check (end_sec > start_sec)
);
create index if not exists key_moments_match_idx on public.key_moments (match_id, status);
create index if not exists key_moments_player_idx on public.key_moments (player_id);
create index if not exists key_moments_team_idx on public.key_moments (team_id);

-- Sezonda Önemli Anlar açık mı (kapalı sezonda onaylı an da görünmez).
create or replace function public.key_moments_on(p_match_id uuid)
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce((
    select s.ai_moments_enabled
      from public.matches m
      join public.seasons s on s.id = m.season_id
     where m.id = p_match_id), false)
$$;

alter table public.key_moments enable row level security;

drop policy if exists key_moments_select on public.key_moments;
create policy key_moments_select on public.key_moments for select
  using (
    (status = 'approved'
     and match_id in (select public.rls_visible_match_ids())
     and public.key_moments_on(match_id))
    or public.owns_match(match_id));

drop policy if exists key_moments_insert on public.key_moments;
create policy key_moments_insert on public.key_moments for insert
  to authenticated with check (public.owns_match(match_id));

drop policy if exists key_moments_update on public.key_moments;
create policy key_moments_update on public.key_moments for update
  to authenticated using (public.owns_match(match_id))
  with check (public.owns_match(match_id));

drop policy if exists key_moments_delete on public.key_moments;
create policy key_moments_delete on public.key_moments for delete
  to authenticated using (public.owns_match(match_id));

-- Maç paketinin cihazdaki kopyası an değişince yenilensin.
drop trigger if exists data_version_match on public.key_moments;
create trigger data_version_match
  after insert or update or delete on public.key_moments
  for each row execute function public.bump_match_version();

-- Tür listesi (sürüm gerektirmeden düzenlenir). icon: uygulamadaki çizimler
-- glove, post, miss, card, whistle, shield, bolt, flag, star (bilinmeyen → star).
insert into public.app_settings (key, value)
values ('moment_types', '[
  {"key": "save", "label": "Kurtarış", "icon": "glove", "color": "#38BDF8"},
  {"key": "post", "label": "Direk",    "icon": "post",  "color": "#F59E0B"},
  {"key": "miss", "label": "Kıl Payı", "icon": "miss",  "color": "#A78BFA"}
]'::jsonb)
on conflict (key) do nothing;

-- Uygulamanın okuduğu liste (çağıranın yetkisiyle; RLS geçerli).
create or replace function public.key_moments_json(p_match_id uuid)
returns jsonb
language sql
stable
set search_path to ''
as $$
  with types as (
    select t from public.app_settings a, jsonb_array_elements(a.value) t
     where a.key = 'moment_types' and jsonb_typeof(a.value) = 'array'
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', k.id, 'match_id', k.match_id, 'type', k.moment_type,
           'type_label', coalesce(ty.t->>'label', 'Önemli An'),
           'type_icon', coalesce(ty.t->>'icon', 'star'),
           'type_color', ty.t->>'color',
           'team_id', k.team_id, 'player_id', k.player_id,
           'player_name', nullif(btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), ''),
           'jersey', coalesce(
              (select r.jersey_number from public.match_rosters r
                where r.match_id = k.match_id and r.player_id = k.player_id limit 1),
              (select stp.jersey_number from public.season_team_players stp
                 join public.matches m on m.id = k.match_id
                where stp.season_id = m.season_id and stp.player_id = k.player_id
                  and stp.team_id = k.team_id limit 1)),
           'minute', k.minute, 'added_minute', k.added_minute,
           'video_id', k.video_id, 'start_sec', k.start_sec, 'end_sec', k.end_sec,
           'description', k.description, 'confidence', k.confidence,
           'status', k.status, 'source', k.source,
           'clip_url', k.clip_url, 'story_url', k.story_url,
           'reviewed_at', k.reviewed_at, 'created_at', k.created_at)
         order by coalesce(k.minute, 999), coalesce(k.added_minute, 0), k.start_sec), '[]'::jsonb)
    from public.key_moments k
    left join types ty on ty.t->>'key' = k.moment_type
    left join public.players p on p.id = k.player_id
   where k.match_id = p_match_id and k.status <> 'rejected'
$$;
revoke all on function public.key_moments_json(uuid) from public;
grant execute on function public.key_moments_json(uuid) to anon, authenticated;

-- Maç paketi: 'moments' eklendi (eski sürümler bu anahtarı okumaz).
create or replace function public.match_detail_bundle(p_match_id uuid)
 returns jsonb
 language sql
 stable
 set search_path to ''
as $function$
  with m as (
    select x.* from public.matches x where x.id = p_match_id
  ),
  sides as (
    select t.team_id
      from m, lateral (values (m.home_team_id), (m.away_team_id)) t(team_id)
     where t.team_id is not null
  ),
  names as (
    select p.id,
           nullif(concat_ws(' ', nullif(trim(p.name), ''),
                                 nullif(trim(p.surname), '')), '') as full_name
      from public.players p
     where p.id in (select e.player_id from public.match_events e where e.match_id = p_match_id
                    union select e.assist_player_id from public.match_events e where e.match_id = p_match_id
                    union select e.sub_in_player_id from public.match_events e where e.match_id = p_match_id)
  )
  select case when not exists (select 1 from m) then null else jsonb_build_object(
    'match', (select to_jsonb(m) from m),
    'events', coalesce((
      select jsonb_agg(
               to_jsonb(e) || jsonb_strip_nulls(jsonb_build_object(
                 'player_name', (select n.full_name from names n where n.id = e.player_id),
                 'assist_player_name', (select n.full_name from names n where n.id = e.assist_player_id),
                 'sub_in_player_name', (select n.full_name from names n where n.id = e.sub_in_player_id)))
               order by e.minute)
        from public.match_events e
       where e.match_id = p_match_id), '[]'::jsonb),
    'rosters', coalesce((
      select jsonb_agg(to_jsonb(r))
        from public.match_rosters r
       where r.match_id = p_match_id), '[]'::jsonb),
    'media', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.created_at desc)
        from public.match_media x
       where x.match_id = p_match_id), '[]'::jsonb),
    'highlights', coalesce((
      select jsonb_agg(to_jsonb(h) order by h.start_sec)
        from public.match_highlights h
       where h.match_id = p_match_id and h.status <> 'rejected'), '[]'::jsonb),
    'moments', public.key_moments_json(p_match_id),
    'settings', (
      select jsonb_build_object(
               'match_period_duration', s.match_period_duration,
               'track_goal_minutes', s.track_goal_minutes,
               'ai_esame_enabled', s.ai_esame_enabled,
               'ai_clips_enabled', s.ai_clips_enabled,
               'assistant_referees_enabled', s.assistant_referees_enabled,
               'rolling_subs', s.rolling_subs,
               'referees_tracked', s.referees_tracked)
        from public.seasons s
       where s.id = (select m.season_id from m)),
    -- Takım başına: sezon kadrosu (aktif) ve maçın esamesindeki oyuncular
    -- (sonradan takımdan ayrılan da görünsün). Satır biçimi uygulamadaki
    -- `jersey_number, players!inner(...)` sorgusuyla aynı.
    'players', coalesce((
      select jsonb_object_agg(sd.team_id, jsonb_build_object(
        'squad', coalesce((
          select jsonb_agg(jsonb_build_object(
                   'jersey_number', stp.jersey_number,
                   'players', (select to_jsonb(q) from (
                      select p.id, p.name, p.surname, p.birth_year,
                             p.preferred_foot, p.main_position, p.sub_position,
                             p.photo_url, p.height, p.weight, p.auth_uid,
                             p.created_at, p.updated_at) q)))
            from public.season_team_players stp
            join public.players p on p.id = stp.player_id
           where stp.team_id = sd.team_id
             and stp.season_id = (select m.season_id from m)
             and stp.is_active), '[]'::jsonb),
        'played', coalesce((
          select jsonb_agg(jsonb_build_object(
                   'jersey_number', r.jersey_number,
                   'players', (select to_jsonb(q) from (
                      select p.id, p.name, p.surname, p.birth_year,
                             p.preferred_foot, p.main_position, p.sub_position,
                             p.photo_url, p.height, p.weight, p.auth_uid,
                             p.created_at, p.updated_at) q)))
            from public.match_rosters r
            join public.players p on p.id = r.player_id
           where r.match_id = p_match_id
             and r.team_id = sd.team_id), '[]'::jsonb)))
        from sides sd), '{}'::jsonb)
  ) end;
$function$;
