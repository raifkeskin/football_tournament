#!/bin/bash
# YouTube yayını işlenene (post_live bitene) kadar 30 dk'da bir dener; hazır
# olunca verilen komutu çalıştırır. Kullanım: wait_youtube.sh <video_id> <komut...>
VID=$1; shift
PY="/Users/raifkeskin/Library/Application Support/LigMasasi/goal-clips-venv/bin/python"
T=$(mktemp -d)
for i in $(seq 1 48); do
  rm -f "$T"/t.*
  /opt/homebrew/bin/yt-dlp -q --no-warnings -f 140 --download-sections "*00:10:00-00:10:10" \
    -o "$T/t.m4a" "https://www.youtube.com/watch?v=$VID" >/dev/null 2>&1
  SZ=$(stat -f %z "$T/t.m4a" 2>/dev/null || echo 0)
  if [ "$SZ" -gt 50000 ]; then
    echo "$(date +%H:%M) $VID hazır, çalıştırılıyor: $*"
    rm -rf "$T"; cd "$(dirname "$0")" && exec "$@"
  fi
  echo "$(date +%H:%M) $VID henüz işlenmedi ($SZ bayt)"
  sleep 1800
done
rm -rf "$T"
