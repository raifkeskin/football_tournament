# Yapılacak Geliştirme Notları

Konuşmalarda "nota ekleyelim" denilen fikirler. Her madde geliştirmeden önce ayrıca planlanır.

---

## 1. Yaş sınırı ve yaş kontenjanı (turnuva kuralları)
_Eklendi: 2026-10-03_

- Turnuvalar genelde **35+** yaş grubunda oynanıyor. Yaş sınırı turnuva kurallarında tanımlanacak.
- **Kontenjan kuralı:** Yaş sınırının altındaki belirli doğum yıllarından sınırlı sayıda oyuncu oynatılabilecek.
  - Örnek: 40 yaş altı için **1989-1990-1991** doğumlu en fazla **3 oyuncu**.
- Turnuva (sezon) ayarlarında tanımlanabilir olmalı:
  - Alt yaş sınırı (ya da en geç doğum yılı)
  - Kontenjan doğum yılları (aralık)
  - Kontenjan oyuncu sayısı
- Sistem kuralı aşan kadro eklemesini uyarmalı ya da engellemeli.
- **Netleşecek:** Kontenjan **kadrodaki** oyuncu sayısını mı, **sahada aynı anda** oynayan oyuncu sayısını mı sınırlıyor? (Sahadaki sınır maç içi takip gerektirir.)
- Not: 18 yaş altı oyuncu yok, bu yüzden KVKK'da veli onayı gerekmiyor.

## 2. Turnuva düzenleme başvurusu ve fiyatlandırma akışı
_Eklendi: 2026-10-03_

Uygulama içinden turnuva düzenlemek isteyenler için başvuru akışı:

1. **Tanıtım:** Uygulamanın neler sunduğunu anlatan kısa bir bilgilendirme.
2. **Ücret bilgisi:** Fiyatlandırmanın nasıl işlediğine dair kısa açıklama.
3. **Sorular:** Kullanıcıdan şu bilgiler alınır:
   - Takım sayısı
   - Grup sayısı
   - Toplam oynanacak maç sayısı
4. **Fiyat görseli:** Cevaplara göre hesaplanan fiyatlandırma görsel olarak gösterilir.
5. **Başvuru gönderimi:** Başvuru yöneticiye iletilir (mevcut Telegram bildirimine bağlanabilir).
6. **Turnuva Sahibi Sözleşmesi kabulü:** Başvurunun son adımında alınır (KVKK planıyla bağlantılı). Organizatör sorumluluğu, sigorta ve veri sorumlusu rolleri bu sözleşmede yer alır.

- **Netleşecek:** Fiyatlandırma modeli (maç başı, takım başı, sabit paket?).

## 3. Fikstür kurası (lig aşaması eşleşmeleri) — YAPILDI (2026-10-03)

- Fikstür Planlama → grup seçilince **Kura** satırı. Grupta maç varsa kura çekilemez.
- Tek maç / rövanşlı, sezon ayarındaki **Rövanşlı** anahtarından alınır.
- Herkes herkesle; her hafta bir takım en fazla bir maç; tek sayıda takımda bay. Ev sahibi sayıları dengelenir; rövanşta ev sahibi değişir.
- Önizleme: başlangıç haftası değiştirilebilir, **Yeniden Çek / İptal / Kaydet**. Maçlar tarih-saat belirsiz, tek istekte kaydedilir.
- Haftalık tekrarla (2 takımlı gruplar) da Fikstür Planlama'da.

## 4. KVKK onayı olmayan oyuncunun esameye eklenmemesi (market sonrası)
_Eklendi: 2026-10-03_

- Şimdilik **uygulanmayacak**: onayı olmayan oyuncu kadroda ve esamede yer alabilir, sadece uyarı/bilgi gösterilir.
- Uygulama markete çıkıp yeni turnuvalar açıldığında: KVKK + sağlık onayı vermemiş oyuncu **maç esamesine eklenemez**.
- Mevcut turnuvalara geriye dönük uygulanıp uygulanmayacağı o zaman kararlaştırılacak (turnuva bazlı ayar olabilir).

## 5. Bildirime dokununca ilgili sayfanın açılması (deep link) — BÜYÜK ÖLÇÜDE YAPILDI
_Eklendi: 2026-10-03 · Güncellendi: 2026-10-18_

- **Çalışıyor** (`notification_router.dart`, web + APK): maç bildirimleri (gol, canlı, sonuç, saat değişikliği, hatırlatma) → maç detayı; haber → Turnuva Sayfası Haberler (haber açık); kadro talebi, Instagram onayı, yayın uyuşmazlığı → Bekleyen Onaylar; ceza → Ceza Yönetimi.
- **Kalan (düşük):** "haftanın fikstürü açıklandı" gibi bir bildirim henüz yok; eklenirse `fixture-<sezon>:<hafta>` türüyle Turnuva Sayfası Fikstür sekmesinin o haftası açılır. `roster-` (talebiniz onaylandı) ve `penaltyok-` bildirimleri yalnız uygulamayı açar.

## 7. Sponsor bölümü — YAPILDI (2026-10-07)
_Eklendi: 2026-10-07_

- **Kararlar:** Sponsorlar **turnuvaya** bağlı (sezona değil). İki tür: **ana sponsor** ve **alt sponsor**. Alanlar: ad, logo, (isteğe bağlı) link, sıra, aktif/pasif.
- **Yetki:** Yalnızca admin ve o turnuvanın kurucu başkanları ekler/düzenler. "Sponsor Yönetimi" kartı başkalarına (bölge sorumlusu dahil) görünmez.
- **Gösterim:** Şimdilik **yalnızca ana sayfada**, turnuva bandının hemen altında ince beyaz şerit (taslaktaki 2. seçenek). Şerit sırayla döner: önce ana sponsorlar (birden fazla olabilir, sıralarına göre), ardından alt sponsorlar.
- **Süreler turnuva ayarında:** Turnuva Ekle/Düzenle popup'ına "Sponsor gösterim süresi" alanı: **ana sponsor** (öneri varsayılan 8 sn) ve **alt sponsor** (öneri 4 sn) ayrı ayrı.
- **Ayrıntılar:** Sponsor yoksa şerit hiç çıkmaz; logoya dokununca link açılır; şeritte "ANA SPONSOR" / "SPONSOR" etiketi; ekran arka plandayken dönüş durur.
- Yan menüdeki ayrı "Sponsorlar" sayfası şimdilik **yok** (ileride istenirse taslağı hazır).
- Mağaza beyanı değişmez (yeni kullanıcı verisi yok).

## 8. Yetkisiz ekran koruması (ortak yetki kapısı)
_Eklendi: 2026-10-07_

- Tek ortak bileşen: her yönetim ekranı hangi rollerin girebileceğini söyler (ör. admin + kurucu başkan). Yetkisiz kişi ekranı görmez; "Bu ekrana erişim yetkiniz yok" kartı + Geri.
- Deneme `app_errors` tablosuna ve Telegram'a "yetkisiz ekran denemesi: ekran, rol" diye düşer (gözden kaçan menü/düğme hemen fark edilir).
- Veritabanı "yetkiniz yok" (RLS) dediğinde teknik mesaj yerine anlaşılır uyarı.
- Kapsam: ~15 yönetim ekranı, tahmini yarım gün. Sponsor ekranı bu yapıyla kurulabilir.

**Yapılacaklar özeti (2026-10-18):**
1. `AccessGate(roles: [...], child: ...)` bileşeni: `AppSession` rolüne bakar; yetki yoksa ekran yerine "Bu ekrana erişim yetkiniz yok" kartı + Geri düğmesi.
2. Her yönetim ekranının girişine sarılır (Turnuva / Takım / Lisans / Fikstür Planlama / Canlı Kura / Ceza / Haber / Sponsor / Hakem / Bekleyen Onaylar / admin panelleri). Rol listesi rol hiyerarşisine göre (admin > kurucu başkan > bölge sorumlusu > futbolcu > misafir; üst rol alttakinin yetkisini taşır, yalnız kendi turnuvası).
3. Yetkisiz deneme `app_errors`'a `screen` + `last_role` ile yazılır, Telegram'a düşer.
4. Ortak hata çevirisi: PostgrestException 42501 / RLS → "Bu işlem için yetkiniz yok."
5. Veritabanı tarafı değişmez (RLS zaten asıl koruma); bu katman kullanıcı deneyimi ve erken uyarı içindir.

## 9. App Store incelemesi: ekran kaydı + bilgi cevabı (iOS 1.0)
_Eklendi: 2026-10-08_

