-- 1. Aydınlatma metni: yurt dışı aktarımda karşılığı olmayan "uygun
--    güvenceler" cümlesi çıkarıldı (kullanıcı kararı 2026-12-04).
-- 2. Afişlerde sosyal medya ve tanıtım izni: poster_blocked_photos() —
--    fotoğrafı uygulamada görünen ama afiş/tanıtım izni olmayan sporcuların
--    fotoğraf, turnuva fotoğrafı ve dekupe adresleri. İzin: son photo_social
--    kaydı verildi ya da son photo_publish kaydı 2026-10-v1 metniyle verildi
--    (o metin afişleri de kapsıyordu). Demo turnuva oyuncuları hariç.
--    Uygulama (yeni sürüm) afişte bu adresleri kullanmaz.
-- Geri alma: drop function public.poster_blocked_photos(); metin için
-- rollback_20261204240000 dosyası.
do $$
begin
  if exists (select 1 from public.player_consents where version = '2026-11-v2') then
    raise exception '2026-11-v2 için onay kaydı var; metin yeni sürüm olarak eklenmeli.';
  end if;
end $$;

update public.consent_items set body = $izin$Son güncelleme: 4 Aralık 2026

## Veri sorumlusu
Kişisel verileriniz, veri sorumlusu sıfatıyla Raif Keskin (Lig Masası) tarafından 6698 sayılı Kişisel Verilerin Korunması Kanunu (KVKK) kapsamında işlenir.
• E-posta: info@ligmasasi.com
• KEP: raif.keskin.1@hs01.kep.tr
• Web: ligmasasi.com
İletişim e-posta ve KEP üzerinden yürütülür; ayrı posta adresi yoktur.

## İşlenen veriler, amaçlar ve hukuki sebepler
• Kimlik bilgileri (ad, soyad, doğum tarihi): sporcu kaydı, yaş ve kontenjan kuralları, kayıt doğrulama. Dayanak: KVKK m.5/2-c; yaş ve kontenjan kontrolü için m.5/2-f.
• İletişim bilgileri (telefon; isteğe bağlı e-posta): hesap, telefon doğrulaması, sporcu ve organizasyon iletişimi, bildirimler. Dayanak: m.5/2-c; bildirimler için m.5/2-f.
• Sporcu ve organizasyon bilgileri (takım, turnuva, sezon, forma numarası, mevki, kadro ve transfer geçmişi, maça katılım cevabınız): profil, kadro, esame ve fikstür yönetimi. Dayanak: m.5/2-c.
• Maç, performans ve disiplin bilgileri (skor, gol, sayı, asist, kart, ceza, maçın oyuncusu ve haftanın seçimleri gibi ödüller, istatistikler): maçların kaydı, puan durumu, istatistik, ödül ve ceza işlemleri. Bu bilgiler ad-soyad ve takımınızla birlikte uygulamada ve Lig Masası'nın sosyal medya hesaplarında herkese açık yayımlanır. Dayanak: m.5/2-c.
• Maç görüntüleri (canlı yayın bağlantıları, maç fotoğrafları, gol ve önemli an kesitleri, röportaj videoları): maçların kaydı, izlenmesi ve tanıtımı; gol ve önemli anların sizinle eşleştirilmesi. Kesitler maç yayınından otomatik görüntü ve ses analiziyle bulunur; turnuva ayarına göre hemen ya da yetkili onayıyla yayımlanır, yetkililer düzeltebilir veya kaldırabilir. Dayanak: m.5/2-c ve f. Yayımlanmasını istemediğiniz bir görüntünün kaldırılmasını isteyebilirsiniz.
• Profil ve turnuva fotoğrafı (isteğe bağlı), arka planı kaldırılmış (dekupe) hâli ve fotoğraftan üretilen görseller: uygulamada gösterim ile sosyal medya ve tanıtım içerikleri. Dayanak: m.5/1 (açık rıza; iki ayrı tercih). İzin vermezseniz fotoğrafınızı yalnızca siz görürsünüz.
• Boy ve kilo (isteğe bağlı): girerseniz profilinizde herkese açık gösterilir; girmezseniz kimseye gösterilmez, girdiğinizi istediğiniz zaman silebilirsiniz. Dayanak: kendi girip herkese açık gösterilmesini seçtiğiniz bilgi (alenileştirme, m.5/2-d).
• Sağlık beyanı ("katılmama engel bir sağlık durumum bulunmamaktadır" beyanı, tarihi ve metin sürümü; rapor, teşhis, hastalık veya ilaç bilgisi alınmaz): katılım güvenliği ve beyanın ispatı. Her turnuva sezonu için ayrıca alınır; verilmezse ilgili turnuvaya katılım mümkün olmayabilir. Dayanak: m.6/3-a (açık rıza).
• TC kimlik numarası (istendiğinde): açık olarak saklanmaz, yalnızca geri çevrilemez özeti tutulur; aynı kişinin birden fazla kaydının önlenmesi ve kayıt doğrulama. Dayanak: m.5/2-f.
• Kimlik doğrulama (isteğe bağlı): kimlik kartının çipinden telefonla (NFC) okunan ad, soyad ve doğum tarihi; çipsiz yöntemde kartın arka yüz fotoğrafı (yalnızca telefonda işlenir ve hemen silinir) ya da kimliğin yetkiliye gösterilmesi (ibraz). Bilgiler profille eşleşirse saklanmaz; eşleşmezse yalnızca yetkili onayı için tutulur ve talep sonuçlandıktan 30 gün sonra silinir. Saklanan: "onaylı" işareti, tarihi, yöntemi ve onaylayan. Kimlik fotoğrafı ve çipteki vesikalık fotoğraf alınmaz, yüz tanıma yapılmaz. Dayanak: m.5/1; turnuva kuralı gerektirdiğinde m.5/2-c ve f.
• Taraftar hesabının sporcu profiline bağlanması: taraftar olarak kaydolduysanız ad-soyadınız sporcu kayıtlarıyla karşılaştırılabilir ve olası eşleşmede size bildirim gönderilebilir; bağlama kimlik doğrulaması ve yönetici onayıyla yapılır. Dayanak: m.5/2-f.
• Maç kâğıdı (esame) görüntüsü (oyuncu adları ve forma numaraları): kadronun hızlı ve doğru girilmesi; görüntü otomatik okunur, sonucu yetkili kontrol eder. Dayanak: m.5/2-f.
• Otomatik hazırlanan içerikler: maç sonuçları ve istatistiklerinizden adınızın geçtiği maç haberleri otomatik yazılabilir; maçın oyuncusu gibi ödüller istatistiklerden otomatik hesaplanabilir. Yetkililer bunları düzeltebilir veya kaldırabilir. Dayanak: m.5/2-c ve f.
• Hesap, cihaz ve güvenlik kayıtları (oturum ve giriş kayıtları, IP adresi, cihaz türü, işletim sistemi ve uygulama sürümü, bildirim anahtarı, hata kayıtları): hesabın işletilmesi, bildirim gönderimi, bilgi güvenliği ve hataların giderilmesi. Dayanak: m.5/2-c ve f.
• Yorum, tepki ve anket oyları: yorumlar adınız ve takımınızla herkese açık görünür; anket oyları tek tek gösterilmez, yalnızca toplam sonuç yayımlanır. Dayanak: m.5/2-c. Ayrıntılar Kullanıcı Aydınlatma Metni'ndedir.
• Başvuru ve destek kayıtları: taleplerin karşılanması, hukuki yükümlülükler. Dayanak: m.5/2-c, ç veya e.

