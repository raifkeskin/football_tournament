# Hesap açılınca yapılacaklar (uygulama içi satın alma)

Satış altyapısı kurulu ve KAPALI (dal `feat/satis-altyapi`). Ticari/özel hesap
açılınca sırayla:

## 1. Mağaza hesapları
- **Apple (App Store Connect › Business):** Paid Apps sözleşmesini onayla, banka
  bilgisine yeni IBAN'ı gir, vergi formunu doldur, Small Business Program'a
  başvur (%15 komisyon).
- **Google (Play Console › Ödeme profili):** banka + vergi bilgisi, %15 için
  hesap grubu kaydı.
- **Ürünleri iki mağazada aynı kimlikle aç:**
  - Turnuva ödemesi (2026-12-06'dan beri): tüketilebilir (consumable) **parça**
    ürünleri `parca_100`, `parca_200` … `parca_11000` (₺100 aralıklı, 110 ürün;
    fiyat = adındaki tutar). Tutar eşit parçalara bölünür, tek onayda adet olarak
    alınır. Ayar: `app_settings.tournament_pricing` (part_step / part_max).
    Ürünleri Claude betikle açar (App Store Connect API + Play API).
    **Google Play'de her parça ürününde "Çoklu adet" (multi-quantity) açık olmalı**;
    adedi kullanıcı Play penceresinde seçer, uygulama "Adet: N seçin" der.
  - Eski maç paketleri (`mac_paketi_*`) artık kullanılmıyor.
  - Otomatik yenilenen abonelik: `premium_aylik`, `premium_yillik`

## 2. Sunucu fonksiyonlarını yükle
```
supabase functions deploy iap-verify --project-ref qxdjebzszikeslobrozf
supabase functions deploy iap-notify --project-ref qxdjebzszikeslobrozf --no-verify-jwt
```

## 3. Anahtarlar (Claude'a ver, gizli ayar olarak girilir)
- **Apple:** App Store Connect › Users and Access › Integrations › In-App
  Purchase → yeni anahtar. Gerekenler: **Issuer ID**, **Key ID**, **.p8 dosyası**
  → `APPLE_IAP_ISSUER_ID`, `APPLE_IAP_KEY_ID`, `APPLE_IAP_PRIVATE_KEY`
- **Google:** Play Console › Kullanıcılar ve izinler → mevcut servis hesabına
  "finansal verileri görüntüleme, siparişleri ve abonelikleri yönetme" izni
  → `GOOGLE_PLAY_SA_JSON`
- **Bildirim anahtarı:** `IAP_NOTIFY_KEY` (Claude rastgele üretir)

## 4. Mağaza bildirim adresleri
- **Apple** (App Store Connect › Uygulama › App Store Server Notifications, V2):
  `https://qxdjebzszikeslobrozf.supabase.co/functions/v1/iap-notify?src=apple`
- **Google** (Play Console › Para kazanma kurulumu › Gerçek zamanlı geliştirici
  bildirimleri → Pub/Sub konusu, push aboneliği):
  `https://qxdjebzszikeslobrozf.supabase.co/functions/v1/iap-notify?src=google&key=<IAP_NOTIFY_KEY>`

## 5. Deneme ve açılış
- Apple incelemesi için demo hesabı `iap_preview_users` listesine eklenir;
  ilk ürünler yeni derlemeyle birlikte incelemeye gönderilir.
- Menüde Premium satırını yalnız premium üye ("Premium Üyeliğim"), admin ve
  deneme listesi görür; satış kilitli özelliğe dokununca açılır. Demo hesabı
  kurucu olduğu için kilide takılmaz → inceleme notuna yazılır:
  "Menü › Premium (demo hesabı deneme listesinde)". Hesap listeden çıkarılırsa
  inceleme satın almaya ulaşamaz.
- Sezonun maç başı ücreti girilir (boş = ücretsiz).
- Hazır olunca `iap_tournament_enabled` / `iap_premium_enabled` açılır (sürüm gerekmez).

Geri alma: `supabase/manual/rollback_20261128120000_iap_foundation.sql`