- Apple 1.0'ı **Guideline 2.1 – Information Needed** ile geri çevirdi (yeni geliştirici hesabı için ek bilgi istiyor). Kod değişikliği gerekmiyor; aynı derleme yeniden incelemeye girer.
- **Ekran kaydı eşimin iPhone'uyla çekilecek** (gerçek cihaz + güncel iOS şart; uygulama TestFlight'tan kurulacak). Kayıt uygulamanın açılışıyla başlamalı:
  1. Açılış → giriş ekranı
  2. "Kayıt Ol" → talep gönderme ve "admin onayından sonra şifre gelir" mesajı
  3. "Misafir olarak devam et" → puan durumu, fikstür, maç detayı, haberler, oyuncu/takım sayfaları
  4. Demo hesapla giriş (5000000000 / demo2026) → profil, takım, maç, bildirimler
  5. **Hesap silme ayrı bir test hesabıyla** (demo hesabı silinmesin!): Profil → Çıkış Yap → Hesabımı Sil → onay → giriş ekranı
- Silme testi hesabı: **500 000 00 01 / demotest** ("Demo Test", iki demo turnuvasında kurucu başkan). Silindikten sonra tekrar gerekirse Claude aynı kimlikle (`…0000000000ab`) yeniden açabilir. Demo hesabı 2026-10-08'de yanlışlıkla silinmiş, aynı kimlikle geri açıldı.
- Video + İngilizce cevap metni hem Resolution Center'a cevap olarak hem de App Review Information → Notes alanına eklenecek. Metinde: amaç/kitle, misafir modu + demo hesap, kayıt akışı, hesap silme yeri, herkese açık kullanıcı içeriği olmadığı (haberleri yalnızca admin girer, yorum/sohbet yok), ücretli özellik yok, dış servisler (Supabase, Firebase Hosting, YouTube, Telegram), bölge farkı yok, düzenlemeye tabi alan değil.
- Göndermeden önce: demo hesabın rolüne bak (Apple her hesap türü için giriş bilgisi istiyor, gerekirse yönetici demo hesabı da ekle); mağazada yalnızca Türkiye seçiliyse 5. maddeyi buna göre düzelt.
- **2026-10-08 13:43 gönderildi:** kesilmiş video (`~/Downloads/iosVideo_apple.mp4`, açılıştan kayıt talebine 2:34, sessiz) + İngilizce metin Resolution Center'a yazıldı; durum "Ready for Review".

## 10. Sezon verisini CDN'den sunmak (ölçek: binlerce eşzamanlı kullanıcı)
_Eklendi: 2026-10-11_

- **Ne:** Sezonun takım, kadro, fikstür ve grup verisi değiştiğinde JSON dosyası olarak CDN'e yazılır. Açılışta herkes bu dosyayı okur, veritabanına sorgu gitmez.
- **Neden bekliyor:** Sürüm önbelleği (data_versions) açılış yükünün büyük kısmını aldı. CDN'in getirisi asıl maç günü: sezon sayacı her golde arttığı için açılışlar yine veritabanına gidiyor.
- **Karar ölçütü:** Pro'ya geçince 500–1.000 kişilik test yapılacak. Maç günü açılışları veritabanını zorlarsa önce daha basit adım denenecek: sezonun tüm verisini tek istekte döndüren veritabanı fonksiyonu (8 sorgu → 1). CDN ancak o da yetmezse yapılacak.
- **Dikkat:**
  - Gizli ve demo turnuvalar herkese açık CDN'den sunulamaz; onlar veritabanından okumaya devam eder.
  - Dosyayı her değişiklikte yeniden üreten bir mekanizma gerekir (tetikleyici → Edge Function → Storage).
- **Tahmini iş:** ~1 gün.

## 13. Halısaha videolarından gol kesitleri (dakikasız)
_Eklendi: 2026-10-14_

