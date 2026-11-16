-- Taraftar ↔ futbolcu bağlama güvenlik testleri. HER ŞEY GERİ ALINIR.
-- Çalıştırma: psql "$(cat ~/.config/football_tournament/db.env)" -X -q -f tool/fan_link_check/run.sql
-- Telegram ve push sahte fonksiyonla değişir (gerçek mesaj gitmez), OTP kodu
-- 'ok' döner. Çıktıda ❌ varsa test başarısız.
\set ON_ERROR_STOP on
begin;
\i supabase/migrations/20261117100000_fan_player_link.sql

create temp table tg_log (txt text, buttons text);
create temp table push_log (uids uuid[], title text, body text);
grant insert, select on tg_log, push_log to anon, authenticated;

create or replace function public.telegram_notify(p_user_ids uuid[], p_text text, p_buttons jsonb default null, p_photo text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin insert into pg_temp.tg_log values (p_text, p_buttons::text); end $$;
create or replace function public.push_send(p_user_ids uuid[], p_title text, p_body text, p_url text default '/', p_tag text default null, p_force boolean default false)
returns void language plpgsql security definer set search_path = '' as $$
begin insert into pg_temp.push_log values (p_user_ids, p_title, p_body); end $$;
create or replace function public._otp_consume(p_raw text, p_code text)
returns text language sql set search_path = '' as $$ select 'ok'::text $$;

create function pg_temp.ok(p_name text, p_got text, p_exp text) returns void
language plpgsql as $$
begin
  if p_got is not distinct from p_exp then
    raise notice '✅ % → %', p_name, coalesce(p_got, 'null');
  else
    raise notice '❌ % → beklenen %, gelen %', p_name, coalesce(p_exp, 'null'), coalesce(p_got, 'null');
  end if;
end $$;
-- Hata beklenen çağrılar: hata metnini (yoksa 'ok') döner.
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
update public.app_settings set value = 'false' where key = 'fan_link_enabled';
update public.app_settings set value = '[]' where key = 'fan_link_test_phones';

-- Hedef profil: Mazlum Doğan (hesapsız, telefonsuz, kadrolu).
select id as target, birth_date as target_birth from public.players
 where id = '17f8ad73-6e4a-4931-bc69-d2f42fb96f01' \gset
-- Hesabı olan, onaysız, doğum tarihli bir futbolcu (ele geçirme denemesi).
select p.id as acc_player, p.name as acc_first, p.surname as acc_last, p.birth_date as acc_birth
  from public.players p
 where p.auth_uid is not null and p.birth_date is not null
   and not exists (select 1 from public.player_verifications v where v.player_id = p.id)
   and (select count(*) from public.players o where public._id_fold(o.name) = public._id_fold(p.name)
          and public._id_fold(o.surname) = public._id_fold(p.surname)) = 1
 limit 1 \gset
select 'dbda21cf-2015-43fb-87b1-cc3bf5a1e322' as admin_uid \gset
select tl.chat_id as admin_chat from public.telegram_links tl
 where tl.user_id = :'admin_uid' limit 1 \gset

select pg_temp.ok('TC numaraları geçerli', (public.tc_valid('62601815964') and public.tc_valid('18301661332')
  and public.tc_valid('28609139020') and public.tc_valid('70308246202'))::text, 'true');
-- Mevcut taraftar kayıtları listeye geldi (geri doldurma).
select pg_temp.ok('Geri doldurma: Mazlum eşleşmesi', count(*)::text, '1')
  from public.fan_player_matches where player_id = :'target' and source = 'backfill';

-- ---------------------------------------------------------- anonim (kayıt)
set role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select pg_temp.ok('K1 kapı kapalı: soru yok', public.fan_signup_player_check('5990000001', 'Mazlum', 'Dogan')::text, 'false');
select pg_temp.ok('K2 anonim tabloyu okuyamaz', pg_temp.try('select * from public.fan_link_requests'), 'permission denied for table fan_link_requests');
select pg_temp.ok('K3 anonim bağlama talebi açamaz', pg_temp.try($q$select public.fan_link_request('Mazlum','Doğan','1970-01-01','62601815964')$q$), 'permission denied for function fan_link_request');
select pg_temp.ok('K4 anonim karar veremez', pg_temp.try($q$select public.fan_link_decide(gen_random_uuid(), true)$q$), 'permission denied for function fan_link_decide');
select pg_temp.ok('K5 anonim yardımcıyı çağıramaz', pg_temp.try($q$select public._fan_name_candidates('Mazlum','Doğan')$q$), 'permission denied for function _fan_name_candidates');
reset role;
update public.app_settings set value = '["5990000001"]' where key = 'fan_link_test_phones';
set role anon;
select pg_temp.ok('K6 deneme numarası: soru çıkar (Dogan = Doğan)', public.fan_signup_player_check('0599 000 00 01', 'MAZLUM', 'DOGAN')::text, 'true');
select pg_temp.ok('K7 deneme numarası: başka isim soru yok', public.fan_signup_player_check('5990000001', 'Ahmet', 'Yokyokoğlu')::text, 'false');
select pg_temp.ok('K8 başka numara: kapı kapalı', public.fan_signup_player_check('5990000002', 'Mazlum', 'Doğan')::text, 'false');
-- Eski sürüm (p_player_answer yok) ve yeni sürüm (Hayır) kayıtları.
select pg_temp.ok('K9 eski sürüm kaydı', public.register_fan(p_phone => '5990000001', p_code => '000000', p_password => 'test12!', p_first => 'Mazlum', p_last => 'Dogan', p_province_id => null, p_district_id => null, p_terms_version => '2026-11-v1', p_terms_accepted => true), 'ok');
select pg_temp.ok('K10 yeni sürüm kaydı (Hayır)', public.register_fan(p_phone => '5990000002', p_code => '000000', p_password => 'test12!', p_first => 'Mazlum', p_last => 'Doğan', p_province_id => null, p_district_id => null, p_terms_version => '2026-11-v1', p_terms_accepted => true, p_player_answer => 'no'), 'ok');
select pg_temp.ok('K11 eşleşmeyen taraftar', public.register_fan(p_phone => '5990000003', p_code => '000000', p_password => 'test12!', p_first => 'Zekeriya', p_last => 'Yokyokoğlu', p_province_id => null, p_district_id => null, p_terms_version => '2026-11-v1', p_terms_accepted => true), 'ok');
select pg_temp.ok('K12 dördüncü taraftar', public.register_fan(p_phone => '5990000004', p_code => '000000', p_password => 'test12!', p_first => 'Deneme', p_last => 'Dört', p_province_id => null, p_district_id => null, p_terms_version => '2026-11-v1', p_terms_accepted => true), 'ok');
reset role;

select user_id as fan_a from public.fan_members where phone_raw10 = '5990000001' \gset
select user_id as fan_b from public.fan_members where phone_raw10 = '5990000002' \gset
select user_id as fan_c from public.fan_members where phone_raw10 = '5990000003' \gset
select user_id as fan_d from public.fan_members where phone_raw10 = '5990000004' \gset
select pg_temp.ok('K13 eşleşme yazıldı (eski sürüm: cevap yok)', (select coalesce(answer, 'null') from public.fan_player_matches where fan_user_id = :'fan_a' and player_id = :'target'), 'null');
select pg_temp.ok('K14 eşleşme yazıldı (Hayır)', (select answer from public.fan_player_matches where fan_user_id = :'fan_b' and player_id = :'target'), 'no');
select pg_temp.ok('K15 Telegram: 2 çift kayıt mesajı, Farklı kişi düğmeli', count(*)::text, '2') from tg_log where txt like '👥%' and buttons like '%fanm_no:%';
select pg_temp.ok('K16 eşleşme hesap bağlamadı', (select (auth_uid is null)::text from public.players where id = :'target'), 'true');
select pg_temp.ok('K17 rol taraftar', (select role from public.app_users where auth_uid = :'fan_a'), 'fan');

-- ------------------------------------------------------- taraftar A (giriş)
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'fan_a', 'role', 'authenticated')::text, true);
select pg_temp.ok('B1 durum: taraftar, deneme listesinde', (public.fan_link_status() ->> 'allowed'), 'true');
select pg_temp.ok('B2 taraftar tabloyu okuyamaz', pg_temp.try('select * from public.fan_link_requests'), 'permission denied for table fan_link_requests');
select pg_temp.ok('B3 geçersiz TC', public.fan_link_request('Mazlum', 'Doğan', :'target_birth', '12345678901'), 'invalid_tc');
select pg_temp.ok('B4 yanlış doğum tarihi → profil yok', public.fan_link_request('Mazlum', 'Doğan', date '1999-09-09', '62601815964'), 'not_found');
select pg_temp.ok('B5 doğru kimlik → admin onayı bekler', public.fan_link_request('MAZLUM', 'DOGAN', :'target_birth', '62601815964'), 'pending');
select pg_temp.ok('B6 bağlanmadı (onay yok)', (select count(*)::text from public.players where auth_uid = :'fan_a'), '0');
select pg_temp.ok('B7 ikinci talep açılamaz', public.fan_link_request('Mazlum', 'Doğan', :'target_birth', '62601815964'), 'already_pending');
select pg_temp.ok('B8 kendi talebini onaylayamaz', pg_temp.try(format('select public.fan_link_decide(%L, true)', (select null::uuid))), 'Yetkiniz yok.');
select pg_temp.ok('B9 eşleşmeyi kapatamaz', pg_temp.try(format('select public.fan_match_dismiss(%L)', gen_random_uuid())), 'Yetkiniz yok.');
select pg_temp.ok('B10 admin listesini göremez', pg_temp.try('select public.admin_fan_links()'), 'Yetkiniz yok.');
select pg_temp.try(format('update public.players set auth_uid = %L where id = %L', :'fan_a', :'target')) as "B11 doğrudan yazma denemesi";
reset role;
select pg_temp.ok('B11b doğrudan yazma etkisiz (RLS)', (select (auth_uid is null)::text from public.players where id = :'target'), 'true');
select pg_temp.ok('B12 Telegram: bağlama talebi Bağla/Reddet düğmeli', count(*)::text, '1') from tg_log where txt like '🔗%' and buttons like '%fanl_ok:%' and buttons like '%fanl_no:%';
select id as req_a from public.fan_link_requests where fan_user_id = :'fan_a' and result = 'pending' \gset

