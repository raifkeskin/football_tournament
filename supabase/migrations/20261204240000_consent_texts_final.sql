-- İzin metinleri tamamlandı (2026-12-04).
--
-- 1. Onay penceresindeki 2026-11-v2 metinleri (TASLAK; yürürlük 2098, yalnız
--    admin + consent_preview_users görüyor) güncel uygulamaya göre
--    tamamlandı: aydınlatma metni (maç görüntüleri, disiplin, otomatik
--    analizler, sağlayıcı listesi, saklama süreleri, 18 yaş altı), fotoğraf
--    izinleri (dekupe, afişler, kafa kafaya görsel) ve sağlık beyanı başlığı.
--    Boy-kilo kutusu kaldırıldı (karar: girilirse herkese açık; dayanak
--    alenileştirme). v2'ye henüz kimse onay vermediği için aynı sürüm
--    güncellendi; yürürlüğe alma ayrı karar (effective_from = now()).
-- 2. register_fan: yeni taraftar üyelik koşulları sürümü (2026-12-v2) de
--    kabul edilir; eski sürümler 2026-11-v1 göndermeye devam eder.
--
-- Geri alma: supabase/manual/rollback_20261204240000_consent_texts_final.sql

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
• Yurt dışına aktarım KVKK m.9 kapsamında, hizmet sağlayıcılarla yapılan sözleşmeler ve uygun güvenceler çerçevesinde yapılır; bu aktarımlar için açık rızanıza dayanılmaz.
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
18 yaşından küçük sporcuların sağlık beyanı ve açık rıza tercihleri velisi veya vasisi tarafından verilir.

## Haklarınız (KVKK m.11)
Verilerinizin işlenip işlenmediğini öğrenme, işlenmişse bilgi isteme, işlenme amacını ve amaca uygun kullanılıp kullanılmadığını öğrenme, yurt içi ve yurt dışındaki alıcıları bilme, eksik veya yanlış verilerin düzeltilmesini, kanuni şartlarla silinmesini veya yok edilmesini ve bu işlemlerin alıcılara bildirilmesini isteme, yalnızca otomatik sistemlerle yapılan analiz sonucu aleyhinize bir sonuç çıkmasına itiraz etme ve hukuka aykırı işlemden doğan zararın giderilmesini isteme haklarına sahipsiniz.

## Başvuru
Başvurunuzu sistemde kayıtlı e-postanızla info@ligmasasi.com adresine, KEP ile raif.keskin.1@hs01.kep.tr adresine ya da güvenli elektronik veya mobil imzayla iletebilirsiniz. Başvurular en geç 30 gün içinde, kural olarak ücretsiz sonuçlandırılır; Kişisel Verileri Koruma Kurulu'na şikâyet hakkınız saklıdır. Açık rızaya dayalı tercihlerinizi uygulamadaki İzinlerim ekranından veya e-postayla istediğiniz zaman geri alabilirsiniz; geri alma önceki hukuka uygun işlemleri etkilemez.

## Çerezler
Uygulamada reklam veya izleme amaçlı çerez kullanılmaz. İnternet sitesine ilişkin bilgilendirme Çerez Aydınlatma Metni'ndedir (ligmasasi.com/cerez).

## Değişiklikler
Bu metin mevzuat ve hizmetteki değişikliklere göre güncellenebilir; güncel metin uygulamada ve ligmasasi.com'da yayımlanır.$izin$
 where version = '2026-11-v2' and key = 'privacy_notice';

update public.consent_items set body = $izin$Sporcu Açık Rıza Metni · Sağlık Beyanı
Veri sorumlusu: Raif Keskin (Lig Masası) · info@ligmasasi.com · KEP: raif.keskin.1@hs01.kep.tr

Katıldığım turnuvada müsabakaları oynamama engel bir sağlık durumum bulunmadığına ilişkin beyanımın kaydedilmesine ve saklanmasına açık rıza veriyorum. Bu beyan bir sağlık raporu değildir; hastalık, ilaç, teşhis veya rapor bilgisi istenmez ve kaydedilmez.

