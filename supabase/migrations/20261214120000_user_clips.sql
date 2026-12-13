-- Maçtan Kesit Al (kullanıcı kesiti).
--
-- Maçın kadrosundaki futbolcu, maç bittikten sonra 2 gün içinde yayından
-- istediği aralığı (en çok 2 dk) seçer; Mac (tools/goal_clips/user_clips.py)
-- tam yayından keser, depoya yükler, bildirim gönderir. Maç başına 2 hak
-- (hata veren istek hak yemez). Tam yayın Mac'ten silinince hazır kesitler
-- Drive'a taşınır (status 'archived'); "Arşivden İndir" Mac'e geri yükletir
-- (24 saat).
--
--  * Kapı: user_clips_enabled (kapalıyken yalnız admin).
--  * Skorbord saati eşlemesi: match_highlight_jobs.clock_map
--    [[video_sn, saat_sn], ...] (Mac doldurur).
--  * Eski sürümleri etkilemez (yeni tablo + yeni fonksiyonlar).

insert into public.app_settings (key, value)
values ('user_clips_enabled', 'false'::jsonb)
on conflict (key) do nothing;

alter table public.match_highlight_jobs
  add column if not exists clock_map jsonb;

create table if not exists public.user_clips (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  match_id uuid not null references public.matches (id) on delete cascade,
  player_id uuid references public.players (id) on delete set null,
  team_id uuid references public.teams (id) on delete set null,
  video_id text not null,
  start_sec integer not null,
  end_sec integer not null,
  start_label text,
  end_label text,
  show_brand boolean not null default true,
  status text not null default 'queued'
    check (status in ('queued', 'running', 'ready', 'error', 'archived', 'restoring')),
  clip_url text,
  error text,
  tries smallint not null default 0,
  archive_path text,
  restore_until timestamptz,
  created_at timestamptz not null default now(),
  ready_at timestamptz,
  archived_at timestamptz,
  check (end_sec > start_sec and end_sec - start_sec <= 120 and start_sec >= 0)
);

create index if not exists user_clips_user_idx on public.user_clips (user_id, created_at desc);
create index if not exists user_clips_match_idx on public.user_clips (match_id);
create index if not exists user_clips_open_idx on public.user_clips (status)
  where status in ('queued', 'running', 'restoring');

alter table public.user_clips enable row level security;

drop policy if exists user_clips_select on public.user_clips;
create policy user_clips_select on public.user_clips
  for select using (user_id = auth.uid() or public.is_admin());
