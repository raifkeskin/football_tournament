-- Taraftar → Futbolcu Ol testleri. HER ŞEY GERİ ALINIR.
-- Çalıştırma (worktree kökünden):
--   psql "$(cat ~/.config/football_tournament/db.env)" -X -q -f tool/fan_become_check/run.sql
-- Telegram, push, SMS sahte; OTP kodu 'ok'. Çıktıda ❌ varsa başarısız.
\set ON_ERROR_STOP on
\pset tuples_only on
\o /dev/null
begin;
\i supabase/migrations/20261219100000_fan_become_player.sql

create temp table tg_log (txt text, buttons text);
grant insert, select on tg_log to anon, authenticated;
create or replace function public.telegram_notify(p_user_ids uuid[], p_text text, p_buttons jsonb default null, p_photo text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin insert into pg_temp.tg_log values (p_text, p_buttons::text); end $$;
create or replace function public.push_send(p_user_ids uuid[], p_title text, p_body text, p_url text default '/', p_tag text default null, p_force boolean default false)
returns void language sql security definer set search_path = '' as $$ select null::void $$;
create or replace function public._otp_consume(p_raw text, p_code text)
returns text language sql set search_path = '' as $$ select 'ok'::text $$;
create or replace function public._otp_issue(p_raw text, p_kind text, p_title text default null)
returns text language sql set search_path = '' as $$ select 'sent'::text $$;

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

update public.app_settings set value = 'true' where key = 'self_registration_enabled';

-- Taraftarlar (eski register_fan yolu).
set role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select public.register_fan(p_phone => '59900000' || n, p_code => '000000', p_password => 'test12!',
       p_first => 'Deneme', p_last => 'Taraftar' || n, p_province_id => null, p_district_id => null,
       p_terms_version => '2026-11-v1', p_terms_accepted => true)
  from (values ('11'), ('12'), ('13'), ('14'), ('15'), ('16')) v(n);
reset role;
select set_config('request.jwt.claims', '', true);
select user_id as fan_a from public.fan_members where phone_raw10 = '5990000011' \gset
select user_id as fan_b from public.fan_members where phone_raw10 = '5990000012' \gset
select user_id as fan_c from public.fan_members where phone_raw10 = '5990000013' \gset
select user_id as fan_d from public.fan_members where phone_raw10 = '5990000014' \gset
select user_id as fan_e from public.fan_members where phone_raw10 = '5990000015' \gset
select user_id as fan_f from public.fan_members where phone_raw10 = '5990000016' \gset

-- Hazır profiller (geçici, kadroda Champions 2026).
insert into public.players (name, surname, birth_date) values ('Zetabir', 'Yokyokoğlu', '1981-01-02') returning id as p_b \gset
insert into public.players (name, surname, birth_date) values ('Zetaiki', 'Yokyokoğlu', '1982-02-03') returning id as p_c \gset
insert into public.player_verifications (player_id, tc_hash, method, verified_by)
values (:'p_c', public._identity_hash('28609139020'), 'ibraz', 'dbda21cf-2015-43fb-87b1-cc3bf5a1e322');
insert into public.players (name, surname, birth_date, phone) values ('Zetauc', 'Yokyokoğlu', '1983-03-04', '5990000099') returning id as p_e \gset
insert into public.season_team_players (player_id, team_id, season_id, is_active)
select x, '6efcaff1-89d1-4196-87e7-fd5f2663c5c7', 'cbad53c1-f295-497e-9f98-57f16a152679', true
  from unnest(array[:'p_b', :'p_c', :'p_e']::uuid[]) x;
select o.user_id as owner_uid from public.league_owners o
  join public.seasons s on s.league_id = o.league_id
 where s.id = 'cbad53c1-f295-497e-9f98-57f16a152679'
   and not exists (select 1 from public.admins a where a.user_id = o.user_id) limit 1 \gset

-- ------------------------------------------------------------- yetkiler
set role anon;
select pg_temp.ok('Y1 anonim Futbolcu Ol çağıramaz', pg_temp.try($q$select public.fan_become_player('A','B','1980-01-01','62601815964')$q$), 'permission denied for function fan_become_player');
select pg_temp.ok('Y2 anonim çekirdeği çağıramaz', pg_temp.try($q$select public._fan_become_player(gen_random_uuid(),'A','B','1980-01-01','62601815964')$q$), 'permission denied for function _fan_become_player');
select pg_temp.ok('Y3 anonim bekleyen listesi', pg_temp.try('select public.fan_link_pending()'), 'permission denied for function fan_link_pending');
reset role;
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'fan_a', 'role', 'authenticated')::text, true);
select pg_temp.ok('Y4 giriş yapmış kişi çekirdeği çağıramaz', pg_temp.try(format($q$select public._fan_become_player(%L,'A','B','1980-01-01','62601815964')$q$, :'fan_b')), 'permission denied for function _fan_become_player');