- **Şu an:** Kesitler, maç detayındaki gol dakikalarının çevresinde aranıyor (maç başına ~0,04 $). Sezonda "Gol Dakikası" kapalıysa (halısaha) onaylı gol videoları herkese görünüyor, ama YZ analizini yalnız admin başlatabiliyor ve tüm video taranıyor; tahmini maliyet sınırı aşarsa analiz başlamıyor.
- **Sorun:** Dakika yoksa 60 dakikanın tamamını taramak gerekir. Tahmini maliyet kamera başına 0,40–0,60 $, yani mevcut 0,50 $/maç limitine takılır. Bazı halısahalarda iki kamera var; bu da maliyeti ikiye katlar.
- **Önerilen yol:**
  - Başlama vuruşu bulunur, iki kamera bununla senkronlanır.
  - Video düşük kare hızında (ör. 10 sn'de 1 kare) taranır, yalnız kutlama ve santra anları işaretlenir. Maçtaki gol sayısı ve sırası bilindiği için sonuç doğrulanabilir.
  - Bulunan anlar çevresinde ±1 dakikalık ayrıntılı kesit alınır.
  - İki kamerada gol yalnız birinde (geniş açı) aranır. Her gol için diğer kameranın ±30 sn'sine bakılıp "kaleye yakın ve net olan" seçilir. Devre arası taraf değiştiği için karar gol başına verilir.
  - Maç medyasında video linkine "Kamera 1 / Kamera 2" etiketi gerekir.
- **Önce:** Gerçek bir halısaha videosuyla maliyet ölçülecek.

## 14. Haberleri ve maç sonucu kartını Instagram'a paylaşmak (Instagram B2)
_Eklendi: 2026-10-14_

- **Şu an:**
  - Turnuvanın Instagram gönderileri Haberler'e otomatik düşüyor (Instagram A).
  - Afişler Instagram'a tek tuşla paylaşılıyor (B1).
- **Sonra:**
  - Haber Yönetimi'ndeki her haberde bir "Instagram'da paylaş" düğmesi olacak. Haberin fotoğrafları (en fazla 5) çoklu gönderi olarak gidecek. Fotoğraflar 4:5 çerçeveye sığdırılacak, kırpılmayacak.
  - Otomatik maç sonucu kartı görsele çevrilip gönderi olarak paylaşılacak.
  - Paylaşılan haberde "Instagram'da paylaşıldı ✓" işareti görünecek. Aynı haber iki kez gönderilmeyecek.
  - Fotoğrafsız haber için metinden otomatik görsel üretmek de düşünülebilir.
- **Neden ertelendi:** Turnuva sahipleri genelde doğrudan Instagram'da paylaşıyor. Bu gönderilerin Haberler'e düşmesi şimdilik yetiyor.

## 15. Hakemler (maç görevlileri)
_Eklendi: 2026-10-14_

- **İstek:** Maçın 1. hakemi ve yardımcı hakemleri girilsin, maç detayında görünsün.
- **Önerilen yapı:**
  - Turnuvaya bağlı bir hakem listesi: ad soyad, isteğe bağlı telefon (yalnız yöneticiler görür) ve fotoğraf. Kurucu başkan kendi listesini yönetir.
  - Maça üç alan: 1. hakem, 1. yardımcı, 2. yardımcı. 4. hakem isteğe bağlı.
  - Yönetim menüsüne "Hakem Yönetimi" (ortak form tasarımıyla).
  - Maç düzenleme formunda "Hakemler" bölümü: listeden seçim, listede yoksa "+ Yeni hakem".
- **Gösterim:** Detay sekmesinin en altında "Maç Görevlileri" kartı. Hakem girilmemişse kart görünmez. Üst bant zaten dolu olduğu için oraya konmadı.
- **Yük:** Orta (migration + yönetim ekranı + maç formu + detay kartı).

## 18. Sponsor reklam haberi (kampanya) — NOT 45 İLE YAPILDI (2026-12-03); kampanya kodu + kopyala düğmesi ve şeritten kampanyaya geçiş yapılmadı
- Sponsorlar kampanya duyurusu verebilsin; Haberler'de "REKLAM" etiketli haber olarak çıkar.
- Örnek: "BMR Otomotiv'den %10 indirim. 1–31 Ekim tarihleri arasında INDIRIM10 koduyla gelen müşterilerimize %10 indirim uygulanacaktır."
- Olası alanlar: sponsor (sponsorlar listesinden), başlık, metin, kampanya kodu (kopyala düğmesi), geçerlilik tarihleri (bitince otomatik kalkar), görsel.
- Haber akışında normal haberlerden ayrışan görünüm (etiket + sponsor logosu); ana sayfa sponsor şeridine dokununca o sponsorun aktif kampanyası açılabilir.
- Yetki: admin + kurucu başkan. Mağaza beyanlarında (reklam içeriği) güncelleme gerekebilir.

## 19. Takımsız futbolcu profili (serbest oyuncu) + videolarım — DEĞERLENDİRMEDE
_Eklendi: 2026-10-15_

Hiçbir takımda kaydı olmayan kişi kendi futbolcu profilini oluşturabilsin, sonra YouTube/Instagram videolarını ekleyebilsin.

- **Temel karar:** Ayrı "aday" tablosu değil, mevcut `players` kaydı. Takıma girince aynı profil devam eder (geçmiş, videolar kaybolmaz).
- **Faz 1 – Serbest oyuncu kaydı:** Telefonla hesap → "Futbolcu profilimi oluştur". Alanlar: ad soyad, doğum tarihi (herkese yalnız yaş), boy, kilo, ayak, ana + yan mevkiler, il/ilçe, fotoğraf, kısa tanıtım, "Takım arıyorum" anahtarı.
  - Mükerrer kayıt: telefon eşleşirse "Bu sen misin?" → profili sahiplenme; eşleşme yoksa sahiplenme talebi bölge sorumlusu onayına. İleride TC hash ile kesin tekillik.
- **Faz 2 – Videolarım:** YouTube/Instagram/diğer linkler (maç medyasındaki link altyapısı; video yükleme/MP4 çekme yok). En fazla 10 video, sıralama, başlık, "öne çıkan".
  - Apple şartı (kullanıcı içeriği): "Şikâyet et", admin gizleme, kullanım koşulları.
- **Faz 3 – Keşif ve davet:** Takım yöneticisi/kurucu için "Serbest oyuncular" listesi (mevki, yaş, il filtresi) → "Takıma davet et" → futbolcu kabul → bölge sorumlusu onayı (kadro talebi akışı).
- **Dikkat:** KVKK (boy/kilo için açık rıza + görünürlük: herkese açık / yalnız yöneticiler); Play Veri güvenliği, Apple etiketi, gizlilik sayfası güncellenmeli; 18 yaş altı ilk sürümde dışarıda (öneri); yeni tablo/kolonlar → Apple onayından sonra DB.
- **Tahmini maliyet:** Faz 1 orta, Faz 2 düşük-orta, Faz 3 orta.
- **Netleşecek:** Profil varsayılan görünürlüğü; 18 yaş altı; önce ekran önizlemesi (mockup) istenir mi.

## 20. Instagram → Haberler: #ligmasasi etiketiyle seçmeli aktarım — CANLI (2026-10-18)

Kalan: migration 20261023100000 uygulanacak, `instagram-sync` edge function deploy edilecek, web + APK yayınlanacak.


Bugün aktarım açıksa turnuvanın Instagram hesabındaki her yeni gönderi sorulmadan haber olarak yayınlanıyor. İstek: her gönderi uygulamada görünmesin.

- Açıklamada `#ligmasasi` varsa (büyük/küçük harf ve İ/ı duyarsız) → haber hemen yayınlanır; etiket haber metninden çıkarılır.
- Etiket yoksa → haber `is_published = false` kaydedilir; kurucu başkana bildirim, Bekleyen Onaylar'da yeni "Haber" filtresi: görsel + açıklama + tarih, "Yayınla" / "Haberlere alma".
- Değişecek yer: `supabase/functions/_shared/instagram_sync.ts` (insert), onay ekranı (`admin_pending_actions_screen.dart`), bildirim tetikleyicisi.
- Eski sürümler etkilenmez (yayınlanmamış haber kullanıcılara görünmez).
- Maliyet: düşük-orta.

## 21. Esame kağıdını kamerayla okutma — YAPILDI (2026-10-20, 1.0.4+17)

Fotoğraf yükleyerek esame okuma 2026-10-17'de yapıldı (galeriden seçme, Gemini ile okuma, kadroyla eşleştirme, onay ekranı). Sıradaki adım: aynı akışa "Kameraya okut" seçeneği.

- iOS'ta `NSCameraUsageDescription` gerekir → yeni iOS derlemesi + Apple incelemesi (inceleme notuna özelliği yaz).
- Android/web'de image_picker kamera kaynağı ek izin istemeden çalışır.
- Turnuva ayarı: "Esame girişi: Elle / Kağıttan oku (kamera + galeri)".
- Sonraki aşama: maç sonu kağıttaki gol / SK / KK sütunlarını okuma.

## 22. Dil seçeneği (çok dilli uygulama) — BÜYÜMEDE YAPILACAK

Kullanıcı sayısı büyür ve Türkçe bilmeyen kitleden talep gelirse yapılacak (karar 2026-10-19). Maliyet: yüksek.

Ölçek (2026-10-19 ölçümü):
- Uygulamada 184 dosyada ~2.400 sabit Türkçe metin.
- Veritabanında ~600 satır Türkçe metin: bildirim başlıkları, otomatik haber, hata mesajları.
- Afişlere gömülü yazılar ("MAÇ SONUCU", "HAFTA" …).

Aşamalar:
1. Uygulama ekranları:
   - Metinler ARB dosyalarına taşınır (`flutter_localizations` + `intl` zaten kurulu).
   - Ayarlara dil seçimi eklenir.
   - İlk dil İngilizce.
2. Sunucu metinleri:
   - Kullanıcının dil tercihi `notification_prefs` içinde tutulur.
   - `push_send`, otomatik haber ve afiş metinleri dile göre üretilir.
3. Mağaza: App Store / Play açıklamaları, görseller, gizlilik ve koşullar sayfaları her dil için.

Kalıcı maliyet: sonrasında her yeni özellik iki dilde yazılır.

## 23. Yönetim Masası (web paneli, ligmasasi.com/panel) — 1a YAPILDI (2026-10-19)
- Sorumluların masaüstü paneli: `web/panel.html`, sade HTML/JS, uygulamayla aynı hesap ve yetkiler. Veriler tek RPC'den gelir (`desk_matches`).
- **1a:**
  - giriş
  - Bugün (gün seçimi, sonucu girilmemiş maçlar)
  - skor girişi (eleme maçında penaltı)
  - kısayollar: ← → gün, ↑ ↓ maç, Enter skor, B bugün, R yenile
- **1b YAPILDI (2026-10-19):** canlı maç ekranı.
  - Kontroller: devre düğmeleri, uzatma/penaltı, son adımı geri al.
  - Olay girişi: olay türü tuşla seçilir (G gol, P penaltı, O kendi kalesine, X kaçan penaltı, S sarı, R kırmızı, D değişiklik, Y maçın adamı), ardından oyuncuya tıklanır; golde ardından asist seçilir.
  - Olay sonrası: VAR iptali ve sil.
  - Dakika maç saatinden kendiliğinden gelir.
  - RPC'ler: `desk_match`, `desk_add_event`, `desk_delete_event`. Skor atomik güncellenir.
- **Liste + detay düzeni (2026-10-19):** maç satırları yatay; tıklanan maç sağ bölmede açılır, başka maça tıklanınca sağ taraf o maça geçer.
- **Oyuncu değişikliği kuralı (2026-10-19, DB tetikleyici, uygulamada da geçerli):** çıkan oyuncu sahada, giren oyuncu kenarda olmalı.
- **Onaylar YAPILDI (2026-10-19):**
  - Kapsam: kadro talepleri, kart cezaları (maç sayısı düzenlenir), profil değişiklikleri, yayın linki uyuşmazlıkları, Instagram gönderileri.
  - Menüde talep sayısı rozeti görünür.
  - Kısayollar: O onayla, X reddet.
  - Kayıtlar `desk_approvals` RPC'sinden gelir (security invoker).
- **Kalan bölümler YAPILDI (2026-10-19):** tek RPC `desk_season`'dan beslenirler.
  - **Fikstür:** haftalık tablo; tarih, saat, saha ve durum yerinde değişir.
  - **Puan Durumu:** uygulamadaki sıralama kuralıyla.
  - **Takımlar:** kadro ve sorumlu.
  - **Lisanslar:** oyuncu arama.
  - **Cezalar:** liste.
  - **Sponsorlar:** ekle, düzenle, gizle, sil; logo yüklenir.
  - **Haberler:** yeni haber (en çok 5 fotoğraf), yayınla/kaldır, sil.
  - **Ctrl+K arama.**
- **Panelde olmayanlar** (uygulamadan yapılır):
  - oyuncu lisansı ekleme
  - kadro düzenleme
  - esame
  - sponsor logosunun arka plan temizliği

- **Uzatma dakikası ve olay düzenleme (2026-10-25):** dakika alanı devre süresi dolunca 30+2 önerir, elle 45+2 yazılabilir (`desk_add_event.p_added`). Olay satırında Düzenle: oyuncu, asist, giren oyuncu ve dakika değişir; takım ve tür değişmez.

### Web'e taşınacaklar
Uygulamada yapılan ve panele de dokunan değişiklikler buraya yazılır. Kullanıcı "web'e uygula" deyince toplu olarak işlenir, sonra liste temizlenir. Veritabanı kuralları (RPC, tetikleyici, RLS) iki tarafa kendiliğinden yansır, buraya yazılmaz.
- (boş)

## 24. Takım sorumlusu telefonla — YAPILDI (2026-10-19)
- Takım Yönetimi › Takım Sorumlusu: önce telefon yazılır. Telefon bir futbolcuya, hesaba ya da sahip/sorumlu davetine kayıtlıysa ad soyad kendiliğinden gelir ve değiştirilemez; kayıtlı değilse elle yazılır. Kadroda olmayan kişi de (ör. teknik sorumlu) atanabilir.
- Veritabanı: `set_team_manager` RPC, `lookup_person_by_phone`. Telefon herkese açık `teams` tablosunda değil, `team_manager_contacts` tablosunda durur (yalnız takımı yönetebilenler okur). Ad `teams.manager_name`'de.
- Futbolcu olmayan sorumlu bu telefonla kayıt olabilir. Hesap açılınca yetkisi kendiliğinden bağlanır.
- Eski derlemeler futbolcu seçerek `manager_id` yazmaya devam edebilir; ad ve telefon futbolcudan doldurulur.
- **Vazgeçildi:** ikinci yetkili (kaptan).
- **Sonra:** kurucu başkan ve bölge sorumlusu ekleme pencerelerinde de telefonla otomatik ad.

## 25. Buton görüntüleme yetkileri veritabanında — SONRA (2026-10-25)
- **Amaç:** Canlıdayız; biri "bu butonu göremiyorum" deyince sürüm çıkmadan veritabanından anında açıp kapatabilmek.
- **Yetki tablosu:** buton anahtarı → onu görebilen en düşük rol. Örnek: `fikstur_video → admin`, `esame_mac_sonrasi → kurucu başkan`.
- **Kişiye özel istisna (önerildi, karar bekliyor):** rolden bağımsız olarak belirli bir kişiye aç ya da kapat.
- **Davranış:**
  - Uygulama tabloyu önbellekte tutar (data_versions ile); değişince yeniden açmadan güncellenir.
  - Kaydı olmayan buton bugünkü kod kuralıyla çalışır, böylece geçiş sırasında bir şey bozulmaz.
- **Sınır:** Tablo yalnız görünürlüğü yönetir. Kayıt yetkisi RLS/RPC'de kalır; gerekiyorsa ayrıca açılır.
- **Aşama A:** altyapı, ardından maç kontrolü, olay girişi, esame, Geri Al, afiş paylaşımı ve fikstür videosu.
- **Aşama B:** kalan yönetim butonları ve admin düzenleme ekranı.

## 26. Fotoğrafçı fotoğraflarının yüksek çözünürlüklü indirilmesi — SONRA (2026-10-26)
- **Bağlam:** Fotoğrafçı fotoğrafları Drive'daki maç klasörüne (`fotograflar/`) bırakır. Biz küçültülmüş hâlini (1600 px, ~200 KB + ~30 KB küçük resim) alıp albümde gösteririz. Maç başı en fazla 50 fotoğraf ve hepsi gösterilir.
- **İstek:** Kullanıcı fotoğrafın yüksek çözünürlüklü hâlini de indirebilsin.
- **Plan:**
  - Fotoğraf açılınca iki seçenek olur. "İndir" bizdeki 1600 px hâli indirir. "Orijinali indir" Drive'daki yüksek çözünürlüklü dosyayı açar.
  - Orijinaller sezon sonuna kadar Drive'da kalır. Dosya Drive'da yoksa "Orijinali indir" görünmez.
  - Bize maliyeti yoktur, çünkü indirme trafiği Google'dan gider. Alan ise yükleyenin, yani fotoğrafçının kotasından yer: maç başı ~500 MB, sezonda ~30 GB.
- **Fotoğrafçıya sorulacak:** Drive'ında sezon boyunca yeterli yer var mı?
- **Bağlı olduğu iş:** Drive'dan otomatik alma akışı (yayıncı gol MP4'leri ve fotoğraflar). Bu akış henüz yapılmadı; yayıncının ve fotoğrafçının cevapları bekleniyor.