-- ---------------------------------------- taraftar B aynı profili istiyor
update public.app_settings set value = 'true' where key = 'fan_link_enabled';
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'fan_b', 'role', 'authenticated')::text, true);
select pg_temp.ok('C1 başka biri aynı profili ister → yine yalnız talep', public.fan_link_request('Mazlum', 'Doğan', :'target_birth', '18301661332'), 'pending');
reset role;
select pg_temp.ok('C2 Telegram uyarısı: başka bekleyen talep var', count(*)::text, '1') from tg_log where txt like '%başka bekleyen talep%';
select id as req_b from public.fan_link_requests where fan_user_id = :'fan_b' and result = 'pending' \gset

-- ---------------------------- taraftar C: hesabı olan profili ele geçirme
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'fan_c', 'role', 'authenticated')::text, true);
select pg_temp.ok('D1 hesabı olan profil', public.fan_link_request(:'acc_first', :'acc_last', :'acc_birth', '28609139020'), 'profile_has_account');
select pg_temp.ok('D2 hesabı olan profil yeniden', public.fan_link_request(:'acc_first', :'acc_last', :'acc_birth', '28609139020'), 'profile_has_account');
select pg_temp.ok('D3', public.fan_link_request('Yok', 'Yokoğlu', date '1980-01-02', '28609139020'), 'not_found');
select pg_temp.ok('D4', public.fan_link_request('Yok', 'Yokoğlu', date '1980-01-02', '28609139020'), 'not_found');
select pg_temp.ok('D5', public.fan_link_request('Yok', 'Yokoğlu', date '1980-01-02', '28609139020'), 'not_found');
select pg_temp.ok('D6 24 saatte 5 denemeden sonra durur', public.fan_link_request('Yok', 'Yokoğlu', date '1980-01-02', '28609139020'), 'too_many');
reset role;
select pg_temp.ok('D7 hesaplı profile dokunulmadı', (select (auth_uid <> :'fan_c')::text from public.players where id = :'acc_player'), 'true');

