-- 20261204240000_consent_texts_final geri alma: 2026-11-v2 taslak metinleri
-- ve register_fan sürüm koşulu eski hâline döner.
begin;
update public.consent_items set title = $izin$Sporcu Aydınlatma Metni$izin$, checkbox = $izin$Sporcu Aydınlatma Metni'ni okudum, bilgilendirildim.$izin$, body = $izin$Son güncelleme: 12 Kasım 2026

## Veri sorumlusu
Kişisel verileriniz, veri sorumlusu sıfatıyla Raif Keskin tarafından 6698 sayılı Kişisel Verilerin Korunması Kanunu (KVKK) kapsamında işlenmektedir.
• E-posta: info@ligmasasi.com
• KEP: raif.keskin.1@hs01.kep.tr
• Web: ligmasasi.com
• İletişim KEP ve e-posta üzerinden yürütülür; ayrı posta adresi yoktur.

## İşlenen veriler, amaçlar ve hukuki dayanaklar
Bu metin sporcu verilerine özgüdür. Tüm kullanıcılara ait ortak veriler ile yorum, hata kaydı ve cihaz sayımı verileri Kullanıcı Aydınlatma Metni'nde açıklanmıştır.
• Kimlik bilgileri (ad, soyad, doğum tarihi): sporcu kaydı, yaş ve kontenjan kuralları, kayıt doğrulama. Dayanak: KVKK m.5/2-c; yaş ve kontenjan kontrolü için m.5/2-f.
• İletişim bilgileri (telefon; isteğe bağlı e-posta): hesap oluşturma, doğrulama, sporcu ve organizasyon iletişimi. Dayanak: m.5/2-c; bildirimler için m.5/2-f.
• Sporcu profili ve organizasyon bilgileri (takım, lig, forma numarası, mevki, müsabaka katılımı): profil, kadro ve fikstür yönetimi. Dayanak: m.5/2-c.
• Maç ve performans bilgileri (tarih, yer, takımlar, skor, gol, asist, kart ve ilgili istatistikler): maç sonuçlarının kaydı, skor ve istatistik hizmetleri. Dayanak: m.5/2-c.
• Profil fotoğrafı (isteğe bağlı): profilin görselleştirilmesi, isteğe bağlı görüntüleme ve paylaşım. Dayanak: m.5/1 (açık rıza).
• Boy ve kilo (isteğe bağlı): girilirse profilde herkese açık gösterilir; girilmezse kimseye gösterilmez. Dayanak: m.6/3-a (açık rıza).
• İşlem güvenliği bilgileri (IP adresi, giriş-çıkış ve log kayıtları): bilgi güvenliği ve yetkisiz erişimin önlenmesi. Dayanak: m.5/2-f.
• Başvuru ve destek kayıtları: taleplerin karşılanması, hukuki yükümlülükler. Dayanak: m.5/2-c, ç veya e.
• Sağlık beyanı ("katılmama engel bir sağlık durumum bulunmamaktadır" beyanı, tarihi ve metin sürümü; rapor, teşhis, hastalık veya ilaç bilgisi alınmaz): katılım güvenliği ve beyanın ispatı. Dayanak: m.6/3-a (açık rıza).
• TC kimlik numarası (yalnızca turnuva kuralı gerektiriyorsa; açık olarak saklanmaz, yalnızca geri çevrilemez özeti tutulur): mükerrer kaydın önlenmesi, kayıt doğrulama. Dayanak: m.5/2-f.
• Kimlik doğrulama (isteğe bağlı; kimlik çipinden NFC ile okunan ad, soyad, doğum tarihi ve kartın arka yüz fotoğrafı): fotoğraf yalnızca telefonda işlenip hemen silinir; bilgiler profille eşleşirse saklanmaz, eşleşmezse yalnızca yetkili onayı için tutulur ve talep sonuçlandıktan 30 gün sonra silinir. Saklanan: "onaylı" işareti, tarihi ve yöntemi. Yüz tanıma yapılmaz. Dayanak: m.5/1; turnuva kuralı gerektirdiğinde m.5/2-c ve f.
• Maç kâğıdı (esame) görüntüsü (oyuncu adı ve forma numaraları): kadro ve maç kayıtlarının hızlı ve doğru girilmesi. Dayanak: m.5/2-f.

## Toplanma yöntemi
Verileriniz uygulamadaki kayıt, profil, maç ve istatistik ekranları ile destek kanalları üzerinden elektronik ortamda toplanır. Bilgileri siz girebileceğiniz gibi turnuva sahibi, organizatör, takım sorumlusu veya maç görevlileri de girebilir; başkalarının girdiği bilgiler için düzeltme isteyebilirsiniz.

