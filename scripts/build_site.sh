#!/usr/bin/env bash
# Tanıtım sitesini (ligmasasi.com) build/site içine toplar.
# Önce `flutter build web` çalışmış olmalı: statik sayfalar anon anahtarı
# yerleştirilmiş hâlleriyle build/web'den alınır.
# Web uygulamasının kendisi (build/web) yonetim.ligmasasi.com'a gider.
set -euo pipefail
cd "$(dirname "$0")/.."

[[ -f build/web/index.html ]] || { echo "Önce flutter build web (build/web yok)." >&2; exit 1; }

rm -rf build/site
mkdir -p build/site
cp -R site/. build/site/
# Tanıtım ana sayfası aktif turnuva listesini anon anahtarla okur.
ANON_KEY="$(grep -A2 "'SUPABASE_ANON_KEY'" lib/core/config/app_config.dart | grep -oE "eyJ[A-Za-z0-9._-]+")"
[[ -n "$ANON_KEY" ]] || { echo "Anon anahtar bulunamadı (app_config.dart)." >&2; exit 1; }
sed -i '' "s|__SUPABASE_ANON_KEY__|$ANON_KEY|g" build/site/index.html

# Paylaşılan linkler (haber, katılım, maç önü) ve mağaza/hukuk sayfaları
# ana adreste kalır; eski sürümlerin linkleri bozulmaz.
for f in haber ozet mac turnuva p davet katilim indir teklif sozlesme kosullar gizlilik cerez destek hesap-silme instagram-baglandi; do
  cp "build/web/$f.html" build/site/
done
cp -R build/web/mac-onu build/site/
cp -R web/.well-known build/site/
cp -R web/icons build/site/
cp web/logo-lm.png web/favicon.png web/og-indir.jpg web/og-davet.jpg web/og-ozet.jpg build/site/

echo "==> build/site hazır ($(find build/site -type f | wc -l | tr -d ' ') dosya)"