## Toplanma yöntemi
Verileriniz uygulamadaki ve ligmasasi.com'daki kayıt, profil, kadro, maç, medya ve istatistik ekranlarından, kimlik çipi okuma ve kamerayla çekilen fotoğraflardan, maç yayınlarının otomatik analizinden ve destek kanallarından elektronik ortamda toplanır. Bilgileri siz girebileceğiniz gibi turnuva sahibi, bölge ve takım sorumluları, maç görevlileri, yayıncı ve fotoğrafçılar da girebilir; başkalarının girdiği bilgilerin düzeltilmesini isteyebilirsiniz.

## Aktarım
• Turnuva sahibi, bölge ve takım sorumluları, hakem ve maç görevlileri: kadro, maç, katılım ve istatistik yönetimi; sağlık beyanının yalnızca verilip verilmediği.
• Uygulama kullanıcıları ve ziyaretçiler: ad-soyad, takım, maç, istatistik, ödül ve ceza bilgileri, maç görüntüleri; izin verdiyseniz fotoğrafınız; girdiyseniz boy ve kilonuz.
• Lig Masası'nın sosyal medya hesapları (Instagram vb.): maç sonuçları, puan durumu, istatistik listeleri ve maç kesitleri; fotoğrafınız yalnızca sosyal medya ve tanıtım izni verdiyseniz.
• Yurt içindeki hizmet sağlayıcı: İletiMerkezi (SMS doğrulama kodu).
• Yurt dışındaki hizmet sağlayıcılar: Supabase (AB – Frankfurt; veritabanı, dosya ve sunucu işlemleri); Google (Firebase: bildirim ve web barındırma; Gemini: maç kâğıdı okuma, maç yayınından gol ve önemli an bulma, maç haberi yazımı, fotoğraftan kafa kafaya görsel üretimi); Telegram (yönetici bildirimleri: yeni hesap, profil ve onay talepleri). Canlı yayınlar yayıncının YouTube kanalındadır; uygulama bağlantıyı açar. Hava durumu, saha adresi ve profesyonel lig skorları sağlayıcılarına kişisel veri iletilmez.
• Yurt dışındaki sağlayıcılara aktarım KVKK m.9 kapsamında, yalnızca yukarıda yazılan amaçlarla ve hizmetin gerektirdiği ölçüde yapılır.
• Yetkili kamu kurum ve kuruluşları ile yargı mercileri: hukuken geçerli talepler. Dayanak: m.5/2-ç.