• İşlenecek veri: "Katılmama engel bir sağlık durumum bulunmamaktadır" beyanım, tarihi ve metin sürümü.
• Amaç: Turnuva katılımının güvenliği; beyanın verildiğinin ve riskin bilinçli kabulünün ispatı.
• Erişebilecekler: Sistem yöneticisi, turnuva sahibi ve yetkili turnuva görevlileri; yalnızca beyanın verilip verilmediğini görürler, içerik herkese açık yayımlanmaz.
• Saklama: Hesabım silinene kadar; silindiğinde hesapla bağı koparılarak ispat amacıyla 10 yıl.

Sağlık beyanı turnuvaya katılımın şartıdır; rıza vermezsem ilgili turnuvaya katılımım mümkün olmayabilir, üyeliğim ve diğer hizmetler bundan etkilenmez. Beyan, katıldığım turnuva ve sezon için geçerlidir ve yeni turnuva veya sezonda yeniden alınır.

## Rızanın geri alınması
Açık rızamı gerekçe göstermeden, uygulamadaki İzinlerim ekranından veya info@ligmasasi.com üzerinden geri alabilirim. Geri alma, önceki hukuka uygun işlemleri geçersiz kılmaz; başka işleme sebebi kalmayan verilerim silinir, yok edilir veya anonim hâle getirilir.$izin$
 where version = '2026-11-v2' and key = 'health_data';

update public.consent_items
   set title = 'Fotoğrafın Uygulamada Gösterilmesi',
       checkbox = 'Profil ve turnuva fotoğrafımın uygulamada (profil, kadro, diziliş, maç ve istatistik ekranları) gösterilmesine açık rıza veriyorum.',
       body = $izin$Sporcu Açık Rıza Metni · Fotoğrafın Uygulamada Gösterilmesi

Yüklediğim veya profilim için yüklenen profil ve turnuva fotoğrafımın; tanınmam ve diğer sporculardan ayırt edilmem amacıyla kaydedilmesine, saklanmasına ve Lig Masası uygulamasında (mobil ve web) gösterilmesine ilişkin tercihimdir.

• İşlenecek veri: Profil ve turnuva fotoğrafım ile arka planı kaldırılmış (dekupe) hâli.
• Gösterileceği yerler: Sporcu profili ve kartı, takım kadrosu ve diziliş, maç ekranları, istatistik listeleri, uygulama içindeki anketler ve haberler.
• Erişebilecekler: Uygulamayı kullanan üyeler ve turnuvaları görüntüleyen ziyaretçiler.
• Saklama: Rızamı geri alana, fotoğrafımı kaldırana veya hesabımı silene kadar.

Bu rıza, fotoğrafımın afişlerde, sosyal medya paylaşımlarında ve diğer tanıtım içeriklerinde kullanılmasını kapsamaz (bkz. Sosyal Medya ve Tanıtım izni). Rıza vermezsem fotoğrafım yalnızca bana görünür.$izin$
 where version = '2026-11-v2' and key = 'photo_publish';

update public.consent_items
   set checkbox = 'Profil ve turnuva fotoğrafımın afişlerde, tanıtım içeriklerinde ve Lig Masası''nın sosyal medya hesaplarında kullanılmasına açık rıza veriyorum.',
       body = $izin$Sporcu Açık Rıza Metni · Sosyal Medya ve Tanıtım

Profil ve turnuva fotoğrafımın; turnuvaların tanıtılması, duyuruların yapılması, sporcu ve takım başarılarının paylaşılması amacıyla afişlerde ve tanıtım içeriklerinde kullanılmasına ve Lig Masası'nın sosyal medya hesaplarında paylaşılmasına ilişkin tercihimdir.

