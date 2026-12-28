#!/bin/bash
# Gol kesiti araçlarını (tools/goal_clips) üretime alır.
# launchd işleri (goal-clips, canli-gol, user-clips, mac-ozeti) ~/ligmasasi-uretim/guncel'den çalışır;
# ana klasördeki ya da bir worktree'deki kopya ÇALIŞMAZ. Değişiklik: feat dalı → release'e merge → bu betik.
#
#   tools/goal_clips/uretime_al.sh [ref]   ref = commit ya da dal (varsayılan release/1.0.0)
#   tools/goal_clips/uretime_al.sh --geri  bir önceki sürüme döner (tek adım)
#   --zorla                                 canlı kayıt sürerken de kurar (önerilmez: kayıt yarıda yeni koda geçebilir)
#
# Her sürüm ~/ligmasasi-uretim/surumler/<commit>'e çıkarılır (git archive; yazı tipleri, logo ve app_config.dart
# dahil, kod ROOT'tan okuyor), 'guncel' bağlantısı tek adımda yeni sürüme çevrilir. Son 5 sürüm saklanır.
set -euo pipefail
U="$HOME/ligmasasi-uretim"; SURUM="$U/surumler"
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
# üretim kopyasından çalıştırılınca (git deposu değil) ana proje klasörü; tüm worktree'ler aynı depoyu paylaşır
git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1 || REPO="$HOME/football_tournament"
YOLLAR=(tools/goal_clips assets/fonts assets/images/app_logo.png lib/core/config/app_config.dart)
ZORLA=0; GERI=0; REF=release/1.0.0
for a in "$@"; do case "$a" in --zorla) ZORLA=1 ;; --geri) GERI=1 ;; *) REF="$a" ;; esac; done

if [ $ZORLA = 0 ] && pgrep -f "canli_gol.py --mac" >/dev/null; then
  echo "Canlı kayıt sürüyor (canli_gol.py --mac). Maç bitince yeniden çalıştırın ya da --zorla."; exit 1
fi
mkdir -p "$SURUM"

degistir() {  # 'guncel' bağlantısını tek adımda surumler/$1'e çevirir
  /usr/bin/python3 -c "import os,sys
t,l=sys.argv[1],sys.argv[2]
if os.path.lexists(l+'.tmp'): os.remove(l+'.tmp')
os.symlink(t,l+'.tmp'); os.replace(l+'.tmp',l)" "surumler/$1" "$U/guncel"
}

if [ $GERI = 1 ]; then
  [ -f "$U/onceki" ] || { echo "Önceki sürüm kaydı yok."; exit 1; }
  o=$(cat "$U/onceki"); s=$(basename "$(readlink "$U/guncel")")
  [ -d "$SURUM/$o" ] || { echo "Önceki sürüm klasörü yok: $o"; exit 1; }
  degistir "$o"; echo "$s" > "$U/onceki"
  echo "$(date '+%F %T') $o ← $s (geri)" >> "$U/gecmis.log"
  echo "Geri alındı: $s → $o"; exit 0
fi

SHA=$(git -C "$REPO" rev-parse --short=10 "$REF^{commit}")
D="$SURUM/$SHA"
if [ ! -d "$D" ]; then
  rm -rf "$D.tmp"; mkdir -p "$D.tmp"
  git -C "$REPO" archive "$SHA" "${YOLLAR[@]}" | tar -x -C "$D.tmp"
  mv "$D.tmp" "$D"
fi
eski=""; [ -L "$U/guncel" ] && eski=$(basename "$(readlink "$U/guncel")")
[ "$eski" = "$SHA" ] && { echo "Zaten üretimde: $SHA"; exit 0; }
degistir "$SHA"; [ -n "$eski" ] && echo "$eski" > "$U/onceki"
echo "$(date '+%F %T') $SHA ($REF) ← ${eski:-yok}" >> "$U/gecmis.log"
# son 5 sürüm kalır (güncel ve önceki silinmez)
ls -1t "$SURUM" | grep -v '\.tmp$' | tail -n +6 | while read -r x; do
  [ "$x" = "$SHA" ] || [ "$x" = "$eski" ] || rm -rf "${SURUM:?}/$x"
done
echo "Üretimde: $SHA ($REF). Önceki: ${eski:-yok}. Geri almak: $0 --geri"