-- ------------------------ futbolcu hesabı (taraftar değil) talep açamaz
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', (select auth_uid from public.players where id = :'acc_player'), 'role', 'authenticated')::text, true);
select pg_temp.ok('E1 futbolcu hesabı', public.fan_link_request('Mazlum', 'Doğan', :'target_birth', '70308246202'), 'not_fan');
select pg_temp.ok('E2 futbolcu hesabı durum', public.fan_link_status() ->> 'fan', 'false');
reset role;

-- ----------- taraftar D: numarası başka profilde → talep açılmaz
update public.players set phone = '5990000004'
 where id = (select id from public.players where id <> :'target' and phone is null and auth_uid is null limit 1);
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'fan_d', 'role', 'authenticated')::text, true);
-- Mevcut kural: profile taraftarın numarası yazılınca o profil hesaba
-- kendiliğinden bağlanır (numara SMS ile kanıtlı). Hedefe talep açılamaz.
select pg_temp.ok('F1 numarası başka profilde → zaten bağlı, hedef alınamaz', public.fan_link_request('Mazlum', 'Doğan', :'target_birth', '70308246202'), 'already_linked');
reset role;

-- ------------------------------------------------------------ admin kararı
-- Profilde farklı numara (sorumlu girmiş) → onayda taraftarın numarası.
update public.players set phone = '5990000099' where id = :'target';
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'admin_uid', 'role', 'authenticated')::text, true);
select pg_temp.ok('G1 admin listesi: 2 bekleyen', (select count(*)::text from jsonb_array_elements(public.admin_fan_links() -> 'requests') x where x ->> 'result' = 'pending'), '2');
select pg_temp.ok('G2 admin onayı', public.fan_link_decide(:'req_a', true), 'approved');
select pg_temp.ok('G3 ikinci onay olmaz', pg_temp.try(format('select public.fan_link_decide(%L, true)', :'req_a')), 'Bu talep zaten sonuçlanmış.');
select pg_temp.ok('G4 diğer taraftarın talebi düştü', pg_temp.try(format('select public.fan_link_decide(%L, true)', :'req_b')), 'Bu talep zaten sonuçlanmış.');
reset role;
select pg_temp.ok('G5 profil A hesabına bağlı', (select (auth_uid = :'fan_a')::text from public.players where id = :'target'), 'true');
select pg_temp.ok('G6 telefon taraftarınki', (select phone from public.players where id = :'target'), '5990000001');
select pg_temp.ok('G7 mavi tik', (select method from public.player_verifications where player_id = :'target'), 'nfc');
select pg_temp.ok('G8 rol futbolcu', (select role from public.app_users where auth_uid = :'fan_a'), 'player');
select pg_temp.ok('G9 B talebi reddedildi', (select result || '/' || reason from public.fan_link_requests where id = :'req_b'), 'rejected/other_approved');
select pg_temp.ok('G10 eşleşme kapandı', (select status from public.fan_player_matches where fan_user_id = :'fan_a' and player_id = :'target'), 'linked');
select pg_temp.ok('G11 A''ya bildirim', count(*)::text, '1') from push_log where :'fan_a' = any(uids) and title = 'Futbolcu profilin bağlandı';

