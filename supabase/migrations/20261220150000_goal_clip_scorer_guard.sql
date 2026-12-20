-- Gol kesiti: atan oyuncu bilinmeden otomatik yayın yok + düzeltilince
-- yeniden üretim; önemli an "Üret ve Onayla".
--
-- 1) Otomatik (oturumsuz: tarayıcı/cron) onayda atanı bilinmeyen gol
--    (kendi kalesine hariç) 'pending' kalır; yetkili Gol Kesitleri'nden onaylar.
-- 2) Gol olayının oyuncusu/takımı/dakikası değişince bağlı kesit eşitlenir;
--    MP4 hazırlanmışsa sıfırlanır ve doğru bantla yeniden hazırlanır.
-- 3) Kesit atansız hazırlandıktan sonra olay bağlanırsa (geç girilen gol) aynı.
-- 4) Önemli an: approve_after_clip = yeniden hazırlanınca kendiliğinden onay.
-- Eski sürüm: kurallar sunucuda, her sürümde geçerli; etiketler yalnız yeni.
-- Geri alma: supabase/rollback/20261220150000_goal_clip_scorer_guard_rollback.sql

alter table public.match_clips
  add column if not exists approve_after_clip boolean not null default false;

create or replace function public._goal_clip_scorer_known(
  p_match uuid, p_event uuid, p_player uuid, p_team uuid, p_minute int)
returns boolean
language sql stable security definer set search_path to ''
as $$
  select p_player is not null
      or exists (select 1 from public.match_events e
                  where e.id = p_event
                    and (e.player_id is not null or coalesce(e.is_own_goal, false)))
      or exists (select 1 from public.match_events e
                  where p_event is null and e.match_id = p_match
                    and e.event_type = 'goal' and p_minute is not null
                    and abs(coalesce(e.minute, -99) - p_minute) <= 2
                    and (p_team is null or e.team_id = p_team
                         or coalesce(e.is_own_goal, false))
                    and (e.player_id is not null or coalesce(e.is_own_goal, false)));
$$;

create or replace function public.match_clips_guard()
returns trigger
language plpgsql security definer set search_path to ''
as $$
declare
  e record;
begin
  if new.kind = 'goal' then
    -- Geç bağlanan olay: kesitte atan yoksa olaydan alınır; MP4 atansız
    -- hazırlanmışsa yeniden hazırlanır.
    if tg_op = 'UPDATE' and new.match_event_id is not null
       and new.match_event_id is distinct from old.match_event_id
       and new.player_id is null then
      select player_id into e from public.match_events where id = new.match_event_id;
      if e.player_id is not null then
        new.player_id := e.player_id;
        -- Yayındaki video yenisi hazır olana kadar kalır (tools/goal_clips
        -- 'yeniden' işaretiyle doğrudan yayına yazar); yayına açılmamış
        -- (bekleme alanındaki) video atılır, normal yoldan hazırlanır.
        if old.story_url is not null then
          new.clip_tries := 0; new.clip_error := 'yeniden: gol düzenlendi';
        elsif old.staged_story_url is not null then
          new.staged_clip_url := null; new.staged_story_url := null;
          new.clip_tries := 0; new.clip_error := null;
        end if;
      end if;
    end if;
    -- Otomatik onay: atan bilinmiyorsa onay bekler.
    if new.status = 'approved'
       and (tg_op = 'INSERT' or old.status is distinct from 'approved')
       and auth.uid() is null
       and not public._goal_clip_scorer_known(new.match_id, new.match_event_id,
             new.player_id, new.team_id, new.minute) then
      new.status := 'pending';
    end if;
  elsif tg_op = 'UPDATE' and new.approve_after_clip
        and new.clip_url is not null
        and new.clip_url is distinct from old.clip_url
        and coalesce(new.clip_error, '') = '' then
    -- Önemli an yeniden hazırlandı: "Üret ve Onayla" ise onaylanır.
    new.approve_after_clip := false;
    if new.status = 'pending' then
      new.status := 'approved';
      new.reviewed_at := now();
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists match_clips_guard on public.match_clips;
create trigger match_clips_guard
  before insert or update on public.match_clips
  for each row execute function public.match_clips_guard();

-- Gol olayı düzeltilince bağlı kesit eşitlenir; hazırlanmış MP4 yeniden.
create or replace function public.match_events_sync_goal_clip()
returns trigger
language plpgsql security definer set search_path to ''
as $$
declare
  v_team uuid;
