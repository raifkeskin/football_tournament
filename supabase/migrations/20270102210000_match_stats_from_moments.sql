-- Maç İstatistiği sekmesi: onaylı önemli anlar + gollerden otomatik doldurma.
--
-- Kaynak 'local' (bu Mac'teki video taraması + onay):
-- * İsabetli Şut (shots_on) = gol (kendi kalesine hariç, penaltı dahil)
--   + rakip kalecinin kurtardığı şut (onaylı "save" anı).
-- * Kaleci Kurtarışı (saves) = takımın kalecisinin onaylı kurtarışları.
--   Kurtaran takım kaleci istatistiğiyle aynı kuralla bulunur (save_keeper).
-- * Direkten Dönen (woodwork) = onaylı "post" anları (şutu çeken takım).
-- * Kaçan Net Pozisyon (big_chances_missed) = onaylı "miss" (kıl payı) ve
--   "penalty" (kaçan penaltı) anları.
-- * Pozisyonlar listesi (match_stat_events) aynı kalemlerden, video bağlantısıyla.
-- Yalnız an taraması yapılmış maçlar dolar (gol dışında kesit satırı olan).
-- Elle girilmiş (manual) ve demo satırlar ezilmez. Toplam / isabetsiz /
-- engellenen şut, korner, faul yazılmaz (yayından henüz güvenilir değil);
-- sekme verisi olmayan satırı göstermez. Görünürlük değişmez
-- (match_stats_visible: admin; sorumlu yalnız sezonda 'stats' açıksa).
-- Tetikleyiciler: match_clips ve match_events (yalnız gol) değişince maç
-- yeniden hesaplanır; hata olursa uyarı yazılır, asıl kayıt engellenmez.
--
-- Geri alma: supabase/rollback/20270102210000_match_stats_from_moments_rollback.sql

create or replace function public.match_stats_refresh_local(p_match uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_home uuid;
  v_away uuid;
  v_dur integer;
  v_split boolean;
begin
  if p_match is null then
    return;
  end if;

  delete from public.match_stat_events where match_id = p_match and source = 'local';
  delete from public.match_stats where match_id = p_match and source = 'local';

  select m.home_team_id, m.away_team_id, s.match_period_duration
    into v_home, v_away, v_dur
    from public.matches m
    left join public.seasons s on s.id = m.season_id
   where m.id = p_match;
  if v_home is null or v_away is null then
    return;
  end if;
  -- An taraması yapılmamış maç: istatistik yazılmaz.
  if not exists (select 1 from public.match_clips c
                  where c.match_id = p_match and c.kind <> 'goal') then
    return;
  end if;

  insert into public.match_stat_events
    (match_id, half, minute, side, kind, player_name, note, video_url, approved, source)
  select p_match,
         case when v_dur is null or i.minute is null then null
              when i.minute <= v_dur then 1 else 2 end,
         case when i.minute between 0 and 200 then i.minute end,
         i.side, i.kind, left(i.player_name, 60), left(i.note, 120),
         case when i.video_url ~ '^https://' then i.video_url end,
         true, 'local'
    from (
      -- Goller (kendi kalesine hariç).
      select case when e.team_id = v_home then 'home' else 'away' end as side,
             'goal'::text as kind,
             e.minute,
             nullif(trim(concat_ws(' ', p.name, p.surname)), '') as player_name,
             case when e.is_penalty then 'Penaltı' end as note,
             (select c.clip_url from public.match_clips c
               where c.match_event_id = e.id and c.kind = 'goal'
                 and c.status <> 'rejected' and c.clip_url is not null
               order by (c.status = 'approved') desc, c.created_at desc
               limit 1) as video_url
        from public.match_events e
        left join public.players p on p.id = e.player_id
       where e.match_id = p_match
         and e.event_type = 'goal'
         and not e.is_own_goal
         and e.team_id in (v_home, v_away)
      union all
      -- Onaylı anlar. Kurtarışta pozisyon şutu çeken takıma yazılır;
      -- kurtaran takım kalecinin takımıdır.
      select case when a.shot_team = v_home then 'home' else 'away' end,
             a.kind, a.minute, a.player_name, a.note, a.clip_url
        from (
          select k.minute, k.clip_url,
                 case k.kind when 'save' then 'shot_on'
                             when 'post' then 'woodwork'
                             else 'big_chance' end as kind,
                 case k.kind
                   when 'save' then
                     case coalesce(kt.team_id, k.team_id)
                       when v_home then v_away
                       when v_away then v_home end
                   else coalesce(k.team_id, pt.team_id) end as shot_team,
                 case when k.kind = 'save' then null
                      else nullif(trim(concat_ws(' ', p.name, p.surname)), '') end
                   as player_name,
                 case k.kind
                   when 'save' then 'Kurtarış'
                     || coalesce(': ' || nullif(trim(concat_ws(' ', kp.name, kp.surname)), ''), '')
                   when 'miss' then 'Kıl payı dışarı'
                   when 'penalty' then 'Kaçan penaltı'
                 end as note
            from public.match_clips k
            left join public.players p on p.id = k.player_id
            left join lateral (
              select x.team_id from public.match_rosters x
               where x.match_id = p_match and x.player_id = k.player_id
               limit 1) pt on true
            left join lateral (
              select public.save_keeper(p_match, k.player_id, k.minute) as keeper_id
               where k.kind = 'save') sk on true
            left join public.players kp on kp.id = sk.keeper_id
            left join lateral (
              select x.team_id from public.match_rosters x
               where x.match_id = p_match and x.player_id = sk.keeper_id
               limit 1) kt on true
           where k.match_id = p_match
             and k.status = 'approved'
             and k.kind in ('save', 'post', 'miss', 'penalty')
        ) a
       where a.shot_team in (v_home, v_away)
    ) i;

  -- Dakikası olmayan kalem varsa yalnız Tüm Maç yazılır.
  select not exists (select 1 from public.match_stat_events
                      where match_id = p_match and source = 'local' and half is null)
         and exists (select 1 from public.match_stat_events
                      where match_id = p_match and source = 'local')
    into v_split;

  insert into public.match_stats (match_id, period, stat, home, away, approx, source)
  select p_match, per.period, st.stat,
         count(*) filter (where ev.side = st.home_side and ev.kind = any (st.kinds)),
         count(*) filter (where ev.side = st.away_side and ev.kind = any (st.kinds)),
         false, 'local'
    from (values ('full', null::smallint), ('h1', 1::smallint), ('h2', 2::smallint))
           as per(period, half)
   cross join (values
           ('shots_on', 'home', 'away', array['goal', 'shot_on']),
           -- Ev sahibinin kurtarışı = deplasmanın kurtarılan şutu.
           ('saves', 'away', 'home', array['shot_on']),
           ('woodwork', 'home', 'away', array['woodwork']),
           ('big_chances_missed', 'home', 'away', array['big_chance'])
         ) as st(stat, home_side, away_side, kinds)
    left join public.match_stat_events ev
      on ev.match_id = p_match and ev.source = 'local'
     and (per.half is null or ev.half = per.half)
   where per.period = 'full' or v_split
   group by per.period, st.stat
  on conflict (match_id, period, stat) do nothing;
end;
$$;

revoke all on function public.match_stats_refresh_local(uuid) from public, anon, authenticated;

-- match_clips: an onayı / reddi, takım, oyuncu, dakika, video değişince.
create or replace function public.match_stats_local_clip_trg()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_old uuid;
  v_new uuid;
begin
  begin
    if tg_op = 'INSERT' then
      v_new := new.match_id;
    elsif tg_op = 'DELETE' then
      v_old := old.match_id;
    else
      v_old := old.match_id;
      v_new := new.match_id;
    end if;
    if v_old is not null then
      perform public.match_stats_refresh_local(v_old);
    end if;
    if v_new is not null and v_new is distinct from v_old then
      perform public.match_stats_refresh_local(v_new);
    end if;
  exception when others then
    raise warning 'match_stats_refresh_local (clip): %', sqlerrm;
  end;
  return null;
end;
$$;

-- match_events: yalnız gol satırları.
create or replace function public.match_stats_local_event_trg()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_old uuid;
  v_new uuid;
begin
  begin
    if tg_op = 'INSERT' then
      if new.event_type = 'goal' then
        v_new := new.match_id;
      end if;
    elsif tg_op = 'DELETE' then
      if old.event_type = 'goal' then
        v_old := old.match_id;
      end if;
    elsif new.event_type = 'goal' or old.event_type = 'goal' then
      v_old := old.match_id;
      v_new := new.match_id;
    end if;
    if v_old is not null then
      perform public.match_stats_refresh_local(v_old);
    end if;
    if v_new is not null and v_new is distinct from v_old then
      perform public.match_stats_refresh_local(v_new);
    end if;
  exception when others then
    raise warning 'match_stats_refresh_local (event): %', sqlerrm;
  end;
  return null;
end;
$$;

revoke all on function public.match_stats_local_clip_trg() from public, anon, authenticated;
revoke all on function public.match_stats_local_event_trg() from public, anon, authenticated;

drop trigger if exists match_stats_local on public.match_clips;
create trigger match_stats_local
  after insert or delete
     or update of match_id, kind, status, team_id, player_id, minute, added_minute,
                  clip_url, match_event_id
  on public.match_clips
  for each row execute function public.match_stats_local_clip_trg();

drop trigger if exists match_stats_local on public.match_events;
create trigger match_stats_local
  after insert or delete
     or update of match_id, event_type, team_id, player_id, minute, added_minute,
                  is_own_goal, is_penalty
  on public.match_events
  for each row execute function public.match_stats_local_event_trg();

-- Geçmiş: an taraması yapılmış bütün maçlar.
select public.match_stats_refresh_local(x.match_id)
  from (select distinct c.match_id from public.match_clips c
         where c.kind <> 'goal' and c.match_id is not null) x;