• İşlenecek veri: Profil ve turnuva fotoğrafım, arka planı kaldırılmış (dekupe) hâli ve fotoğrafımdan otomatik üretilen görseller (ör. Dev Randevu afişindeki kafa kafaya görsel).
• Kullanılacağı içerikler: Maç önü, maç günü, sonuç, puan durumu ve krallık afişleri, bireysel sezon afişi, haftanın enleri ve gol kartı görselleri.
• Yayın ortamları: Lig Masası'nın Instagram ve diğer sosyal medya hesapları, ligmasasi.com ve turnuva yetkililerinin uygulamadan paylaştığı afişler.
• Görsel üretimi: Kafa kafaya görsel için fotoğrafım Google Gemini hizmetine (yurt dışı) gönderilir; kişi başına bir kez üretilir ve Lig Masası'nda saklanır.
• Erişebilecekler: Bu ortamlara erişebilen herkes.
• Süre: Rızamı geri alana kadar. Geri alınca yeni içeriklerde kullanılmaz; önceden yayımlanmış içerikler makul sürede kaldırılır.

Bu izni vermemem, fotoğrafımın uygulama içinde gösterilmesine ilişkin ayrı tercihimi etkilemez. Sosyal medyada yayımlanan içeriklerin başkalarınca kaydedilebileceği veya yeniden paylaşılabileceği konusunda bilgilendirildim.$izin$
 where version = '2026-11-v2' and key = 'photo_social';

delete from public.consent_items where version = '2026-11-v2' and key = 'height_weight';

update public.consent_versions
   set note = coalesce(note, '') || ' · 2026-12-04 tamamlandı (taslak)'
 where version = '2026-11-v2';

-- Taraftar kaydı: iki koşul sürümü de geçerli.
CREATE OR REPLACE FUNCTION public.register_fan(p_phone text, p_code text, p_password text, p_first text, p_last text, p_province_id integer, p_district_id integer, p_terms_version text, p_terms_accepted boolean, p_player_answer text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_raw text := public.phone_raw10(p_phone);
  v_first text := btrim(coalesce(p_first, ''));
  v_last text := btrim(coalesce(p_last, ''));
  v_uid uuid;
  v_otp text;
begin
  if not public.self_registration_enabled() then
    return 'disabled';
  end if;
  if v_raw is null or v_raw !~ '^5[0-9]{9}$' then
    return 'invalid_phone';
  end if;
  if length(v_first) < 2 or length(v_last) < 2
     or length(v_first) > 40 or length(v_last) > 40 then
    return 'invalid_name';
  end if;
  if p_password is null or length(p_password) not between 6 and 10
     or p_password !~ '[^A-Za-z]' then
    return 'weak_password';
  end if;
  if not coalesce(p_terms_accepted, false)
     or coalesce(p_terms_version, '') not in ('2026-11-v1', '2026-12-v2') then
    return 'terms_required';
  end if;
  if (p_province_id is null) <> (p_district_id is null)
     or (p_province_id is not null and not exists (
       select 1 from public.turkey_districts
        where id = p_district_id and province_id = p_province_id)) then
    return 'invalid_location';
  end if;
  if exists (
    select 1 from auth.users where email = v_raw || '@masterclass.com'
  ) then
    return 'has_account';
  end if;
  v_otp := public._otp_consume(v_raw, p_code);
  if v_otp <> 'ok' then
    return v_otp;
  end if;
  v_uid := public.set_phone_account_password(
    v_raw, p_password, false, v_first || ' ' || v_last
  );
  update public.app_users
     set role = 'fan'
   where auth_uid = v_uid::text;
  insert into public.fan_members (
    user_id, phone_raw10, first_name, last_name, province_id, district_id,
    terms_version, terms_accepted_at
  ) values (
    v_uid, v_raw, v_first, v_last, p_province_id, p_district_id,
    p_terms_version, now()
  );
  perform public._fan_record_matches(v_uid, v_first, v_last, p_player_answer, v_raw);
  return 'ok';
end;
$function$;

notify pgrst, 'reload schema';