-- B aynı TC ya da başka TC ile yeniden dener → bağlı profil alınamaz.
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'fan_b', 'role', 'authenticated')::text, true);
select pg_temp.ok('H1 A''nın TC''si ile', public.fan_link_request('Mazlum', 'Doğan', :'target_birth', '62601815964'), 'profile_has_account');
select pg_temp.ok('H2 başka TC ile', public.fan_link_request('Mazlum', 'Doğan', :'target_birth', '91948219968'), 'not_found');
reset role;
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'fan_a', 'role', 'authenticated')::text, true);
select pg_temp.ok('H3 A artık bağlı', public.fan_link_status() ->> 'fan', 'true');
select pg_temp.ok('H4 A yeniden talep açamaz', public.fan_link_request('Mazlum', 'Doğan', :'target_birth', '62601815964'), 'already_linked');
reset role;

-- ------- Talep beklerken profil başka hesaba geçerse onay reddedilir
select p.id as t2, p.name as t2_first, p.surname as t2_last, p.birth_date as t2_birth
  from public.players p
 where p.auth_uid is null and p.birth_date is not null and p.phone is null
   and not exists (select 1 from public.player_verifications v where v.player_id = p.id)
   and (select count(*) from public.players o where public._id_fold(o.name) = public._id_fold(p.name)
          and public._id_fold(o.surname) = public._id_fold(p.surname)) = 1
   and p.id <> :'target'
 limit 1 \gset
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'fan_c', 'role', 'authenticated')::text, true);
reset role;
delete from public.fan_link_requests where fan_user_id = :'fan_c';
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'fan_c', 'role', 'authenticated')::text, true);
select pg_temp.ok('I1 ikinci profil için talep', public.fan_link_request(:'t2_first', :'t2_last', :'t2_birth', '45181909322'), 'pending');
reset role;
select id as req_c from public.fan_link_requests where fan_user_id = :'fan_c' and result = 'pending' \gset
update public.players set auth_uid = :'fan_b' where id = :'t2';
set role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', :'admin_uid', 'role', 'authenticated')::text, true);
select pg_temp.ok('I2 onay anında yeniden denetim', pg_temp.try(format('select public.fan_link_decide(%L, true)', :'req_c')), 'Profilin bu arada başka bir hesabı olmuş; bağlanamaz.');
reset role;
update public.players set auth_uid = null where id = :'t2';

