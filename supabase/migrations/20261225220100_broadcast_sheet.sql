-- Canlı yayın kağıdı (sade sürüm) + oyuncu lakabı.
--
-- 1) players.nickname: lakabı YALNIZ futbolcunun kendisi girer/değiştirir
--    (Bilgilerim → set_my_nickname). Takım sorumlusu, kurucu, bölge sorumlusu
--    ve admin uygulamadan değiştiremez (players_guard_nickname tetikleyicisi;
--    bakım için yalnız doğrudan veritabanı bağlantısı, auth.uid() boş).
-- 2) broadcast_sheet(maç): iki takımın esamesi (esame yoksa sezon kadrosu),
--    oyuncu bilgisi ve konuşma notu verileri tek çağrıda: sezon gol/asist,
--    gol krallığı sırası, üst üste gol serisi, kalecide gol yemediği maçlar,
--    sarı/kırmızı kart. Sayılar bu maç HARİÇ bitmiş maçlardan (bu maçın
--    olayları ekranda canlı akıştan gelir). Görenler: admin, kurucu başkan,
--    bölge sorumlusu (istemcideki canSharePosters ile aynı kural).
--
-- Yalnız ekleme: eski sürümler yeni sütunu ve fonksiyonları kullanmaz.
-- Geri alma: supabase/manual/rollback_broadcast_sheet_20261225.sql

alter table public.players
  add column if not exists nickname text
    constraint players_nickname_check
      check (nickname is null
             or (char_length(nickname) between 1 and 24
                 and nickname = btrim(nickname)));

comment on column public.players.nickname is
  'Lakap (yayın kağıdı). Yalnız futbolcunun kendisi değiştirir: set_my_nickname.';

-- players sütun düzeyinde okunur (telefon/TC hariç, bkz.
-- supabase/manual/players_revoke_phone.sql): lakap yalnız girişli kullanıcıya.
grant select (nickname) on public.players to authenticated;

create or replace function public.players_guard_nickname()
returns trigger
language plpgsql
set search_path to ''
as $$
begin
  if new.nickname is distinct from old.nickname
     and auth.uid() is not null
     and (old.auth_uid is null or old.auth_uid <> auth.uid()) then
    raise exception 'Lakabı yalnız futbolcunun kendisi değiştirebilir.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

drop trigger if exists players_guard_nickname on public.players;
create trigger players_guard_nickname
  before update of nickname on public.players
  for each row execute function public.players_guard_nickname();

create or replace function public.set_my_nickname(p_nickname text)
returns text
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_uid uuid := auth.uid();
  v_player uuid;
  v text;
begin
  if v_uid is null then
    raise exception 'Giriş yapmalısınız.' using errcode = '42501';
  end if;
  select id into v_player from public.players where auth_uid = v_uid limit 1;
  if v_player is null then
    raise exception 'Hesabınıza bağlı oyuncu kaydı yok.';
  end if;
  v := nullif(btrim(regexp_replace(coalesce(p_nickname, ''), '\s+', ' ', 'g')), '');
  if v is not null and char_length(v) > 24 then
    raise exception 'Lakap en çok 24 karakter olabilir.';
  end if;
  update public.players
     set nickname = v
   where id = v_player
     and nickname is distinct from v;
  return v;
end;
$$;

revoke all on function public.set_my_nickname(text) from public, anon;
grant execute on function public.set_my_nickname(text) to authenticated;