-- ------------------------------------------- A: profil yok → yeni profil
select pg_temp.ok('A1 geçersiz TC', public.fan_become_player('Zetasıfır', 'Yokyokoğlu', '1980-05-05', '12345678901'), 'invalid_tc');
select pg_temp.ok('A2 profil yok → onaylı profil açılır', public.fan_become_player('ZETASIFIR', 'YOKYOKOĞLU', '1980-05-05', '62601815964'), 'created');
select pg_temp.ok('A3 tekrar → zaten bağlı', public.fan_become_player('Zetasıfır', 'Yokyokoğlu', '1980-05-05', '62601815964'), 'already_linked');
reset role;
select pg_temp.ok('A4 profil hesaba bağlı, telefon taraftarın', (select (phone = '5990000011')::text from public.players where auth_uid = :'fan_a'), 'true');
select pg_temp.ok('A5 kimlik nfc onaylı', (select v.method from public.player_verifications v join public.players p on p.id = v.player_id where p.auth_uid = :'fan_a'), 'nfc');
select pg_temp.ok('A6 rol futbolcu', (select role from public.app_users where auth_uid = :'fan_a'), 'player');
select pg_temp.ok('A7 ad düzeltildi', (select name || ' ' || surname from public.players where auth_uid = :'fan_a'), 'Zetasıfır Yokyokoğlu');

-- ------------------------- B: onaysız, hesapsız profil → onaysız bağlanır
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'fan_b', 'role', 'authenticated')::text, true);
select pg_temp.ok('B1 ad+soyad+doğum tutuyor → bağlandı', public.fan_become_player('ZETABIR', 'YOKYOKOGLU', '1981-01-02', '18301661332'), 'linked');
reset role;
select pg_temp.ok('B2 aynı profil bağlı', (select (auth_uid = :'fan_b')::text from public.players where id = :'p_b'), 'true');
select pg_temp.ok('B3 profilde Türkçe ad korunur', (select surname from public.players where id = :'p_b'), 'Yokyokoğlu');
select pg_temp.ok('B4 rol futbolcu', (select role from public.app_users where auth_uid = :'fan_b'), 'player');