## 27. Maç fotoğraflarında "Bu benim" ve oyuncu galerisi — SONRAKİ SÜRÜM (2026-10-27)
- **İstek:** Futbolcu maç albümünde kendisinin olduğu fotoğrafa "Bu benim" diyebilsin. İşaretlediği fotoğraflar oyuncu kartında ve profilinde "Galeri" bölümünde görünsün.
- **Bağlam:** Ana profil fotoğrafı vesikalık olarak kalır. Galeriye ayrıca fotoğraf yüklenmez, yalnız maç albümündeki fotoğraflar işaretlenir.
- **Açık sorular (kullanıcıyla sonra konuşulacak):**
  - İşaret onaya gitsin mi, yoksa doğrudan mı görünsün?
  - Bir fotoğrafta birden çok futbolcu kendini işaretleyebilsin mi?
  - Galeride en fazla kaç fotoğraf olsun?
- **Vazgeçildi:** Instagram hesabı bağlama ve ikonu (2026-10-27).

## 28. Kapışma maç afişi (sorumlular karşılıklı bakışıyor) — 2026-11-06 SONRASI (2026-11-04)
- **Hedef görünüm:** Gemini'nin tek seferde ürettiği kafa kafaya görsel (önizleme "Kafa kafaya" panosu). İki sorumlu tam yan profilde, öne eğik, gözler birbirine kilitli. Kafalar aynı boyda ve aynı göz hizasında, ama tokuşmuyor; arada VS için dar bir boşluk var. Kalıp görsel: `docs/tanitim/kapisma-kalip.jpg`.
- **Önizleme:** https://claude.ai/artifact/APYNZqsMquAfNRMrQAH1aM (D panosu = kalıpla üretilen tekli görsellerin birleşimi).
- **Akış (maliyetsiz yol):**
  - Admin her sorumlu için Gemini uygulamasında iki görsel üretir: sağa bakan (afişte sol/ev sahibi) ve sola bakan (afişte sağ/deplasman). Gemini'ye önce sorumlunun fotoğrafı, sonra kalıp görsel verilir.
  - Görseller sorumlu profilinden "Afiş fotoğrafı" olarak yüklenir. Yükleme ekranı prompt'u ve kalıp görseli kopyalanabilir şekilde sunar.
  - Cihaz arka planı siler: iOS'ta Vision, Android'de ML Kit Subject Segmentation. Renk anahtarı (eflatun zemin) denendi ve ten gölgelerini sildi, kullanılmayacak. Webde arka plan silme yok, yükleme telefondan yapılır.
  - Cihaz yüzü bulup standart ölçüye getirir. Yüz yüksekliği ve göz hizası sabit noktaya oturtulur, yüzün iç kenarı orta çizgiye göre konumlanır. Küçük olan büyütülür; küçültme kenarda boşluk bırakır.
  - Yüz bulunamazsa ya da tam yan profil değilse "Görsel uygun değil, yeniden üret" uyarısı verilir.
  - Yüklemede ince ayar: ölçek ve konum kaydırıcısı, ön izleme kalıbın üstünde gösterilir. Böylece hedef görünüm elle tam yakalanır.
  - Ayrı tablo, herkes okuyabilir: sorumlu, yön (right/left), PNG adresi. İçinde kişisel veri yok.
- **Afiş:**
  - Afiş seçicide "Kapışma" seçeneği; önce yalnız admin görür. Gece stadyum zemini bir kez üretilir ve tüm afişlerde kullanılır; projektörler takım renginde boyanır.
  - Gövdeler aşağıda karanlığa erir. Ortada VS, altta takım arması, adı ve sorumlu adı, saat bandı, Lig Masası.
  - İki tarafta da afiş fotoğrafı yoksa seçenek görünmez. Yalnız birinde varsa diğer tarafa büyük arma gelir.
- **Prompt (sağa bakan; sola bakan için LEFT↔RIGHT ve facing right↔left değişir):** Photo 1 = kişi, photo 2 = POSE REFERENCE. Yalnız kişi, referanstaki LEFT man'in yerinde ve pozunda: strict side profile facing right, leaning forward, chin down, intense stare. Kafa boyu referansla birebir: saçın üstü ~%20, çene ~%50 yükseklikte. Diğer yarı boş; plain dark charcoal top; flat dark grey background; neutral white rim light; no text.
- **Dostluk (el sıkışma) afişi:** Saklanan görsellerle olmaz, eller birleşemiyor. Maç başına üretim gerekir, ~0,04 $. Sonraya kaldı; slogan "İYİ OLAN KAZANSIN".
- **Kurallar:** Uygulama metninde "yapay zekâ" geçmez. Fotoğraf izni gizlemesi olan sorumlu için çalışmaz. Sorumludan rıza alınması gerekir (KVKK).