-- ------------------------------------------------- Telegram düğmeleri
select pg_temp.ok('J1 Telegram Reddet', (public.telegram_act(:admin_chat, 'fanl_no', :'req_c') ->> 'status'), 'rejected');
select pg_temp.ok('J2 C''ye ret bildirimi', count(*)::text, '1') from push_log where :'fan_c' = any(uids) and body like '%onaylanmadı%';
select id as match_b from public.fan_player_matches where fan_user_id = :'fan_b' and player_id = :'target' \gset
select pg_temp.ok('J3 Telegram Farklı kişi', (public.telegram_act(:admin_chat, 'fanm_no', :'match_b') ->> 'status'), 'rejected');
select pg_temp.ok('J4 eşleşme kapandı', (select status from public.fan_player_matches where id = :'match_b'), 'dismissed');
-- Admin olmayan bir Telegram sohbeti karar veremez (varsa).
select coalesce((select tl.chat_id::text from public.telegram_links tl
  where not exists (select 1 from public.admins a where a.user_id = tl.user_id) limit 1), '') as other_chat \gset
select case when :'other_chat' = '' then 'atlandı (admin dışı Telegram yok)'
  else pg_temp.try(format('select public.telegram_act(%s, %L, %L)', :'other_chat', 'fanl_ok', gen_random_uuid())) end as "J5 admin olmayan Telegram";

rollback;
\echo 'Bitti (hepsi geri alındı).'