-- Ekleme / güncelleme yalnız fonksiyonlarla (ve Mac'in doğrudan bağlantısıyla).

grant select on public.user_clips to authenticated;

-- Kesit alma süresinin sonu: maç bitişi + 2 gün (bitiş anı yoksa başlama + 2 sa).
create or replace function public.user_clip_until(p_match uuid)
returns timestamptz
language sql
stable
security definer
set search_path to ''
as $$
  select case when m.status::text = 'finished' then
           coalesce(m.phase_at, m.kickoff_at + interval '2 hours',
                    m.match_date::timestamptz + interval '1 day') + interval '2 days'
         end
    from public.matches m
   where m.id = p_match;
$$;

-- Kullanıcının bu maçtaki kesit durumu (Sana Özel satırı ve kesit ekranı).
-- ok=false ise reason: off | guest | not_player | not_finished | closed |
-- no_stream. left: kalan hak (admin 99).
create or replace function public.user_clip_status(p_match uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_uid uuid := auth.uid();
  v_admin boolean := public.is_admin();
  v_until timestamptz;
  v_job record;
  v_player uuid;
  v_used int;
  v_on boolean;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'reason', 'guest');
  end if;
  select coalesce((select value = 'true'::jsonb from public.app_settings
                    where key = 'user_clips_enabled'), false) into v_on;
  if not v_on and not v_admin then
    return jsonb_build_object('ok', false, 'reason', 'off');
  end if;
  select r.player_id into v_player
    from public.match_rosters r join public.players p on p.id = r.player_id
   where r.match_id = p_match and p.auth_uid = v_uid
   limit 1;
  if v_player is null and not v_admin then
    return jsonb_build_object('ok', false, 'reason', 'not_player');
  end if;
  v_until := public.user_clip_until(p_match);
  if v_until is null then
    return jsonb_build_object('ok', false, 'reason', 'not_finished');
  end if;
  select j.video_id, j.clock_map, j.stream_deleted_at into v_job
    from public.match_highlight_jobs j
   where j.match_id = p_match and j.status = 'done' and j.video_id is not null;
  select count(*) into v_used from public.user_clips c
   where c.match_id = p_match and c.user_id = v_uid and c.status <> 'error';
  if now() >= v_until then
    return jsonb_build_object('ok', false, 'reason', 'closed', 'used', v_used);
  end if;
  if v_job.video_id is null or v_job.stream_deleted_at is not null then
    return jsonb_build_object('ok', false, 'reason', 'no_stream', 'used', v_used);
  end if;
  return jsonb_build_object(
    'ok', true,
    'until', v_until,
    'left', case when v_admin then 99 else greatest(0, 2 - v_used) end,
    'used', v_used,
    'video', v_job.video_id,
    'clock', coalesce(v_job.clock_map, '[]'::jsonb));
end;
$$;

-- Kesit isteği. Saniyeler yayın saniyesi; etiketler kullanıcının gördüğü
-- dk:sn. Hak / süre / yayın denetlenir; kesitin kimliği döner.
create or replace function public.request_user_clip(
  p_match uuid, p_start integer, p_end integer,
  p_start_label text, p_end_label text, p_show_brand boolean)
returns uuid
language plpgsql
volatile
security definer
set search_path to ''
as $$
declare
  v_st jsonb := public.user_clip_status(p_match);
  v_player uuid;
  v_team uuid;
  v_id uuid;
begin
  if not coalesce((v_st ->> 'ok')::boolean, false) then
    raise exception 'user_clip:%', coalesce(v_st ->> 'reason', 'off');
  end if;
  if (v_st ->> 'left')::int <= 0 then
    raise exception 'user_clip:no_rights';
  end if;
  if p_end <= p_start or p_end - p_start > 120 or p_end - p_start < 3 or p_start < 0 then
    raise exception 'user_clip:bad_range';
  end if;
  -- Aynı kullanıcının aynı maça art arda iki isteği hakkı aşmasın.
  perform pg_advisory_xact_lock(hashtext(auth.uid()::text || p_match::text));
  if (select count(*) from public.user_clips c
       where c.match_id = p_match and c.user_id = auth.uid() and c.status <> 'error') >= 2
     and not public.is_admin() then
    raise exception 'user_clip:no_rights';
  end if;
  select r.player_id, r.team_id into v_player, v_team
    from public.match_rosters r join public.players p on p.id = r.player_id
   where r.match_id = p_match and p.auth_uid = auth.uid()
   limit 1;
  insert into public.user_clips (user_id, match_id, player_id, team_id, video_id,
                                 start_sec, end_sec, start_label, end_label, show_brand)
  values (auth.uid(), p_match, v_player, v_team, v_st ->> 'video',
          p_start, p_end, left(p_start_label, 12), left(p_end_label, 12),
          coalesce(p_show_brand, true))
  returning id into v_id;
  return v_id;
end;
$$;

-- Arşivdeki (Drive) kesiti geri getir: Mac 24 saatliğine yeniden yükler.
create or replace function public.restore_user_clip(p_id uuid)
returns void
language plpgsql
volatile
security definer
set search_path to ''
as $$
begin
  update public.user_clips set status = 'restoring'
   where id = p_id and user_id = auth.uid() and status = 'archived';
end;
$$;

revoke all on function public.user_clip_until(uuid) from public, anon;
revoke all on function public.user_clip_status(uuid) from public, anon;
revoke all on function public.request_user_clip(uuid, integer, integer, text, text, boolean) from public, anon;
revoke all on function public.restore_user_clip(uuid) from public, anon;
grant execute on function public.user_clip_status(uuid) to authenticated;
grant execute on function public.request_user_clip(uuid, integer, integer, text, text, boolean) to authenticated;
grant execute on function public.restore_user_clip(uuid) to authenticated;