create or replace function public.broadcast_sheet(p_match_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  m public.matches%rowtype;
  v jsonb;
begin
  select * into m from public.matches
   where id = p_match_id and deleted_at is null;
  if m.id is null then
    raise exception 'Maç bulunamadı.';
  end if;
  if auth.uid() is null
     or not (public.owns_league(m.league_id)
             or public.is_region_owner_of_league(m.league_id)) then
    raise exception 'Yayın kağıdını yalnız turnuva yetkilileri görebilir.'
      using errcode = '42501';
  end if;

  with
  -- Bu maçın oyuncuları: esame; esamesi girilmemiş takımda sezon kadrosu.
  ro as (
    select mr.player_id, mr.team_id,
           coalesce(mr.is_starting, false) as starter,
           coalesce(mr.jersey_number, stp.jersey_number) as no,
           coalesce(mr.is_captain, false) as cap,
           coalesce(mr.list_order, 999) as ord,
           true as esame
      from public.match_rosters mr
      left join public.season_team_players stp
        on stp.season_id = m.season_id and stp.team_id = mr.team_id
       and stp.player_id = mr.player_id
     where mr.match_id = m.id
       and mr.team_id in (m.home_team_id, m.away_team_id)
    union all
    select stp.player_id, stp.team_id, false, stp.jersey_number,
           coalesce(stp.captain = 1, false), 999, false
      from public.season_team_players stp
     where stp.season_id = m.season_id
       and stp.team_id in (m.home_team_id, m.away_team_id)
       and stp.is_active
       and stp.player_id is not null
       and not exists (select 1 from public.match_rosters r2
                        where r2.match_id = m.id and r2.team_id = stp.team_id)
  ),
  -- Sezonun bu maç dışındaki bitmiş maçları.
  sm as (
    select x.id, x.home_team_id, x.away_team_id,
           coalesce(x.home_score, 0) as hs, coalesce(x.away_score, 0) as aws,
           row_number() over (order by x.match_date desc nulls last,
                                       x.match_time desc nulls last,
                                       x.kickoff_at desc nulls last) as recent
      from public.matches x
     where x.season_id = m.season_id
       and x.status = 'finished'
       and x.deleted_at is null
       and x.id <> m.id
  ),
  ev as (
    select e.match_id, e.player_id, e.assist_player_id, e.event_type,
           coalesce(e.is_own_goal, false) as og, e.sub_in_player_id
      from public.match_events e
      join sm on sm.id = e.match_id
  ),
  -- Oynadığı maçlar: ilk 11'de başlayan ya da maçta olayı olan (gol, asist,
  -- kart, giren/çıkan). Esamesi girilmemiş maçlar da olaydan sayılır.
  pl as (
    select distinct x.player_id, x.match_id
      from (
        select r.player_id, r.match_id
          from public.match_rosters r
          join sm on sm.id = r.match_id
         where coalesce(r.is_starting, false)
        union all
        select unnest(array[ev.player_id, ev.assist_player_id, ev.sub_in_player_id]),
               ev.match_id
          from ev
      ) x
     where x.player_id in (select player_id from ro)
  ),
  gl as (
    select match_id, player_id, count(*)::int as g
      from ev
     where event_type = 'goal' and not og and player_id is not null
     group by 1, 2
  ),
  sg as (
    select player_id, sum(g)::int as g,
           dense_rank() over (order by sum(g) desc)::int as rk
      from gl group by 1
  ),
  -- Üst üste gol: takımının en son maçlarından geriye, gol attığı maç
  -- sayısı (esamesi eksik maçlarda da doğru; oynamadığı maç seriyi bozar).
  seq as (
    select ro.player_id, coalesce(gl.g, 0) as g,
           row_number() over (partition by ro.player_id order by sm.recent) as rn
      from ro
      join sm on ro.team_id in (sm.home_team_id, sm.away_team_id)
      left join gl on gl.match_id = sm.id and gl.player_id = ro.player_id
  ),
  streak as (
    select player_id,
           coalesce(min(rn) filter (where g = 0) - 1, count(*))::int as n
      from seq group by 1
  ),
  cnt as (
    select p.player_id,
           count(*) filter (where ev.event_type = 'goal' and not ev.og
                                  and ev.assist_player_id = p.player_id)::int as assists,
           count(*) filter (where ev.event_type = 'yellow_card'
                                  and ev.player_id = p.player_id)::int as yellows,
           count(*) filter (where ev.event_type = 'red_card'
                                  and ev.player_id = p.player_id)::int as reds
      from (select distinct player_id from ro) p
      join ev on ev.player_id = p.player_id or ev.assist_player_id = p.player_id
     group by 1
  ),
  -- Sahadaki kaleci: ilk 11'de kaleci mevkili ilk oyuncu (puanlamadaki
  -- kural; kaleci mevkili oyuncu yoksa o maç sayılmaz).
  gk as (
    select distinct on (r.match_id, r.team_id) r.match_id, r.team_id, r.player_id
      from public.match_rosters r
      join sm on sm.id = r.match_id
      join public.players p on p.id = r.player_id
     where coalesce(r.is_starting, false)
       and public._position_line(p.main_position, p.sub_position) = 0
     order by r.match_id, r.team_id, coalesce(r.list_order, 999), r.created_at
  ),
  gks as (
    select gk.player_id, count(*)::int as n,
           count(*) filter (where case when gk.team_id = sm.home_team_id
                                       then sm.aws else sm.hs end = 0)::int as cs,
           sum(case when gk.team_id = sm.home_team_id
                    then sm.aws else sm.hs end)::int as conceded
      from gk join sm on sm.id = gk.match_id
     where gk.player_id in (select player_id from ro)
     group by 1
  )
  select jsonb_build_object(
           'match_id', m.id,
           'season_id', m.season_id,
           'esame_home', exists (select 1 from ro where ro.team_id = m.home_team_id and ro.esame),
           'esame_away', exists (select 1 from ro where ro.team_id = m.away_team_id and ro.esame),
           'players', coalesce(jsonb_agg(jsonb_build_object(
             'id', p.id,
             'team_id', ro.team_id,
             'starter', ro.starter,
             'no', ro.no,
             'cap', ro.cap,
             'ord', ro.ord,
             'name', p.name,
             'surname', p.surname,
             'nickname', p.nickname,
             'photo', p.photo_url,
             'main_position', p.main_position,
             'sub_position', p.sub_position,
             'age', case when p.birth_date is not null
                         then date_part('year', age(p.birth_date))::int end,
             'mp', (select count(*) from pl where pl.player_id = p.id)::int,
             'goals', coalesce(sg.g, 0),
             'rank', sg.rk,
             'streak', coalesce(st.n, 0),
             'assists', coalesce(c.assists, 0),
             'yellows', coalesce(c.yellows, 0),
             'reds', coalesce(c.reds, 0),
             'gk_n', coalesce(k.n, 0),
             'gk_cs', coalesce(k.cs, 0),
             'gk_conceded', coalesce(k.conceded, 0)
           ) order by ro.team_id <> m.home_team_id, not ro.starter, ro.ord, ro.no nulls last, p.surname),
           '[]'::jsonb))
    into v
    from ro
    join public.players p on p.id = ro.player_id
    left join sg on sg.player_id = p.id
    left join streak st on st.player_id = p.id
    left join cnt c on c.player_id = p.id
    left join gks k on k.player_id = p.id;

  return v;
end;
$$;

revoke all on function public.broadcast_sheet(uuid) from public, anon;
grant execute on function public.broadcast_sheet(uuid) to authenticated;