begin
  if new.event_type <> 'goal' then
    return null;
  end if;
  select case when coalesce(new.is_own_goal, false) then
           case when new.team_id = m.home_team_id then m.away_team_id
                else m.home_team_id end
         else new.team_id end
    into v_team
    from public.matches m where m.id = new.match_id;
  update public.match_clips c
     set player_id = new.player_id,
         team_id = coalesce(v_team, c.team_id),
         minute = coalesce(new.minute, c.minute),
         added_minute = new.added_minute,
         -- Yayındaki video yenisi hazır olana kadar kalır; bekleme alanındaki
         -- atılır ve normal yoldan yeniden hazırlanır.
         staged_clip_url = case when r.staged then null else c.staged_clip_url end,
         staged_story_url = case when r.staged then null else c.staged_story_url end,
         clip_tries = case when r.live or r.staged then 0 else c.clip_tries end,
         clip_error = case when r.live then 'yeniden: gol düzenlendi'
                           when r.staged then null else c.clip_error end
    from (select c2.story_url is not null as live,
                 c2.story_url is null and c2.staged_story_url is not null as staged, c2.id
            from public.match_clips c2
           where c2.match_event_id = new.id and c2.kind = 'goal') r
   where c.id = r.id
     and (c.player_id is distinct from new.player_id
          or c.team_id is distinct from coalesce(v_team, c.team_id)
          or c.minute is distinct from coalesce(new.minute, c.minute)
          or c.added_minute is distinct from new.added_minute);
  return null;
end;
$$;

drop trigger if exists match_events_sync_goal_clip on public.match_events;
create trigger match_events_sync_goal_clip
  after update of player_id, team_id, minute, added_minute, is_own_goal
  on public.match_events
  for each row
  when (old.player_id is distinct from new.player_id
        or old.team_id is distinct from new.team_id
        or old.minute is distinct from new.minute
        or old.added_minute is distinct from new.added_minute
        or old.is_own_goal is distinct from new.is_own_goal)
  execute function public.match_events_sync_goal_clip();

-- Önemli an: "Üret ve Onayla". Yeniden hazırlık yoksa hemen onaylar.
create or replace function public.key_moment_approve_after_clip(p_id uuid)
returns text
language plpgsql security definer set search_path to ''
as $$
declare
  c record;
begin
  select id, match_id, status, clip_url, clip_error into c
    from public.match_clips where id = p_id and kind <> 'goal';
  if c.id is null or not public.owns_match(c.match_id) then
    raise exception 'Yetkiniz yok';
  end if;
  if c.clip_url is not null and coalesce(c.clip_error, '') not like 'yeniden%' then
    update public.match_clips
       set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now(),
           approve_after_clip = false
     where id = p_id;
    return 'approved';
  end if;
  update public.match_clips
     set approve_after_clip = true, reviewed_by = auth.uid()
   where id = p_id;
  return 'queued';
end;
$$;
revoke all on function public.key_moment_approve_after_clip(uuid) from public, anon;
grant execute on function public.key_moment_approve_after_clip(uuid) to authenticated;
revoke all on function public._goal_clip_scorer_known(uuid, uuid, uuid, uuid, int) from public, anon, authenticated;

-- Kart bilgisi: yeniden hazırlanıyor / hazır olunca onaylanacak.
create or replace function public.key_moments_json(p_match_id uuid)
 returns jsonb
 language sql
 stable
 set search_path to ''
as $function$
  with types as (
    select t from public.app_settings a, jsonb_array_elements(a.value) t
     where a.key = 'moment_types' and jsonb_typeof(a.value) = 'array'
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', k.id, 'match_id', k.match_id, 'type', k.moment_type,
           'type_label', coalesce(ty.t->>'display', ty.t->>'label', 'Önemli An'),
           'type_detail', coalesce(ty.t->>'label', 'Önemli An'),
           'type_icon', coalesce(ty.t->>'icon', 'star'),
           'type_color', ty.t->>'color',
           'team_id', k.team_id, 'team_name', tm.name, 'player_id', k.player_id,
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
           -- Not 44: kartta "MP4 hazırlanamadı" (üretici 3 denemede bırakır).
           'clip_failed', (k.clip_url is null and k.clip_tries >= 3),
           -- 2026-12-20: düzenleme sonrası yeniden hazırlanıyor.
           'regenerating', (coalesce(k.clip_error, '') like 'yeniden%' and k.clip_tries < 3),
           'approve_after_clip', coalesce(mc.approve_after_clip, false),
           'reviewed_at', k.reviewed_at, 'created_at', k.created_at)
         order by coalesce(k.minute, 999), coalesce(k.added_minute, 0), k.start_sec), '[]'::jsonb)
    from public.key_moments k
    left join public.match_clips mc on mc.id = k.id
    left join types ty on ty.t->>'key' = k.moment_type
    left join public.players p on p.id = k.player_id
    left join public.teams tm on tm.id = k.team_id
   where k.match_id = p_match_id and k.status <> 'rejected'
$function$;

-- Geriye dönük: atansız hazırlanmış (sonradan olayı girilmiş) son 21 günün
-- gol videoları doğru bantla yeniden hazırlanır; eskisi o zamana kadar kalır.
update public.match_clips c
   set player_id = e.player_id, clip_tries = 0, clip_error = 'yeniden: gol düzenlendi'
  from public.match_events e
 where e.id = c.match_event_id and c.kind = 'goal' and c.status = 'approved'
   and c.story_url is not null and c.player_id is null
   and e.player_id is not null and not coalesce(e.is_own_goal, false)
   and c.created_at > now() - interval '21 days';