-- ------------------------------------ C: ibrazlı profil → onay bekler
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'fan_c', 'role', 'authenticated')::text, true);
select pg_temp.ok('C1 ibrazlı profil (aynı TC) → onay', public.fan_become_player('Zetaiki', 'Yokyokoğlu', '1982-02-03', '28609139020'), 'pending');
select pg_temp.ok('C2 bağlanmadı', (select count(*)::text from public.players where auth_uid = :'fan_c'), '0');
select pg_temp.ok('C3 ikinci deneme', public.fan_become_player('Zetaiki', 'Yokyokoğlu', '1982-02-03', '28609139020'), 'already_pending');
select pg_temp.ok('C4 taraftar listeyi boş görür', public.fan_link_pending()::text, '[]');
reset role;
select id as req_c from public.fan_link_requests where fan_user_id = :'fan_c' and result = 'pending' \gset
select pg_temp.ok('C5 Telegram onay mesajı düğmeli', count(*)::text, '1') from tg_log where txt like '🔗 Profil bağlama%' and buttons like '%fanl_ok:%';
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'fan_a', 'role', 'authenticated')::text, true);
select pg_temp.ok('C6 sıradan futbolcu onaylayamaz', pg_temp.try(format('select public.fan_link_decide(%L, true)', :'req_c')), 'Yetkiniz yok.');
select set_config('request.jwt.claims', json_build_object('sub', :'owner_uid', 'role', 'authenticated')::text, true);
select pg_temp.ok('C7 sezon kimliği lig değil → boş', (jsonb_array_length(public.fan_link_pending('cbad53c1-f295-497e-9f98-57f16a152679'::uuid)))::text, '0');
select pg_temp.ok('C7b turnuva sahibi (lig filtresi)', (select count(*)::text from jsonb_array_elements(public.fan_link_pending((select league_id from public.seasons where id = 'cbad53c1-f295-497e-9f98-57f16a152679'))) e where e->>'id' = :'req_c'), '1');
select pg_temp.ok('C8 turnuva sahibi onaylar', public.fan_link_decide(:'req_c', true), 'approved');
reset role;
select pg_temp.ok('C9 bağlandı', (select (auth_uid = :'fan_c')::text from public.players where id = :'p_c'), 'true');
select pg_temp.ok('C10 rol futbolcu', (select role from public.app_users where auth_uid = :'fan_c'), 'player');

-- ------------------------- E: profilde başka numara → onay bekler
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'fan_e', 'role', 'authenticated')::text, true);
select pg_temp.ok('E1 profilde farklı numara → onay', public.fan_become_player('Zetauc', 'Yokyokoğlu', '1983-03-04', '70308246202'), 'pending');
reset role;

-- ------------------------- D: Kayıt Ol → Futbolcu, numarada taraftar var
set role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select pg_temp.ok('D1 eski sürüm kod isteği → hesap var', public.register_otp_send('5990000014', 'player', 'X'), 'has_account');
select pg_temp.ok('D2 yeni sürüm kod isteği → gönderildi', public.register_otp_send('5990000014', 'player_fan', 'X'), 'sent');
select pg_temp.ok('D3 futbolcuya dönmüş hesap → hesap var', public.register_otp_send('5990000011', 'player_fan', 'X'), 'has_account');
select pg_temp.ok('D4 kayıt (taraftar → futbolcu)', public.register_player_v2('5990000014', '000000', 'yeni12!', 'Zetadört', 'Yokyokoğlu', '1984-04-04', '10000000078', 'Defans', null, null, null, null, '2026-11-v1'), 'ok');
select pg_temp.ok('D5 eski kayıt yolu değişmedi', public.register_player('5990000016', '000000', 'yeni12!', 'Zetaaltı', 'Yokyokoğlu', '1986-06-06', '10000000078', 'Defans', null, null, null, null), 'has_account');
select pg_temp.ok('D6 yeni numara, başkasının kimliği → reddedilir', public.register_player_v2('5990000077', '000000', 'yeni12!', 'Zetayedi', 'Yokyokoğlu', '1987-07-07', '62601815964', 'Forvet', null, null, null, null), 'profile_has_account');
reset role;
select pg_temp.ok('D7 taraftar hesabı futbolcu oldu', (select role from public.app_users where auth_uid = :'fan_d'), 'player');
select pg_temp.ok('D8 şifre yenilendi', (select (encrypted_password = extensions.crypt('yeni12!', encrypted_password))::text from auth.users where id = :'fan_d'), 'true');
select pg_temp.ok('D9 aynı TC iki profilde değil (D6 reddedilmeli)', (select count(*)::text from public.player_verifications where tc_hash = public._identity_hash('62601815964')), '1');

rollback;