## 29. Maç fotoğraflarında kendini otomatik bulma (yüz eşleştirme) — FİKİR, SONRA (2026-11-04)
- **İstek:** Futbolcunun profil fotoğrafına bakılarak maç albümlerinde kendisinin olduğu fotoğraflar otomatik bulunsun ("Bunlar sen olabilirsin").
- **Şu an yapılan:** Futbolcu fotoğrafı elle yıldızlıyor ("Bu benim", `player_photo_stars`). Sezon afişinde bu fotoğraflar arasından seçim yapılıyor.
- **Seçilen yol (yapılırsa):** Yalnız telefonda karşılaştırma. Yüz bilgisi sunucuya gitmez ve saklanmaz. Sunucu yolu (Amazon Rekognition, maç başı ~0,10–0,20 $) yurt dışı aktarım yüzünden tercih edilmedi.
- **Kullanıcının notu:**
  - Profil fotoğrafı zaten kişinin görünme onayından sonra görünüyor (`player_photo_hold`).
  - Albümler telefona otomatik ve sessizce inmemeli. Tarama yalnız futbolcu "Fotoğraflarımı bul" deyince başlar ve önce kaç MB ineceği söylenir (maç başı ~10 MB).
  - Bulunanlar yalnız öneridir: futbolcu onaylamadan hiçbir fotoğraf ona bağlanmaz.
- **Hukuk:** Yüz tanıma KVKK'da biyometrik, yani özel nitelikli kişisel veridir. Ayrı açık rıza ekranı, aydınlatma metni, gizlilik sayfası ve mağaza beyanlarının güncellenmesi gerekir. Market sürümünden önce KVKK danışmanına sorulmalı.
- **Doğruluk:** Orta. Uzak, yandan, bulanık kareler kaçar; benzer kişiler önerilebilir.

## 30. Bireysel sezon afişi beğenilmedi — HATIRLATMA, YENİDEN ELE ALINACAK (2026-11-04)
- **Durum:** Afiş uygulamada (APK 173) yalnız admine açık kalacak. Kullanıcı mevcut hâlini beğenmedi; önizlemedeki A tasarımı (https://claude.ai/artifact/APYNZqsMquAfNRMrQAH1aM, "Bireysel sezon afişi") hedef.
- **Önizlemeyle farklar:**
  - Fotoğraf dekupe değil. Dikdörtgen fotoğraf zemine eriyor, oyuncu boydan ve arka planı silinmiş görünmüyor. Telefonda dekupe (Kapışma ile aynı iş) gelince düzelir.
  - Ödülü olmayan oyuncuda orta-alt kısım boş kalıyor. Boşluğu dolduracak düzen lazım: sayılar büyüsün ya da ödül yoksa sayılar alta insin.
  - Sayılar ve ad, önizlemeye göre küçük kalıyor.
  - Forma numarası filigranı yalnız numara biliniyorsa çıkıyor.
  - Zemin, takım rengi koyuysa (yeşil/lacivert) donuk görünüyor.
- **Ne zaman:** Kapışma afişiyle birlikte, telefonda dekupe hazır olunca.

## 32. Uygulamadan kamerayla maç önü röportajı — SONRA (2026-11-10)
- **İstek:** Yönetim Paneli maç öncesi kartında her takım için ayrı "Maç önü röportajı" satırı. Düğmeye basınca kamera açılır, kayıt başlar; kayıt o takımın o maçı için kaydedilir. Bitince açılan popup'ta konuşan kişiler etiketlenir.
- **Hazır olanlar:** `camera` ve `video_player` paketleri, `videos` tablosu (`team_id`), kişi etiketi (`video_players`, en çok 3), takım sayfası Medya sekmesi.
- **Eksik olan:** Video depolama. Röportajlar şimdiye kadar Instagram bağlantısıyla geliyordu. MP4 yüklemek için Cloudflare R2 + yükleme işlevi gerekir (indirme ücretsiz; ~115 GB/ay/turnuva trafik hesabı yüzünden R2 seçildi).
- **Öneri:**
  - Kayıt en çok 60-90 sn, telefonda 720p'ye sıkıştırılır (dakika başı ~10-15 MB).
  - Yetki: admin, kurucu, bölge sorumlusu (takım sorumlusu değil).
  - İlk aşamada yalnız Android + iOS uygulaması; web'de kamera kalitesi zayıf.
  - Oyuncu görüntüsü için fotoğraf izni gibi rıza ve izinsiz oyuncuyu gizleme kuralı.
  - Kamera + mikrofon izni için Play Veri güvenliği, Apple etiketleri ve gizlilik sayfası güncellenmeli.
- **Sıra:** 1) R2 + yükleme, 2) kayıt düğmesi, 3) etiket popup'ı. Her aşamada önizleme ve onay.

## 33. Avukat onay metinleri (KVKK) — PLAN ONAYI BEKLİYOR (2026-11-10)
- **Kural:** Uygulamadaki eski onay/aydınlatma metinlerinin hiçbiri kullanılmaz; yalnız avukatın 6 belgesi (Üyelik Sözleşmesi, Üye Aydınlatma, Sporcu Aydınlatma, Sporcu Açık Rıza, Sağlık ve Risk Beyanı, Çerez Aydınlatma) kullanılır.
- **Veri sorumlusu şimdilik şahıs (Raif Keskin).** Şirket kurulunca DEĞİŞECEK alanlar: ticaret unvanı, MERSİS no, tescilli adres, KEP adresi, e-posta, internet sitesi (üyelik sözleşmesi + 3 aydınlatma + açık rıza + çerez metni başlıkları ve "başvuru yolu" tabloları); sözleşmedeki "Şirket" tanımı; `fan_membership_terms.dart` işletmeci bloğu; gizlilik sayfası; Play Veri güvenliği ve App Store gizlilik/satıcı bilgileri; ileride kartla ödeme için mesafeli satış ve iade metinleri.
- **Akış:** kayıtta sözleşme + aydınlatma (zorunlu kutu) → kayıttan hemen sonra Sporcu Açık Rıza ekranı (5 ayrı seçim, işaretsiz) → sağlık beyanı turnuva/sezon kadrosuna girişte → web'de çerez bandı. Mevcut kullanıcılara uygulamaya ilk girişte yeni metinler gösterilir.
- **Karar:** Fotoğraf/boy-kilo görünürlüğü yalnız kayıtlı kullanıcılara (misafir görmez); boy-kilo ayrıca kullanıcı izin verdiyse. Yaş kontrolü yalnız kontenjan kuralı olan turnuvalarda. Reklam çerezi yok.

## 34. Yönetim Paneli: takım bilgileri ve panel içi işlem — SONRA (2026-11-12)
- **Karar (2026-11-12):** Yönetim Paneli yetkisi olan herkes için panel her açılışta doğrudan açılır ("boş mu" kontrolü ve geri dönüş yok); ana sayfaya geçiş butonla. Kart cezası, haber ve yorum onayları ana sayfadan panele taşınır, bölge sorumlusu da kendi bölgesi için ceza onayını görür. Tek bölgenin sorumlusu yalnız o bölgenin maçlarında işlem yapar; diğer bölgeleri ana sayfada görüntüler, düzenleyemez.
- **Şimdilik yapılmayacak (bekletilenler):**
  - Panel içinde onay/işlem yapma: bekleyen onay satırları yalnız sayı gösterir, dokununca mevcut ekrana gider.
  - Takım bilgileri: takım başına oyuncu sayısı, mavi tikli / turuncu tikli / tiksiz sayıları, kadro asgarisinin altındaki ve kadrosuz takımlar.
  - Sağlık/KVKK onayı: takım başına onay vermeyen oyuncu sayısı (`consent_status`, `consent_type` hazır). Esame engeli pazar lansmanına kadar ertelenmişti; yalnız bilgi olarak gösterilir.
  - Cezalı oyuncusu olan takımlar, fotoğraf izni tutulan oyuncu sayısı.
- **Not:** Takım sayıları tek toplu RPC ile sezon başına bir kez çekilip önbelleğe alınmalı (panel ilk açılışı yavaşlamasın), bölge sorumlusu yalnız kendi bölgesini görmeli, tek tek oyuncu adı yerine sayı gösterilmeli.

