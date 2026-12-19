-- Futbolcu kayıt düzeni testleri. HER ŞEY GERİ ALINIR.
-- Çalıştırma (worktree kökünden):
--   psql "$(cat ~/.config/football_tournament/db.env)" -X -q -f tool/kayit_duzen_check/run.sql
-- Telegram ve push sahte. Çıktıda ❌ varsa başarısız.
\set ON_ERROR_STOP on
\pset tuples_only on
\o /dev/null
begin;
\i supabase/migrations/20261219200000_futbolcu_kayit_duzen.sql

create temp table tg_log (txt text, buttons text);
grant insert, select on tg_log to anon, authenticated;
create or replace function public.telegram_notify(p_user_ids uuid[], p_text text, p_buttons jsonb default null, p_photo text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin insert into pg_temp.tg_log values (p_text, p_buttons::text); end $$;
create or replace function public.push_send(p_user_ids uuid[], p_title text, p_body text, p_url text default '/', p_tag text default null, p_force boolean default false)
returns void language sql security definer set search_path = '' as $$ select null::void $$;

create function pg_temp.ok(p_name text, p_got text, p_exp text) returns void
language plpgsql as $$
begin
  if p_got is not distinct from p_exp then
    raise notice '✅ % → %', p_name, coalesce(p_got, 'null');
  else
    raise notice '❌ % → beklenen %, gelen %', p_name, coalesce(p_exp, 'null'), coalesce(p_got, 'null');
  end if;
end $$;
create function pg_temp.try(p_sql text) returns text
language plpgsql as $$
begin
  execute p_sql;
  return 'ok';
exception when others then
  return sqlerrm;
end $$;
grant execute on function pg_temp.ok(text, text, text), pg_temp.try(text) to anon, authenticated;

-- Sabitler: Champions 2026, Aras Geoteknik Masterlar.
\set S '''cbad53c1-f295-497e-9f98-57f16a152679'''
\set T '''6efcaff1-89d1-4196-87e7-fd5f2663c5c7'''
select p.auth_uid as mgr from public.teams t join public.players p on p.id = t.manager_id
 where t.id = :T \gset
select lo.user_id as owner from public.league_owners lo join public.seasons s on s.league_id = lo.league_id
 where s.id = :S limit 1 \gset
select s.league_id as league from public.seasons s where s.id = :S \gset
select p.id as unv, p.surname as unv_surname from public.season_team_players x join public.players p on p.id = x.player_id
 where x.season_id = :S and x.team_id = :T and x.is_active and p.auth_uid is null
   and not exists (select 1 from public.player_verifications v where v.player_id = p.id)
 order by p.id limit 1 \gset
select p.id as ver from public.season_team_players x join public.players p on p.id = x.player_id
 where x.season_id = :S and x.team_id = :T and x.is_active and p.auth_uid is null
   and coalesce(p.phone, '') <> ''
   and exists (select 1 from public.player_verifications v where v.player_id = p.id)
 order by p.id limit 1 \gset
select p.id as reg, p.auth_uid as reg_uid from public.players p where p.auth_uid is not null
   and not exists (select 1 from public.season_team_players x where x.season_id = :S and x.player_id = p.id)
 order by p.id limit 1 \gset
select p.id as reg2, p.auth_uid as reg2_uid from public.players p where p.auth_uid is not null
   and p.id <> :'reg'
   and not exists (select 1 from public.season_team_players x where x.season_id = :S and x.player_id = p.id)
 order by p.id limit 1 \gset
select l.chat_id as chat from public.telegram_links l join public.admins a on a.user_id = l.user_id limit 1 \gset
-- Ekleme dönemi açık olsun (sezon başlamamış gibi).
update public.seasons set start_date = current_date + 30 where id = :S;
update public.app_settings set value = 'true' where key in ('team_adoption_enabled', 'roster_id_scan_enabled');

\o
-- Geçici profil bayrağı -------------------------------------------------
select pg_temp.ok('G1 bayrak = çözülmemiş geçici sayısı',
  (select count(*) from public.players where is_provisional)::text,
  (select count(distinct player_id) from public.provisional_players where resolved_at is null)::text);

\o /dev/null
insert into public.players (id, name, surname, birth_date)
values ('00000000-0000-4000-8000-0000000000a1', 'Testo', 'Geçicioğlu', '1900-01-01');
insert into public.provisional_players (player_id, league_id, season_id, team_id, read_name)
values ('00000000-0000-4000-8000-0000000000a1', :'league', :S, :T, 'Testo Geçicioğlu');
insert into public.season_team_players (season_id, team_id, player_id, is_active)
values (:S, :T, '00000000-0000-4000-8000-0000000000a1', true);
\o
select pg_temp.ok('G2 geçici eklenince bayrak',
  (select is_provisional::text from public.players where id = '00000000-0000-4000-8000-0000000000a1'), 'true');

\o /dev/null
insert into public.players (id, name, surname, birth_date)
values ('00000000-0000-4000-8000-0000000000a2', 'TESTO', 'GECICIOGLU', '1991-05-05');
insert into public.player_verifications (player_id, tc_hash, method)
values ('00000000-0000-4000-8000-0000000000a2', 'test-hash-a2', 'nfc');
\o
select pg_temp.ok('G3 aynı adlı onaylı kişide eşleme önerisi',
  (select count(*)::text from public.player_merge_suggestions
    where keep_id = '00000000-0000-4000-8000-0000000000a2'
      and drop_id = '00000000-0000-4000-8000-0000000000a1' and status = 'pending'), '1');
select pg_temp.ok('G4 Telegram eşle düğmesi',
  (select count(*)::text from tg_log where buttons like '%prov_ok:%'), '1');
select id as sugg from public.player_merge_suggestions
 where keep_id = '00000000-0000-4000-8000-0000000000a2' \gset
select pg_temp.ok('G5 Telegram Eşle',
  (public.telegram_act(:chat, 'prov_ok', :'sugg') ->> 'status'), 'approved');
select set_config('request.jwt.claims', '', true);
select pg_temp.ok('G6 geçici çözüldü (birleşti)',
  (select resolution from public.provisional_players where player_id = '00000000-0000-4000-8000-0000000000a1'),
  'merged');
select pg_temp.ok('G7 onaylı kişi kadroya geçti',
  (select count(*)::text from public.season_team_players
    where season_id = :S and player_id = '00000000-0000-4000-8000-0000000000a2' and is_active), '1');

-- Takım sorumlusu -------------------------------------------------------
select set_config('request.jwt.claims', json_build_object('sub', :'mgr', 'role', 'authenticated')::text, true);
set role authenticated;
select pg_temp.ok('M0 sorumlu turnuva yetkilisi değil',
  public.owns_season_team(:S, :T)::text, 'false');
select pg_temp.ok('M1 onaylı profilin numarası değişmez',
  public.team_set_player_phone(:S, :T, :'ver', '5990000099') ->> 'error', 'verified');
select pg_temp.ok('M2 onaysız kayıtsız profile numara',
  public.team_set_player_phone(:S, :T, :'unv', '5990000098') ->> 'ok', 'true');
select pg_temp.ok('M3 onaysız kayıtsız numarası değişir',
  public.team_set_player_phone(:S, :T, :'unv', '5990000097') ->> 'ok', 'true');
select pg_temp.ok('M4 kimlik ekranında dolu numara değişmez',
  public.identity_set_phone(:'ver', '5990000096'), 'has_phone');
select pg_temp.ok('M5 ad tutmazsa eşleştirme yok',
  (public.identity_verify_for(:'unv', :S, :T, 'ZZYYXX', :'unv_surname', '1990-01-01', '10000000078')
     ->> 'ask_owner'), 'true');
reset role;
select pg_temp.ok('M6 ad tutmazsa onay talebi açılmaz',
  (select count(*)::text from public.identity_verify_requests where player_id = :'unv' and status = 'pending'), '0');
set role authenticated;
select pg_temp.ok('M7 sorumlu yeni kayıt açamaz',
  left(pg_temp.try(format(
    'select public.identity_add_to_season_roster(p_season_id => %L, p_team_id => %L, p_first => %L, p_last => %L, p_birth => %L, p_tc => %L)',
    :S, :T, 'Yeni', 'Kisi', '1990-01-01', '10000000078')), 30),
  'Yeni futbolcu kaydını turnuva ');
select pg_temp.ok('M8 kayıtlı oyuncuya istek', public.roster_offer_create(:S, :T, :'reg', 7), 'sent');
select pg_temp.ok('M9 ikinci istek', public.roster_offer_create(:S, :T, :'reg', 7), 'already_sent');
select pg_temp.ok('M10 kayıtsız oyuncuya istek olmaz', public.roster_offer_create(:S, :T, :'unv', null), 'not_registered');
select pg_temp.ok('M11 ikinci oyuncuya istek', public.roster_offer_create(:S, :T, :'reg2', null), 'sent');
select pg_temp.ok('M12 adaylarda kayıtlı bilgisi',
  (public.roster_add_candidates(:S, :T, null, 'all', null, false, 0, 5) -> 'rows' -> 0 ? 'registered')::text, 'true');
reset role;

-- Oyuncu onayı ---------------------------------------------------------
select set_config('request.jwt.claims', json_build_object('sub', :'reg_uid', 'role', 'authenticated')::text, true);
set role authenticated;
select pg_temp.ok('O1 oyuncu isteği görür', jsonb_array_length(public.my_roster_offers())::text, '1');
select (public.my_roster_offers() -> 0 ->> 'id') as offer \gset
reset role;
select id as offer2 from public.roster_offers where player_id = :'reg2' and status = 'open' \gset
select set_config('request.jwt.claims', json_build_object('sub', :'reg_uid', 'role', 'authenticated')::text, true);
set role authenticated;
select pg_temp.ok('O2 başkasının isteği yanıtlanamaz',
  left(pg_temp.try(format('select public.roster_offer_respond(%L, true)', :'offer2')), 24), 'Bu istek sana ait değil.');
select pg_temp.ok('O3 kabul', public.roster_offer_respond(:'offer', true), 'joined');
select pg_temp.ok('O4 kadroda',
  (select count(*)::text from public.season_team_players
    where season_id = :S and team_id = :T and player_id = :'reg' and is_active), '1');
select pg_temp.ok('O5 tekrar yanıt', public.roster_offer_respond(:'offer', true), 'done');
reset role;
select set_config('request.jwt.claims', json_build_object('sub', :'reg2_uid', 'role', 'authenticated')::text, true);
set role authenticated;
select pg_temp.ok('O6 ret', public.roster_offer_respond(:'offer2', false), 'rejected');
reset role;

-- Turnuva sorumlusu ----------------------------------------------------
select set_config('request.jwt.claims', json_build_object('sub', :'owner', 'role', 'authenticated')::text, true);
set role authenticated;
select pg_temp.ok('S1 sahibi onaylı profilin numarasını değiştirebilir',
  public.team_set_player_phone(:S, :T, :'ver', '5990000095') ->> 'ok', 'true');
reset role;
select set_config('request.jwt.claims', '', true);

\o /dev/null
rollback;