## Aktarım
• Turnuva sahibi, organizatör, takım yetkilileri ve maç görevlileri: kadro, maç ve istatistik yönetimi.
• Uygulama kullanıcıları ve ziyaretçiler: ad-soyad, takım, maç sonucu ve istatistikler; rıza verilmişse profil fotoğrafı, girilmişse boy ve kilo.
• Barındırma, veritabanı, yazılım ve teknik destek sağlayıcıları: uygulamanın işletilmesi ve güvenliği.
• Yetkili kamu kurumları ve yargı mercileri: hukuken geçerli talepler.
• SMS ve bildirim sağlayıcıları (İletiMerkezi – Türkiye; Google Firebase): doğrulama kodu ve bildirim.
• Yurt dışındaki sağlayıcılar (Supabase – AB/Frankfurt; Google Firebase ve Gemini; OpenWeather; Telegram): barındırma, bildirim, maç kâğıdı okuma, hava durumu (kişisel veri iletilmez), yönetici bildirimleri. Aktarım KVKK m.9 kapsamında veri işleme sözleşmeleri ve uygun güvencelerle yapılır.

## Saklama süreleri
• Profil, kimlik ve iletişim bilgileri: hesap silinene kadar. Hesap silinince telefon, TC özeti, kimlik onayı ve oturum kayıtları silinir; ad-soyad ve doğum tarihi turnuva geçmişinde kalır.
• Maç ve performans istatistikleri: turnuva geçmişinin korunması için ad-soyadla birlikte kalır; talep hâlinde turnuva sahibiyle silme veya anonimleştirme değerlendirilir.
• Profil fotoğrafı: kaldırılana, rıza geri alınana veya hesap silinene kadar.
• Boy ve kilo: silinene, rıza geri alınana veya hesap silinene kadar.
• Destek, hata ve güvenlik kayıtları: en fazla 1 yıl.
• Sağlık beyanı ve onay kayıtları: hesap silinince hesapla bağı koparılarak ispat amacıyla 10 yıl.

## Haklarınız (KVKK m.11)
Verilerinizin işlenip işlenmediğini öğrenme, bilgi isteme, amacını ve alıcılarını öğrenme, düzeltme, silme veya yok edilmesini isteme, bunların alıcılara bildirilmesini isteme, otomatik analiz sonucuna itiraz etme ve zararın giderilmesini isteme haklarına sahipsiniz.

## Başvuru
info@ligmasasi.com (sistemde kayıtlı e-postanızla), KEP (raif.keskin.1@hs01.kep.tr) veya güvenli elektronik/mobil imza ile başvurabilirsiniz. Başvurular en geç 30 gün içinde ücretsiz sonuçlandırılır; Kurula şikâyet hakkınız saklıdır. Açık rızaya dayalı tercihlerinizi uygulamadaki tercih ekranlarından veya e-postayla geri alabilirsiniz.

## Çerezler
Çerez bilgilendirmesi Çerez Aydınlatma Metni'ndedir (ligmasasi.com/cerez). Reklam amaçlı çerez kullanılmaz.$izin$
 where version = '2026-11-v2' and key = 'privacy_notice';
update public.consent_items set title = $izin$Sağlık Beyanının İşlenmesi (Açık Rıza)$izin$, checkbox = $izin$Sağlık beyanımın bu metinde belirtilen şekilde işlenmesine açık rıza veriyorum.$izin$, body = $izin$Sporcu Kişisel Verilerinin İşlenmesine İlişkin Açık Rıza Metni — Bölüm 6
Veri sorumlusu: Raif Keskin · info@ligmasasi.com · KEP: raif.keskin.1@hs01.kep.tr

Katıldığım turnuvada futbol veya diğer spor müsabakalarını oynamama engel bir sağlık durumum bulunmadığına ilişkin beyanımın kaydedilmesine ve saklanmasına açık rıza veriyorum. Bu beyan bir sağlık raporu değildir; hastalık, ilaç, teşhis veya rapor bilgisi istenmez ve kaydedilmez.

• İşlenecek veri: "Katılmama engel bir sağlık durumum bulunmamaktadır" beyanım, tarihi ve metin sürümü.
• Amaç: Turnuva katılımının güvenliği; beyanın verildiğinin ve riskin bilinçli kabulünün ispatı.
• Erişebilecekler: Sistem yöneticisi, turnuva sahibi ve yetkili turnuva görevlileri (yalnızca beyanın verilip verilmediği; içerik herkese açık yayımlanmaz).
• Saklama: Hesabım silinene kadar; silindiğinde hesapla bağı koparılarak ispat amacıyla 10 yıl.

Sağlık beyanı turnuvaya katılımın şartı olduğundan, rıza vermemem hâlinde ilgili turnuvalara katılımım mümkün olmayabilir; üyeliğim ve diğer hizmetler bundan etkilenmez. Beyan, katıldığım turnuva ve sezon için geçerlidir ve yeni turnuva/sezonda yeniden alınır.