## 35. 18 yaş altı için veli onayı — AVUKAT CEVABI BEKLENİYOR (2026-11-13)
- **İstek:** Lise turnuvaları gibi 18 yaş altı oyuncuların olduğu turnuvalarda veli onayı alınsın. Yaş, doğum tarihinden (kimlik okutulduysa oradaki tarihten) sunucuda hesaplanır.
- **Öneri:** Veli uygulamaya kayıt olmadan SMS linki + doğrulama koduyla onaylar. Kayıtta velinin adı, yakınlığı ve telefonu girilir; veli linki açar, metni okur, kodu girer. Yedek yol: imzalı form fotoğrafı (takım sorumlusu yükler, kurucu onaylar). Veli taraftar hesabı zorunlu değil; isterse sonradan kayıt olup çocuğunu Takip Listem'e ekler.
- **Önlemler:** Veli telefonu oyuncunun telefonuyla aynı olamaz; onay kaydında ad, yakınlık, telefon, zaman ve metin sürümü saklanır; kadroda "veli onayı bekliyor / onaylı" durumu görünür.
- **Karar bekleyenler:**
  - Onay gelene kadar: kadroya eklenebilir ama esameye yazılamaz, fotoğraf/video yayınlanmaz (öneri).
  - 18'ini doldurunca veli onayı düşer, oyuncunun kendi onayı istenir.
  - Alt yaş sınırı 14 (13 altı Play çocuk politikalarını tetikler; kapsam dışı).
- **Avukata soruldu (2026-11-13):** tek veli onayı fotoğraf/video ve sağlık beyanı için yeterli mi; SMS koduyla onay ispat için yeterli mi yoksa imzalı form şart mı; veli için ayrı aydınlatma metni gerekir mi.
- **Sıra:** avukat cevabı → ekran önizlemesi ve plan → onaydan sonra kod. Mağaza beyanları (çocuk verisi) ayrıca güncellenir.

