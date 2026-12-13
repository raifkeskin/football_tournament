-- Maçtan Kesit Al: en uzun kesit sunucu ayarı (user_clip_max_sec, sn;
-- varsayılan 60). Uygulama sınırı user_clip_status'taki 'max'tan okur;
-- tablo üst sınırı 600 sn (ayar 5..600 arasında geçerli).

insert into public.app_settings (key, value)
values ('user_clip_max_sec', '60'::jsonb)
on conflict (key) do nothing;

create or replace function public.user_clip_max_sec()
returns integer
language sql
stable
security definer
set search_path to ''
as $$
  select least(600, greatest(5, coalesce(
    (select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric::int end
       from public.app_settings where key = 'user_clip_max_sec'), 60)));
$$;

revoke all on function public.user_clip_max_sec() from public, anon;

alter table public.user_clips drop constraint if exists user_clips_check;
alter table public.user_clips add constraint user_clips_check
  check (end_sec > start_sec and end_sec - start_sec <= 600 and start_sec >= 0);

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
    'max', public.user_clip_max_sec(),
    'video', v_job.video_id,
    'clock', coalesce(v_job.clock_map, '[]'::jsonb));
end;
$$;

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
  if p_end <= p_start or p_end - p_start > public.user_clip_max_sec()
     or p_end - p_start < 3 or p_start < 0 then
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