## Rızanın geri alınması
Açık rızamı gerekçe göstermeden, her işlem için ayrı ayrı, uygulamadaki tercih ekranlarından veya info@ligmasasi.com üzerinden geri alabilirim. Geri alma, önceki hukuka uygun işlemleri geçersiz kılmaz; başka işleme sebebi kalmayan verilerim silinir, yok edilir veya anonim hâle getirilir.$izin$
 where version = '2026-11-v2' and key = 'health_data';
update public.consent_items set title = $izin$Profil Fotoğrafının Uygulamada Gösterilmesi$izin$, checkbox = $izin$Profil fotoğrafımın uygulamada (profil, kadro ve maç ekranları) gösterilmesine açık rıza veriyorum.$izin$, body = $izin$Açık Rıza Metni — Bölüm 2

Yüklediğim veya profilim için iletilen profil fotoğrafımın; profilimin tanınması, takım kadrolarında ve maç ekranlarında diğer sporculardan ayırt edilmem amacıyla kaydedilmesine, saklanmasına ve Lig Masası uygulamasında gösterilmesine ilişkin tercihimdir.

• İşlenecek veri: Profil fotoğrafı.
• Gösterileceği yerler: Sporcu profili, takım kadrosu ve maç ekranları.
• Erişebilecekler: Uygulamayı (mobil ve web) kullanan üyeler ve turnuvaları görüntüleyen ziyaretçiler.
• Saklama: Rızamı geri alana, fotoğrafımı kaldırana veya hesabımı silene kadar.

Bu rıza; fotoğrafımın reklam, sponsor tanıtımı, sosyal medya paylaşımı veya diğer tanıtım faaliyetlerinde kullanılmasını kapsamaz (bkz. sosyal medya ve tanıtım izni). Rıza vermezsem fotoğrafım yalnızca bana görünür.$izin$
 where version = '2026-11-v2' and key = 'photo_publish';
update public.consent_items set title = $izin$Fotoğrafın Sosyal Medya ve Tanıtımda Kullanılması$izin$, checkbox = $izin$Profil fotoğrafımın Lig Masası'nın sosyal medya hesaplarında ve tanıtım içeriklerinde kullanılmasına açık rıza veriyorum.$izin$, body = $izin$Açık Rıza Metni — Bölüm 3

Profil fotoğrafımın; turnuva ve organizasyonların tanıtılması, duyuruların yapılması, sporcu ve takım başarılarının paylaşılması amacıyla Lig Masası'nın sosyal medya hesaplarında, internet sitesinde ve dijital tanıtım içeriklerinde kullanılmasına ilişkin tercihimdir.

• İşlenecek veri: Profil fotoğrafı.
• Yayın ortamları: Lig Masası'nın Instagram ve diğer sosyal medya hesapları, ligmasasi.com ve dijital tanıtım içerikleri (maç afişi, haftanın enleri, gol kesiti vb.).
• Erişebilecekler: Bu ortamlara erişebilen herkes.
• Süre: Rızamı geri alana kadar. Geri alma sonrasında yeni içeriklerde kullanılmaz; önceden yayımlanmış içerikler makul sürede kaldırılır.

Bu izni vermemem, fotoğrafımın uygulama içinde gösterilmesine ilişkin ayrı tercihimi etkilemez. Sosyal medyada yayımlanan içeriklerin başkalarınca kaydedilebileceği veya yeniden paylaşılabileceği konusunda bilgilendirildim.$izin$
 where version = '2026-11-v2' and key = 'photo_social';
insert into public.consent_items (version, key, sort_order, title, checkbox, body, required)
values ('2026-11-v2', 'height_weight', 60, $izin$Boy ve Kilo Bilgilerinin Profilde Gösterilmesi$izin$, $izin$Girdiğim boy ve kilo bilgilerimin profilimde herkese açık gösterilmesine açık rıza veriyorum.$izin$, $izin$Açık Rıza Metni — Bölüm 4

İsteğe bağlı olarak girdiğim boy ve kilo bilgilerimin kaydedilmesine ve sporcu profilimde herkese açık gösterilmesine ilişkin tercihimdir.

• İşlenecek veriler: Boy ve kilo.
• Amaç: Sporcu profilinin kişiselleştirilmesi ve bu bilgilerin profilde gösterilmesi.
• Gösterileceği yer ve erişebilecekler: Profilimin künye bölümü; uygulamayı (mobil ve web) kullanan tüm üyeler ve ziyaretçiler.
• Saklama: Bilgileri silene, rızamı geri alana veya hesabımı silene kadar.

Bu bilgileri girmek tamamen isteğe bağlıdır. Girmediğim sürece boy ve kilo bilgilerim hiçbir kullanıcıya gösterilmez; girdiğim bilgileri profil düzenleme ekranından istediğim zaman silebilirim.$izin$, false)
on conflict do nothing;
update public.consent_versions set note = replace(note, ' · 2026-12-04 tamamlandı (taslak)', '') where version = '2026-11-v2';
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
     or coalesce(p_terms_version, '') <> '2026-11-v1' then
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
commit;
notify pgrst, 'reload schema';
