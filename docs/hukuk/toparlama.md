# Hukuki metinler: toparlama (3 Aralık 2026)

Karar (kullanıcı, 2026-12-03): bundan sonrası avukata sorulmadan bizim tarafımızda toparlanacak.
Kaynak: `avukat-notlari.md` (12 Kasım, 36 soru), geliştirme notları 4 / 33 / 35 / 42, veritabanı (`consent_versions`, `app_settings`).

## Bugünkü durum (veritabanından)
- Yürürlükteki onay sürümü **2026-10-v1** (ilk taslak metinler). Avukatın 12 Kasım dökümanları **2026-11-v2** olarak yüklü ama **TASLAK** (yürürlük tarihi 2098-12-31; yalnız deneme listesi görüyor).
- Sezon bazlı sağlık beyanı kurulu, **kapalı** (`season_health_enabled = false`).
- Web'deki metin sayfaları güncellenmedi; `web/cerez.html` yayınlanmadı.
- Periyodik imha işi kurulu (her ayın 1'i, `retention_purge`).

## A. Bizim karar vermemiz gerekenler
| # | Konu | Bizim önerimiz |
|---|------|----------------|
| A1 | Veri sorumlusu şahıs (Raif Keskin); adres yerine KEP | Şirket kurulana kadar KEP + e-posta; şirket kurulunca metinlerde unvan/MERSİS/adres değişir (liste C). VERBİS kaydı/muafiyeti ayrıca teyit edilmeli. |
| A2 | Yurt dışı aktarım (Supabase-Frankfurt, Google Firebase/Gemini, OpenWeather, Telegram) | **En riskli madde.** 2024 değişikliğinden sonra m.9 ana yol "uygun güvenceler" (standart sözleşme + Kurul'a bildirim); açık rıza yalnız arızi aktarım için. Hizmet sağlayıcıların sözleşmeleri (DPA) gözden geçirilmeli; metinde "açık rıza" dayanağı kullanılmamalı. 2026-12-04: Kapışma afişi, fotoğraf izni olan kişinin profil fotoğrafını kafa kafaya görsel üretimi için Gemini'ye gönderiyor (kişi başına bir kez; görsel bizde saklanıyor), aydınlatma metnindeki aktarım listesine eklenmeli. |
| A3 | Sağlık beyanı: katılım şartı + açık rıza çelişkisi | Beyan içeriği yalnız "katılmama engel durumum yok" + tarih + sürüm (rapor/teşhis yok) kalsın; metinde "verilmezse o turnuvaya katılım mümkün olmayabilir" açıkça yazılsın. |
| A4 | Açık Rıza Bölüm 5 (ad/istatistiklerin herkese açık yayını) | Kaldır: ad ve istatistik yayını temel hizmet (sözleşmenin ifası, m.5/2-c). Uygulama zaten böyle çalışıyor. |
| A5 | Haber yorumları ad + takımla herkese açık | m.5/2-c; yorum yazarken "Yorumun adınla herkese görünür" satırı. |
| A6 | Çerez: uygulamada izleme çerezi yok, onay penceresi yok | Uygulamada pencere gerekmez. Web'de YouTube/Instagram gömmeleri üçüncü taraf çerez bırakır: "dokununca yükle" (YouTube için çerezsiz alan adı). |
| A7 | TC: yalnız özet (hash) saklanıyor, dayanak meşru menfaat (m.5/2-f) | Devam; metinde "geri çevrilemez özet" açık yazılı. |
| A8 | NFC kimlik okutma: açık rıza | Devam (ibraz seçeneği olduğu için rıza serbest). |
| A9 | Saklama süreleri (onay/sağlık 10 yıl, hata kaydı 1 yıl, imha 6 ayda bir) | Kabul; imha zaten aylık. Hesap silinince ad-soyad + doğum tarihi turnuva geçmişinde kalıyor: maç kayıtları için meşru menfaat; istenirse yalnız doğum tarihi silinir. |
| A10 | Üye Sözleşmesi: İstanbul yetki maddesi | "Tüketici hakları saklıdır" cümlesi kalsın (tüketiciye karşı yetki maddesi geçersiz sayılabilir). |
| A11 | Bildirimler ve İYS | Maç/gol/kadro bildirimleri hizmet bildirimi. Kampanya/sponsor bildirimi gönderilmiyor (sponsorlu haberde push yok), bu yüzden İYS gerekmiyor; ileride kampanya bildirimi olursa izin + İYS. |
| A12 | 18 yaş altı (not 35 / 42) | Veli onayı: SMS bağlantısı + kod; veli hesabı tasarım C. Hangi kayıtların ispat için yeterli olduğu kararı bizde. |

## B. Uygulama boşlukları (geliştirme)
- B1: 2026-11-v2 metinleri yürürlüğe al (`effective_from = now()`); sonra açılan sezonlarda yeni metin istenir.
- B2: Web metin sayfalarını güncelle, `web/cerez.html`'i yayınla.
- B3: Sezon bazlı sağlık beyanını aç (`season_health_enabled`); lisans listesinde sezon beyanı sütunu; hesabı olmayan oyuncu için kâğıt beyan kaydı.
- B4: "Sosyal medya ve tanıtım" (photo_social) rızası kaydediliyor ama afiş/tanıtımda bakılmıyor.
- B5: Boy-kilo rızası (height_weight) artık gereksiz (karar: girilirse herkese açık); kutu kaldırılabilir.
- B6: Not 4: KVKK/sağlık onayı olmayan oyuncu esameye girmesin (yeni turnuvalardan itibaren, turnuva bazlı ayar).
- B7: Kayıt adımı: kimlik/TC ön kontrolü sunucuya gitmeden önce aydınlatma satırı gösteriliyor (28 Kasım); yeterli kabul ediyoruz.
- B8: Veli onayı (not 35 / 42).

## C. Şirket kurulunca değişecekler
Ticaret unvanı, MERSİS no, tescilli adres, KEP, e-posta, internet sitesi: Üyelik Sözleşmesi + 3 aydınlatma metni + saklama politikası. Banka hesabı (not 41) aynı dönemde.

## Sıra önerisi
1. A2 (yurt dışı aktarım) ve A4 (Bölüm 5) kararları → metinlere işle.
2. B1 + B2: metinleri yürürlüğe al, web'i güncelle (yeni sürüm gerekmez; metinler sunucudan geliyor).
3. B3: sezon sağlık beyanını aç (yeni sezonlarla).
4. B4 / B6 / B8: geliştirme sırasına.

## 4 Aralık 2026: metinler tamamlandı
- Onay penceresi (2026-11-v2, hâlâ TASLAK): aydınlatma metni güncel uygulamaya göre tamamlandı (maç görüntüleri ve kesitler, disiplin/ödüller, otomatik analizler, taraftar-futbolcu eşleşmesi, sağlayıcı listesi A2 ifadesiyle, aylık imha ve süreler, 18 yaş altı). Fotoğraf izinleri: uygulamada gösterim (dekupe, diziliş, anket) ve sosyal medya/tanıtım (afişler, kafa kafaya görsel, Gemini) ayrıldı. Boy-kilo kutusu kaldırıldı (B5; dayanak alenileştirme). Göç 20261204240000 canlı; geri alma supabase/manual.
- Uygulama içi kayıt metinleri (yeni sürümle): Kullanıcı Aydınlatma Metni (taraftar kaydı) yazıldı; taslak notları ve ev adresi/kişisel telefon/Gmail kaldırıldı, yerine info@ligmasasi.com + KEP. Taraftar Üyelik Koşulları 2026-12-v2 (yorum kuralları, hesap silme, tüketici hakları). Üye Sözleşmesi 2026-12-v2 (basketbol, yorumlar 7.5, hesap silme 12.1). Sporcu Aydınlatma Metni onay penceresindekiyle aynı. register_fan iki sürümü de kabul ediyor.
- Kalan: B1 yürürlüğe alma (B3 sezon sağlık beyanıyla birlikte), B2 web sayfaları, B4 afiş/kafa kafaya görselde sosyal medya iznine bakılması, A2 için hizmet sağlayıcılarla standart sözleşme + Kurul bildirimi (hukuki iş).
- 4 Aralık (devam): yurt dışı aktarım cümlesinden karşılıksız "uygun güvenceler" çıkarıldı; 18 yaş altı "veli onayıyla, turnuva sahibi aracılığıyla". Afişler ve Dev Randevu sosyal medya/tanıtım iznine bakıyor (poster_blocked_photos; v1 fotoğraf izni afişi kapsadığı için geçerli; demo hariç; yeni sürümle). **2026-11-v2 YÜRÜRLÜKTE** ve sezon sağlık beyanı AÇIK (göç 20261204270000). Web gizlilik sayfası aynı metinlerle güncellendi (yayın bekliyor). Telegram yönetici bildirimlerinden ad/telefon çıkarılmadı (25 bildirim, onay akışı bunlara dayanıyor).
