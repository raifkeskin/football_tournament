-- 2026-12-06 eski editör haberlerinin manşetleri kısa spor gazetesi manşetine çevrilir.
-- Yedek: news_headline_backup_20261206. Geri dönüş: supabase/rollback/20261206_kisa_manset_rollback.sql
begin;
create table if not exists public.news_headline_backup_20261206 as
  select id, headline, editor_meta from public.news where false;
with v(p, h) as (values
  ('d948be74', 'Geri Dönüşle Gelen Zafer'),
  ('603e055e', 'On Gollü Çılgın Maç'),
  ('81034b80', 'Kötü Gidişe Gollü Son'),
  ('4a0e2ae9', 'Liderlik İçin Dev Randevu'),
  ('e744d020', 'Lider Farka Koştu'),
  ('35801a94', 'İlk Yarıda İşi Bitirdiler'),
  ('6abd54bf', 'İlk Galibiyet Geldi'),
  ('cbfb2a43', 'Mesut''tan Hat-trick''li Gece'),
  ('5a06cc6c', 'İkinci Yarıda Fark Attılar'),
  ('44db6d1a', 'Lider Sahaya Çıkıyor'),
  ('e1dda3af', 'Gol Düellosunda Lider Güldü'),
  ('1e35155e', 'Galibiyet İçin Sahadalar'),
  ('c04f30b0', 'Lider Seriyi Sürdürme Peşinde'),
  ('e08eab5f', 'Sezonun İlk Galibiyeti Geldi'),
  ('9fe8b160', 'Lideri Devirdiler'),
  ('c0a76ee1', 'Puanlar İçin Kıyasıya Mücadele'),
  ('6beac1cc', 'Çifte Hat-trick''li Gol Şov'),
  ('c0061736', 'Lider Zorlu Sınavda'),
  ('d152b48e', 'Enis''ten Hat-trick''li Gece'),
  ('f2a807d6', 'Puan Avı Başlıyor'),
  ('2dcdffab', 'İlk Galibiyet İçin Sahadalar'),
  ('1036c1a7', 'Sezona Zirvede Başladılar'),
  ('8242e505', 'Sezona Galibiyetle Başladılar'),
  ('ba4cd8b7', 'Altı Gollü Nefes Kesen Maç'),
  ('4b073d2a', 'Mesut''la Gelen İlk Galibiyet'),
  ('8f7e7abc', 'Yenilmezlik Serisi Sınavda'),
  ('407020c5', 'Osman''dan 4 Gollük Şov'),
  ('18c7050a', 'Sezonun Son Randevusu'),
  ('534dd038', 'İlk Yarı Kazandırdı'),
  ('fa3f5260', 'Puanlar İçin Zorlu Mücadele'),
  ('1ab575c6', 'Zirve Yolunda Kritik Maç'),
  ('1f7cb71c', 'Gözler Zirve Yarışında'),
  ('5c7de1b4', 'Zirvenin Yeni Sahibi'),
  ('5f400cff', 'Galibiyet Serisi Sürüyor'),
  ('da260906', 'Lider Sahaya Çıkıyor'),
  ('157708b3', 'İkinci Haftada Kritik Sınav'),
  ('65df56d2', 'Yenilmeyen Takım Sınavda'),
  ('72c4c9eb', 'Puanlar İçin Kıyasıya Mücadele'),
  ('78d51c41', 'Zirvede Puan Savaşları'),
  ('e9b45b00', 'Son Nefeste Gelen Beraberlik'),
  ('633e2dfc', 'Zirvede Dev Randevu'),
  ('a998f432', 'Liderlik Bu Maçta Belirlenecek'),
  ('f365c350', 'Enis''le Müthiş Geri Dönüş'),
  ('20b5c970', 'Puanlar İçin Kıyasıya Mücadele'),
  ('402bab77', 'Zirvede Dev Randevu'),
  ('33425a13', 'Zirve Yarışı Kızışıyor'),
  ('2e7c1e46', 'Geriden Gelip Kazandılar'),
  ('74d9524c', 'Ali''nin Hat-trick''i Zirveye Taşıdı'),
  ('68ce0484', 'Lider Sahaya Çıkıyor'),
  ('cc6bd0c4', 'Üç Puan İçin Sahadalar'),
  ('b7cfa25b', 'Pazar Akşamı Futbol Şöleni')
), t as (
  select n.id, v.h from public.news n join v on left(n.id::text, 8) = v.p
  where n.auto_kind in ('match_preview','match_result','day_preview')
)
, b as (insert into public.news_headline_backup_20261206 select n.id, n.headline, n.editor_meta from public.news n join t using (id) returning 1)
update public.news n set headline = t.h,
  editor_meta = case when n.editor_meta ? 'headline' then jsonb_set(n.editor_meta, '{headline}', to_jsonb(t.h)) else n.editor_meta end
from t where n.id = t.id;
select count(*) as yedek from public.news_headline_backup_20261206;
commit;