## Saklama süreleri
• Profil, kimlik ve iletişim bilgileri: hesap silinene kadar. Hesap silinince telefon, TC özeti, kimlik onayı ve oturum kayıtları silinir; ad-soyad ve doğum tarihi maç kayıtlarının bütünlüğü için turnuva geçmişinde kalır (m.5/2-f). İsterseniz doğum tarihiniz de silinir.
• Maç, performans ve disiplin bilgileri ile maç görüntüleri: turnuva geçmişinin korunması için saklanır; talep hâlinde turnuva sahibiyle silme veya anonimleştirme değerlendirilir.
• Fotoğraflar: siz kaldırana, izni geri alana veya hesap silinene kadar. Sosyal medyada önceden yayımlanmış içerikler izin geri alınınca makul sürede kaldırılır.
• Boy ve kilo: siz silene veya hesap silinene kadar.
• Kimlik doğrulama talepleri: sonuçlandıktan 30 gün sonra; bekleyen okuma kayıtları en fazla 90 gün.
• Hata, cihaz, bildirim anahtarı, geri bildirim ve güvenlik kayıtları: en fazla 1 yıl.
• Sağlık beyanı ve onay kayıtları: hesap silinince hesapla bağı koparılarak ispat amacıyla 10 yıl.
Süresi dolan kayıtlar her ay yapılan imha işlemiyle silinir veya anonim hâle getirilir.

## 18 yaşından küçükler
18 yaşından küçük sporcuların kaydı turnuva sahibi aracılığıyla, velisinin veya vasisinin onayıyla yapılır; veli onayının alınmasından turnuva sahibi sorumludur. Veli veya vasi, bu metindeki hakları sporcu adına kullanabilir.

## Haklarınız (KVKK m.11)
Verilerinizin işlenip işlenmediğini öğrenme, işlenmişse bilgi isteme, işlenme amacını ve amaca uygun kullanılıp kullanılmadığını öğrenme, yurt içi ve yurt dışındaki alıcıları bilme, eksik veya yanlış verilerin düzeltilmesini, kanuni şartlarla silinmesini veya yok edilmesini ve bu işlemlerin alıcılara bildirilmesini isteme, yalnızca otomatik sistemlerle yapılan analiz sonucu aleyhinize bir sonuç çıkmasına itiraz etme ve hukuka aykırı işlemden doğan zararın giderilmesini isteme haklarına sahipsiniz.

## Başvuru
Başvurunuzu sistemde kayıtlı e-postanızla info@ligmasasi.com adresine, KEP ile raif.keskin.1@hs01.kep.tr adresine ya da güvenli elektronik veya mobil imzayla iletebilirsiniz. Başvurular en geç 30 gün içinde, kural olarak ücretsiz sonuçlandırılır; Kişisel Verileri Koruma Kurulu'na şikâyet hakkınız saklıdır. Açık rızaya dayalı tercihlerinizi uygulamadaki İzinlerim ekranından veya e-postayla istediğiniz zaman geri alabilirsiniz; geri alma önceki hukuka uygun işlemleri etkilemez.

## Çerezler
Uygulamada reklam veya izleme amaçlı çerez kullanılmaz. İnternet sitesine ilişkin bilgilendirme Çerez Aydınlatma Metni'ndedir (ligmasasi.com/cerez).

## Değişiklikler
Bu metin mevzuat ve hizmetteki değişikliklere göre güncellenebilir; güncel metin uygulamada ve ligmasasi.com'da yayımlanır.$izin$
 where version = '2026-11-v2' and key = 'privacy_notice';

create or replace function public.poster_blocked_photos()
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  with latest as (
    select distinct on (c.player_id, c.consent_type)
           c.player_id, c.consent_type, c.version, c.granted
      from public.player_consents c
     where c.consent_type in ('photo_publish', 'photo_social')
     order by c.player_id, c.consent_type, c.created_at desc
  ),
  blocked as (
    select p.id
      from public.players p
     where not exists (select 1 from latest l
                        where l.player_id = p.id and l.consent_type = 'photo_social'
                          and l.granted)
       and not exists (select 1 from latest l
                        where l.player_id = p.id and l.consent_type = 'photo_publish'
                          and l.granted and l.version = '2026-10-v1')
       -- Demo turnuvaların (vitrin) oyuncuları hariç.
       and not exists (select 1 from public.season_team_players stp
                         join public.seasons s on s.id = stp.season_id
                         join public.leagues lg on lg.id = s.league_id
                        where stp.player_id = p.id and coalesce(lg.is_demo, false))
  ),
  urls as (
    select p.photo_url as u from public.players p join blocked b on b.id = p.id
     where coalesce(p.photo_url, '') <> ''
    union
    select lp.photo_url from public.player_league_photos lp join blocked b on b.id = lp.player_id
     where coalesce(lp.photo_url, '') <> ''
  )
  select coalesce(array_agg(x), '{}')
    from (select u as x from urls
          union
          select c.cutout_url from public.player_photo_cutouts c join urls on urls.u = c.photo_url
           where coalesce(c.cutout_url, '') <> '') z
$$;
revoke all on function public.poster_blocked_photos() from public, anon;
grant execute on function public.poster_blocked_photos() to authenticated;

notify pgrst, 'reload schema';
