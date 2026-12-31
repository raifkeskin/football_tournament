#!/usr/bin/env bash
# Web sürümünü derleyip Firebase Hosting'e yayınlar.
# Adımlar sırayla çalışır; biri hata verirse script durur.
#
# Kullanım:
#   ./scripts/deploy_web.sh          # tam temizlikle
#   ./scripts/deploy_web.sh --fast   # flutter clean atlanır (daha hızlı)
set -euo pipefail

cd "$(dirname "$0")/.."

if [[ "${1:-}" != "--fast" ]]; then
  echo "==> flutter clean"
  flutter clean
fi

echo "==> flutter pub get"
flutter pub get

# Derleme kimliği: hata kayıtlarında görünür; web yığın izi bu kimliğin
# kaynak haritasıyla çözülür (tool/decode_errors.dart).
BUILD_ID="$(git rev-parse --short HEAD)"
if [[ -n "$(git status --porcelain -- lib pubspec.yaml)" ]]; then
  BUILD_ID="${BUILD_ID}-d$(date +%m%d%H%M)"
fi

echo "==> flutter build web --release (BUILD_ID=$BUILD_ID)"
flutter build web --release --source-maps --dart-define=BUILD_ID="$BUILD_ID"

# Kaynak haritası yayına konmaz (kaynak kodu açığa çıkarır); yerelde saklanır.
mkdir -p "build_maps/$BUILD_ID"
find build/web -name '*.js.map' -exec mv {} "build_maps/$BUILD_ID/" \;

# Statik sayfalar (katilim.html, haber.html, panel.html, teklif.html, sozlesme.html, mac-onu/) uygulamanın herkese açık anon anahtarını
# kullanır; anahtar tek yerde (app_config.dart) durur, burada yerleştirilir.
ANON_KEY="$(grep -A2 "'SUPABASE_ANON_KEY'" lib/core/config/app_config.dart | grep -oE "eyJ[A-Za-z0-9._-]+")"
if [[ -z "$ANON_KEY" ]]; then
  echo "Anon anahtar bulunamadı (app_config.dart)." >&2
  exit 1
fi
for f in build/web/katilim.html build/web/haber.html build/web/ozet.html build/web/mac.html build/web/panel.html build/web/teklif.html build/web/sozlesme.html build/web/p.html build/web/davet.html build/web/turnuva.html build/web/mac-onu/index.html; do
  sed -i '' "s|__SUPABASE_ANON_KEY__|$ANON_KEY|g" "$f"
done

# Uygulama bağlantısı doğrulama dosyaları (Android App Links / iOS Universal
# Links): derleme gizli klasörü atlarsa diye açıkça kopyalanır.
cp -R web/.well-known build/web/

# Tanıtım sitesi (ligmasasi.com) build/web'deki statik sayfalardan toplanır.
./scripts/build_site.sh

# İki site: ligmasasi.com = tanıtım (masterfutbol), yonetim.ligmasasi.com =
# web uygulaması (ligmasasi-yonetim). Yönetim alan adı henüz yanıt vermiyorsa
# tanıtım yayınlanmaz; yoksa web uygulaması erişilemez olurdu.
if curl -fsS -o /dev/null --max-time 15 https://yonetim.ligmasasi.com/; then
  echo "==> firebase deploy --only hosting (tanıtım + yönetim)"
  firebase deploy --only hosting
else
  # Geçiş dönemi: ligmasasi.com web uygulaması olarak güncellenir (yönetim
  # sitesinin ayarı masterfutbol'a uygulanır); tanıtım alan adı hazır olunca.
  echo "==> yonetim.ligmasasi.com hazır değil: web uygulaması ligmasasi.com'a da yayınlanıyor"
  python3 - <<'PY'
import json
c = json.load(open('firebase.json'))
app = next(h for h in c['hosting'] if h.get('site') == 'ligmasasi-yonetim')
c['hosting'] = [app, dict(app, site='masterfutbol')]
json.dump(c, open('firebase.app-only.json', 'w'), ensure_ascii=False, indent=2)
PY
  trap 'rm -f firebase.app-only.json' EXIT
  firebase deploy --only hosting --config firebase.app-only.json
fi

echo "==> Yayın tamamlandı."