## 36. Lisans Yönetimi'nde TC girişi (kimlik okutulana kadar bekleyen özet) — SONRA (2026-11-13)
- **İstek:** Kimliğini getirmeyen ama TC'sini gönderen futbolcu için admin TC'yi Lisans Yönetimi'nden girsin; futbolcu sonra kimlik okutunca doğrulansın.
- **Öneri:** TC düz saklanmaz; girildiği anda mevcut `_identity_hash` (HMAC-SHA256, anahtar app_private_settings'te) ile özeti alınır ve "bekleyen TC" olarak kaydedilir. Mavi tik vermez; kartta "TC girildi, kimlik bekleniyor".
- **Kimlik okutulunca:** çipteki TC'nin özeti bekleyenle karşılaştırılır; eşleşirse doğrulama tamamlanır, eşleşmezse admine uyarı.
- **Hemen kazanılan:** aynı TC'nin ikinci profile girilmesi engellenir; kendi kaydında eşleşme kolaylaşır. Yanlış girilen bekleyen TC admin tarafından silinebilir (görmeden).
- **Mağaza:** TC zaten beyanlı, yeni veri türü yok. **KVKK:** aydınlatma metnine "TC'nizi turnuva yönetimi de girebilir, yalnız geri çevrilemez özet olarak saklanır" cümlesi (avukata sorulacak); "futbolcu TC'sini gönderdi" onay kutusu.
- **Sıra:** 1.0.8 mağazaya çıktıktan sonra; önce form önizlemesi, onaydan sonra kod.

## 37. Transfer ekranı, transfer kaydı ve "Transfer et" düğmesi — SONRA (2026-11-20)
- **İstek:** İlk kadrolar verildikten sonra kadroya eklenen her oyuncu bir **transfer** olarak kaydedilsin ve bir **transfer ekranında** listelensin: nereden → nereye ve transfer tarihi. Boştaki oyuncu alındıysa "Serbest → GOP Autur" yazar; başka takımdan geldiyse "Eski takım → Yeni takım". İleride bu kayıtlar haber olarak da kullanılacak ("X, GOP Autur'a transfer oldu").
- **"Transfer et" düğmesi (Kadroya Futbolcu Ekle):** Aynı turnuvada başka takımın kadrosundaki oyuncu, turnuvanın transfer tarihleri içindeyse listede takımıyla görünsün ve "Transfer et" düğmesi çıksın.
- **Bugünkü sistem (2026-11-20):** Transfer dönemi kuralı hazır: `leagues.transfer_enabled` + `seasons.transfer_start_date / transfer_end_date`, kontrolü `roster_add_open()`. Ama:
  - `roster_add_candidates` aynı sezonda başka takımda aktif olan oyuncuyu listeden **çıkarıyor**: transfer edilecek oyuncu bugün hiç görünmüyor.
  - Oyuncuyu eski takımdan çıkarıp yeni takıma alan tek bir işlem yok (bugün eski takımdan çıkar + yeni takıma ekle ayrı ayrı).
  - `season_team_players` yalnız is_active / created_at / updated_at tutuyor; **nereden geldiği ve transfer tarihi kaydı yok**.
- **Gerekenler:** `player_transfers` tablosu (oyuncu, sezon, eski takım — boşsa serbest, yeni takım, tarih, yapan, onaylayan); tek bir transfer RPC'si (eski kadrodan çıkar + yeni kadroya ekle + kaydı yaz, transfer dönemi kontrolüyle); listede aynı turnuvadaki oyuncular takımıyla birlikte. Takım sorumlusu yaparsa mevcut kadro talebi gibi onaya düşer; eski takımın sorumlusuna bildirim. Transfer ekranı turnuva sayfasında (sezon + tarih sırası). Yeni özellik admin kapısı arkasında.
- **Sıra:** önce önizleme (transfer ekranı + düğme), onaydan sonra kod. Haber kartı ayrı aşama.

## 38. Erteleme nedeni — SONRA (2026-11-20)
- **İstek:** Maç ertelenirken nedeni de seçilsin: Hava durumu, Saha, Takım talebi, Diğer (isteğe bağlı; Diğer'de kısa açıklama).
- **Nerede seçilir:** Yönetim Paneli'ndeki "Maçı Ertele" penceresi (APK 296'da kuruldu, nedensiz) ve fikstürdeki uzun basma menüsündeki erteleme. İkisi aynı seçimi kullanır.
- **Nerede görünür:** "ERTELENEN MAÇ" etiketinin yanında (fikstür kartı, maç detayı üst bilgisi), panelde tarih bekleyen ertelenenler listesinde; ertelenen maç bildirimi yapılırsa metninde ("Maç hava durumu nedeniyle ertelendi").
- **Gerekenler:** `matches.postpone_reason` (metin, boş olabilir) + gerekirse kısa açıklama alanı; uygulamada pencere ve gösterim (yeni derleme). Eski sürümler alanı görmez, etkilenmez.
- **Bağlı karar (bekliyor):** ertelenen maç bildirimi. Bugün "maç saati değişti" bildirimi yalnız oynanacak maçta gidiyor; ertelenen maça ve ertelenen maça yeni tarih verilince gitmiyor. Bu sunucu işi, derleme gerektirmez.
- **Sıra:** sonraki aylık sürüm; önce pencere önizlemesi.

## 39. Basketbol — Faz 1 sürüyor, sonraki fazlar (2026-11-25)
- **Faz 1 (sürüyor, dal `feat/basketbol`):** `leagues.sport`, `basket_season_rules` / `basket_match_meta` / `basket_match_events`, `basket_player_season_stats` görünümü; ekranlar (maç detayı, canlı giriş, puan durumu, liderler, basketbolcu kartı) + demo basketbol ligi. Kapı `basketball_enabled` (admin + `basketball_users`).
- **Geri alma:** kod → `feat/basketbol` merge commit'inin tek revert'i; DB → `supabase/manual/rollback_20261125100000_basketball_base.sql`.
- **Faz 2 istatistikleri: YAPILDI (2026-11-25)** — kaçan atış / yüzdeler, H-S ribaund, top çalma, blok, top kaybı; tam ekran yatay saha girişi, maçta İstatistik sekmesi (migration 20261125150000).
- **Yapıldı (2026-11-25):** menüde Takımlar (basketbolda ayrı ekran), alt yaş takımları (U19 demo), oyuncu kartı basketbol modunda basketbolcu kartına yönlenir.
- **Faz 2 içerik:** afişler, otomatik haberler, Haftanın Enleri, maçın oyuncusu, Instagram şablonları basketbol sürümleri.
- **Gerçek basketbol ligi açılmadan önce (zorunlu):** `rls_visible_league_ids` / `can_view_league`'e spor kapısı (basketbol ligi kapı dışındakilere ve eski sürümlere görünmesin); `matches_result_news` / `matches_preview_news` / maç push tetikleyicilerine spor kontrolü (futbol metni üretmesinler). O zamana dek basketbol ligleri gizli + demo, `auto_result_news` / `auto_preview_news` kapalı.
- **Sonra karar:** spor ayrımı giriş ekranında mı yapılsın (şimdilik menüde, herkese görünür).

## 40. Taraftar Eşleşmeleri: bildirimle futbolcu profiline yönlendirme — SONRA (2026-11-26)
- **Sorun:** Taraftar olarak kaydolan kişi turnuvada futbolcu çıkıyor (ad soyad birebir eşleşiyor); liste kapanmıyor çünkü `fan_link_enabled` kapalı ve kayıtların çoğunda soru hiç sorulmamış. "Farklı kişi" yalnız eşleşmeyi kapatır, hesaplara dokunmaz, kişiye bir şey gitmez.
- **Güvenlik:** yalnız "Evet" ile bağlanmaz (ad soyad herkese açık, profil ele geçirilebilir); evet → kimlik okut → admin onayı (mevcut akış).
- **1. Taraftar Eşleşmeleri'nde "BİLDİRİM GÖNDER":** her satırda; basınca önizleme (kime, metin), admin GÖNDER der. Gönderim admin elinde.
  - Örnek metin — Başlık: "Feriköy Masterlar'da oynuyor musun?" İçerik: "Champions Master League'de Orçun Özdemir adına bir futbolcu profili var. Senin profilinse kimliğini okut; maç videolarını, gol ve istatistiklerini, afişlerini uygulamada gör."
  - Bildirime basınca kart: EVET, BENİM → kimlik okutma ekranı → Telegram admin onayı; HAYIR → eşleşme kendiliğinden "farklı kişi".
  - Satırda "Bildirim gönderildi · tarih" + cevap; tekrar gönderilebilir. `push_players_only` bu bildirimi engellemez; 22–10 arası göndermede uyarı.
  - Eski sürüm / iOS 1.0.9: bildirim gider, kart açılmaz (yalnız uygulama açılır). WhatsApp düğmesi ileride.
  - Kapı arkasında, önce yalnız admin. Maliyet orta (sunucu: bildirim + cevap kaydı; uygulama: önizleme, kart, ekran).
- **2. Kadro listesinde telefon (ayrı iş):** takımlar ilk listeyi verirken her futbolcu için telefon istensin; dolu numara hesabı kendiliğinden bağlar (`players_link_auth`), eşleşme listesi baştan oluşmaz. Kadro içe aktarma ve kadroya ekleme ekranları incelenip öneri getirilecek.

## 41. Satış ve Reklam — KONUŞMA, geliştirme yok (2026-11-28)
- **Vergi yolu:** GİB'e 20/B (mobil uygulama geliştiriciliği) başvurusu yapıldı; onaylı belgeyle bankada özel hesap açılacak. Apple/Google'dan gelen paradan banka %15 stopaj keser, yıllık sınırı aşmazsan vergi biter. **İstisna yalnız mağaza/platform gelirini kapsar;** web/IBAN/EFT ile doğrudan alınan para kapsam dışı (şahıs şirketi + fatura + KDV gerekir). Şirket kurmadan en hızlı yol: her şey uygulama içi satın alma.
- **Turnuva ücreti:** her sezon maç sayısı × maç başı fiyat (örn. 40 maç × 1000 TL = 40 bin TL). Sonradan takım eklenip maç artarsa fark ödemesi (50 maç → +10 bin TL).
  - Mağazada fiyat sabit olmalı → "maç paketi" ürünleri (örn. 1 / 5 / 10 / 20 / 50 maçlık tüketilebilir ürün); sunucu sezon başına alınan maç kredisini tutar, fark için küçük paketler alınır.
  - Akış: turnuva talebi onaylanır → bildirim / WhatsApp mesajındaki bağlantı uygulamadaki ödeme ekranını açar → Apple/Google ile öder → sunucu makbuzu doğrular → sezon açılır.
  - Kesinti: küçük işletme programıyla %15 komisyon + %15 stopaj (40 bin TL → elde ~28.900 TL). Apple ödemeyi ay kapanışından ~1 ay sonra yapar.
  - **Uygulama içinde EFT/havale veya WhatsApp'tan IBAN'a ödeme YOK:** Apple 3.1.1 / Google ödeme politikasına aykırı (ret veya kaldırma riski) ve 20/B hesabına platform dışı para girer (vergi riski).
- **Premium:** gol videosu paylaşımı, afişler, detay istatistik vb.; aylık/yıllık ucuz abonelik; alıcı taraftar / futbolcu / takım sorumlusu. Uygulama içi otomatik yenilenen abonelik; "Satın Alımları Geri Yükle" düğmesi zorunlu.
- **Hesap kurulumu (hesap açılınca):** Apple: Paid Apps sözleşmesi + banka (yeni IBAN) + vergi formu + Small Business Program başvurusu. Google: ödeme profili + banka + vergi + %15 hesap grubu kaydı. Gizlilik metni ve mağaza veri beyanları güncellenir.
- **Reklam (AdMob):** gelir = gösterim ÷ 1000 × eCPM. TR yaklaşık eCPM: banner 0,1–0,3 $, tam ekran 1–3 $, ödüllü video 2–5 $. Günde 500 aktif kullanıcıyla ayda ~30–60 $; ödeme eşiği 100 $. Gerekenler: AdMob hesabı, `app-ads.txt`, iOS ATT, AB onay penceresi, 18 yaş altı için çocuğa uygun reklam, beyan güncellemesi.
  - **Öneri:** bu ölçekte AdMob yerine yerel sponsor (mevcut sponsor şeridi + afiş sponsor bandı); reklam eklenirse "reklamsız" premium avantajı olsun.
- **İstisna sınırı 2026: 5,3 milyon TL** (kullanıcı teyit etti; yakın vadede aşılması beklenmiyor).
- **Kapalı altyapı:** önce kod kurulur, kapı kapalı; açmak sürüm gerektirmez (önizleme: https://claude.ai/artifact/UZNvxuXvs79qbqVwiJPYVe). Apple ilk ürünü yeni derlemeyle incelemeye ister → demo hesabı deneme listesinde.
- **Muhasebeciye sorulacak:** Apple/Google'a fatura gerekip gerekmediği; sınır aşılırsa ne olacağı.

## 42. Veli hesabı: 18 yaş altı futbolcunun anketini veli cevaplasın — TASARIM AŞAMASI (2026-11-30)
- **İstek:** Telefonu olmayan 18 yaş altı futbolcunun katılım anketini (ve izinlerini) veli kendi ana sayfasında görüp cevaplayabilsin.
- **A — uygulamasız yol (düşük maliyet, önce bu):** futbolcu kaydına "Veli telefonu"; ankette WhatsApp düğmesi çocuğun telefonu yoksa kişisel bağlantıyı (ligmasasi.com/katilim) veliye gönderir. Eksik: veliye kendiliğinden bildirim yok.
- **B — veli hesabı (orta maliyet):** Kayıt Ol'da "Veli" rolü; "Çocuğumu Bağla" → bağlantıyı takım sorumlusu onaylar (bir velinin birden çok çocuğu, bir çocuğun iki velisi olabilir). Veli ana sayfasında çocuk kartı: sıradaki maç + Geliyor/Gelemiyor, geçen maç. Anket açılınca veliye de push (push_players_only kuralına veli istisnası). Sorumlunun listesinde "Veli: Ayşe K. cevapladı".
- **Hukuk bağlantısı:** not 35'teki veli onayı (KVKK, foto/video, sağlık beyanı) aynı veli hesabından verilir; avukat cevabı bekleniyor. Mağaza beyanları (çocuk verisi) güncellenecek.
- **Tasarım önizlemesi:** https://claude.ai/artifact/G9sNkRoFDcsiMYzGP6BkkP — A tek büyük "Çocuğum" kartı, B çocuk hapları (çok çocuklu veli), C "Senden Beklenenler" listesi (anket + izin + sağlık beyanı), D sorumlu tarafı (cevabı kim verdi, veliye WhatsApp, bağlantı talebi).
- **Kararlar (2026-11-30):** tasarım **C** ("Senden Beklenenler" listesi). Çocuğun telefonu varsa anketi çocuk cevaplar, veli onaylar ya da değiştirir; telefonu yoksa veli doğrudan cevaplar. Alt yaş kategorilerinde kurucu / takım sorumlusu futbolcu kaydına **futbolcu telefonu (varsa), anne telefonu, baba telefonu** ayrı ayrı girer; anne-baba yoksa **vasi adı + vasi telefonu** kullanılır. Numarayı kurucu/sorumlu girdiği için veli o numarayla girince çocuk kendiliğinden bağlanır (ayrı bağlantı onayı yok). İkisine de ayrı bildirim; hangisi önce onaylarsa geçerli, son cevap geçerli.
- **Açık sorular:** veli hiç onaylamazsa sorumlu çocuğun cevabını sayar mı (öneri: sayar, sarı "onay bekliyor" görünür); velinin hesabı yoksa ilk davet SMS mi WhatsApp mı; 18'ini dolduran futbolcuda veli akışı kendiliğinden kapanır.
- **Eski sürüm:** veli kartı yalnız yeni sürümde; eski sürümde sorumlu WhatsApp bağlantısıyla devam eder.

## 43. Canlı kura: başka turnuvaya sunum + Instagram canlı yayını — KONUŞMA AŞAMASI (2026-11-30)
- **İstek:** Henüz başlamamış lig için yaptığımız canlı kurayı başka bir turnuvaya sunum olarak göstermek, kurayı turnuva sahibine devretmek ve kurayı aynı anda turnuvanın Instagram hesabında canlı yayınlamak.
- **Bugünkü durum (kod gerekmez):**
  - Canlı kurayı yalnız admin değil, **kurucu başkan ve bölge sorumlusu** da başlatabiliyor (`create_live_draw`: `owns_league` / `owns_season`). Akış: Fikstür → **Fikstür Kurası** → **Canlı yayınla** → Başlangıç + Süre.
  - Şart: sezon + grup + takımlar girili, grupta hiç maç yok. Kura bitince maçlar yazılır; Yönetim Paneli › Canlı Kuralar'dan iptal / geri alma var.
  - `get_live_draw` anon'a açık, yani kayıtsız izleyiciye web sayfası açmak için sunucu hazır. Bugün kuraya doğrudan açılan bir web linki (deep link) yok; kura uygulamada haber kartından açılıyor.
- **Sunum yolu:** demo lige boş bir sezon/grup (ör. 8 takımlı "Sunum Kupası") açıp toplantıda canlı kurayı başlatmak; sonra Canlı Kuralar → Geri Al ile temizlemek. Gerçek turnuvada kurayı sahibi kendi hesabından başlatır.
- **Instagram canlı:** uygulama Instagram'da kendiliğinden canlı açamaz (Instagram dışarıdan canlı başlatma API'si vermiyor). Çalışan yol: bilgisayarda **OBS** (ücretsiz) → Instagram **Canlı Yayın Yapımcısı** (masaüstü instagram.com, profesyonel hesap, yayın anahtarı / RTMP). OBS'de kura ekranı (web) + isteğe bağlı kamera (sunucu) + turnuva logosu. Instagram dikey (9:16); telefon görünümündeki kura ekranı bu ölçüye uyar. İkinci telefonla ekran çekmek mümkün ama kalitesiz.
- **Geliştirilebilecekler (onay bekliyor):**
  - **Web'de canlı kura görünümü / yayın modu:** menü ve bant yok, tam ekran, büyük yazı, köşede "Lig Masası'nda izle" + QR. Yalnız web'de yapılırsa eski sürümler etkilenmez. Maliyeti düşük.
  - **Herkese açık link** (ligmasasi.com/kura/<id>): kayıtsız izleyici tarayıcıdan izler. Maliyeti düşük-orta. Yeni sayfaya `?v=` eklenmeli (hosting önbelleği 1 saat).
  - Turnuva sahibine tek sayfalık "Kura yayını nasıl yapılır" rehberi (OBS + Instagram adımları).
- **Sıra:** web'de canlı kura görünümünün tasarımı sonraki konuşmada detaylandırılacak (önizleme → onay → kod).

## 44. Önemli an / gol videoları: 50+ turnuvada MP4 planı — KISMEN YAPILDI (2026-12-01)
- **Yapıldı (release):**
  - Onaylanmamış önemli anların MP4'leri siliniyor (reddedilen, 7 günden eski bekleyen, yayını maçtan kaldırılmış). Onaylılar kalır; yalnız `moments/` dosyaları silinir (bir an gol dosyasını gösterebiliyor).
  - Yeni MP4'ler küçük: yatay 720p 3 Mbps, hikâye 1080×1920 4 Mbps (20 sn ≈ 7-10 MB; önce ~20 MB).
  - Yüksek güvenli bekleyen anların MP4'ü onay beklemeden hazırlanır; sorumlu onaylayınca hemen görünür.
- **Ölçüm (2026-12-01):** `clips` kovası ~7,4 GB (goller 6,3 GB, anlar 770 MB); maç başı ~300 MB. 50 turnuva tahmini: ayda ~500 GB depolama, haftada ~4 TB izlenme trafiği. Asıl maliyet trafik.
- **Sırada (onay bekliyor):**
  - **Kartta MP4 durumu:** onay sayfasında "MP4 hazırlanıyor / hazır / hazırlanamadı"; İzle hazırsa MP4'ü oynatır.
  - **Kesiti kaydır + yeniden oluştur:** Düzenle penceresinde başlangıç/bitiş için −5 / +5 sn; kaydedince eski MP4 silinir, yeni kesit bir sonraki çalışmada hazırlanır (YouTube önizlemesiyle kontrol).
  - **Faz 3 — Cloudflare R2:** yeni MP4'ler R2'ye (izlenme trafiği ücretsiz), eskiler bir kerelik taşınır; eski sürümler eski adresi okuduğu için bir süre iki yerde. ~10 turnuvaya gelmeden.
  - **Faz 4 — bulutta üretim:** Mac yerine kuyruklu bulut işçisi (ffmpeg), maç bitince sıraya girer, paralel üretim; Mac yedek. ~20+ turnuvada.
  - **Faz 5 — saklama kuralı:** biten sezonda gol + onaylı an videoları kalır; pasif turnuvada 1 yıl sonra düşük kaliteye inme ya da yalnız YouTube bağlantısı (karar kullanıcıda).
  - **Faz 6 — paket bazlı kota:** ücretsiz pakette yalnız gol MP4'ü, ücretli pakette önemli anlar da ya da maç başı MP4 sınırı (gelir modeliyle, not 41).

## 45. Haberlerde sponsor reklamı — YAPILDI (2026-12-03, release 627c55b; APK bekliyor)
- **Neden bekliyor:** haftalık kullanım kotası doldu; sıfırlama 4 Aralık 22:00.
- **Önizleme:** https://claude.ai/artifact/1gAnEzMbagCUborFY2bgfG
- **Akış:** en üstte sabit kart, sarı bantta "SPONSORLU · REKLAM", sponsor görseli + logo + başlık + Siteye Git ("Tümü"nde de en üstte).
- **Detay:** "Bu yazı X reklamıdır" uyarısı, Siteye Git / Ara düğmeleri, yorum ve tepki kapalı.
- **Haber Ekle:** Sponsorlu içerik anahtarı, sponsor seçimi (Sponsor Yönetimi'nden), düğme türü + bağlantı, İlk sırada tut, yayın aralığı (bitince kendiliğinden iner).
- **Kurallar:** turnuva başına aynı anda en çok 1 sabit sponsorlu haber; bildirim yok; görüntülenme ve tıklama sayılır.
- **Eski sürüm:** sponsorlu haber normal duyuru gibi görünür (etiketsiz, düğmesiz).
- **Mağaza:** Play "Reklam içerir": ilk sponsorlu haber yayına girdiği gün "Evet" yapılacak (Google sponsorlu makale / akış içi reklamı reklam sayıyor); sayım anonim olduğu için Veri güvenliği formu değişmez.

## 46. Turnuva fotoğrafları: kişi ve turnuva görünümü — YAPILDI (2026-12-03, release 627c55b; APK bekliyor)
- **Önizleme:** https://claude.ai/artifact/1depxrpYrdLLbLErDmzqW9
- **Oyuncu kartı › Fotoğraflar sekmesi:** her turnuva bir satır (fotoğraf, takım, sezon, çekim tarihi); durum Dekupe hazır / Dekupe bekliyor / Fotoğraf eksik; yetkiliye DEĞİŞTİR / ÇEK; üstte "2 / 3" sayacı; futbolcu yalnız durumu görür.
- **Yönetim Paneli › Fotoğraf Durumu:** turnuva + sezon + bölge seçimi; Çekilmiş / Eksik / Dekupe bekliyor sayıları; takımlar eksiği çok olan üstte, ilerleme çubuğu; takıma dokununca mevcut Kadro Fotoğrafları açılır. Kurucu kendi turnuvasını, bölge sorumlusu kendi bölgesini görür.
- **Altyapı:** `player_league_photos` (oyuncu + turnuva), `photo_targets`, dekupe tabloları hazır; yeni özet RPC'si gerekir.
