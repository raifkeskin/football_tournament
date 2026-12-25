"""Disk bekçisi (2026-12-25): disk %85'i geçince, %90'daki disk freninden
önce yer açar. Fren goal_clips.disk_dolu'dadır: %90'da tam yayın indirme
durur ve Telegram'a uyarı gider.

En eski maç yayınlarını sırayla siler, disk %83'e inince durur. Yalnız
"isteğe bağlı" bekletilen yayınlar silinir. Bir yayının silinmesi için:
  - gol ve önemli an taraması bitmiş olmalı,
  - maç bitişinden en az 12 saat geçmiş olmalı,
  - hazırlanacak onaylı gol ya da önemli an MP4'ü kalmamış olmalı,
  - sırada ya da süren kullanıcı kesiti (Kesit Al) olmamalı,
  - maç özetini bekliyor olmamalı.
Bu yayınlar normalde ertesi gün 18:00'e ya da 2 güne kadar elle düzeltme ve
kesit alma için tutuluyordu. Silinince uygulamada düzenleme kapanır
(stream_deleted_at). Silinenler Telegram'la bildirilir.
"""
from __future__ import annotations

import glob
import os
import shutil
import time

import goal_clips as g
import fast_scan

TEMIZLIK_SINIR = 0.85   # bu dolulukta temizlik başlar (fren %90: goal_clips.DISK_SINIR)
HEDEF = 0.83            # bu dolulukta temizlik durur
MIN_YAS = 12 * 3600     # maç bitişinden bu kadar sonra silinebilir


def _oran():
    u = shutil.disk_usage(g.VIDEO_DIR)      # videoların diski (harici SSD ya da bilgisayar)
    return u.used / u.total


def _boyut(d):
    t = 0
    for root, _, files in os.walk(d):
        for n in files:
            try:
                t += os.path.getsize(os.path.join(root, n))
            except OSError:
                pass
    return t


def _silinebilir(vid, meta):
    if not (meta.get('done') and meta.get('moments_done', True)):
        return False
    if time.time() - (meta.get('finished') or time.time()) < MIN_YAS:
        return False
    mid = meta.get('match_id')
    if not mid:
        return False
    v, m = g.q(vid), g.q(mid)
    kalan = g.psql(f"""
select (select count(*) from public.match_highlights where kind = 'goal' and video_id = {v}
          and status = 'approved' and story_url is null and staged_story_url is null
          and clip_tries < {g.MAX_TRIES})
     + (select count(*) from public.key_moments where video_id = {v} and status = 'approved'
          and clip_url is null and clip_tries < {g.MAX_TRIES})
     + (select count(*) from public.user_clips where match_id = {m}
          and status in ('queued', 'running'))
     + (select count(*) from public.match_highlight_jobs j
          join public.matches mm on mm.id = j.match_id
          left join public.match_summaries s on s.match_id = j.match_id
         where j.match_id = {m} and j.status = 'done'
           and j.finished_at > now() - interval '3 days' and mm.status = 'finished'
           and not public.is_demo_league(mm.league_id)
           and (s.match_id is null or s.status = 'regenerate'))""")
    return (kalan or '').strip() == '0'


def _mac_adi(mid):
    try:
        return g.psql(f"""
select coalesce(h.name, '?') || ' - ' || coalesce(a.name, '?') from public.matches m
  left join public.teams h on h.id = m.home_team_id
  left join public.teams a on a.id = m.away_team_id
 where m.id = {g.q(mid)}""") or str(mid)[:8]
    except Exception:
        return str(mid)[:8]


def temizle():
    try:
        once = _oran()
    except OSError:
        return
    if once < TEMIZLIK_SINIR:
        return
    adaylar = []
    for d in glob.glob(os.path.join(fast_scan.CACHE, '*')):
        vid = os.path.basename(d)
        meta = fast_scan._meta(vid)
        try:
            t = meta.get('finished') or os.path.getmtime(d)
        except OSError:
            continue
        adaylar.append((t, vid, d, meta))
    adaylar.sort(key=lambda x: x[0])   # en eski maç önce
    silinen = []
    for _, vid, d, meta in adaylar:
        if _oran() < HEDEF:
            break
        try:
            if not _silinebilir(vid, meta):
                continue
        except Exception as e:
            g.log('disk bekçisi: kontrol edilemedi', vid, str(e)[-150:])
            continue
        boy = _boyut(d)
        shutil.rmtree(d, ignore_errors=True)
        try:
            g.psql("update public.match_highlight_jobs set stream_deleted_at = now() "
                   f"where match_id = {g.q(meta.get('match_id'))} and stream_deleted_at is null")
        except Exception:
            pass
        silinen.append((meta.get('match_id'), boy))
        g.log(f'disk bekçisi: tam yayın silindi {vid} ({boy / 1e9:.1f} GB)')
    if not silinen:
        g.log(f'disk bekçisi: disk %{once * 100:.0f} dolu, silinebilecek yayın yok')
        return
    toplam = sum(b for _, b in silinen) / 1e9
    maclar = '\n'.join(f'• {_mac_adi(mid)}' for mid, _ in silinen)
    g.notify_admins(
        f'🧹 Disk %{once * 100:.0f} doluydu: {len(silinen)} eski maç yayını silindi '
        f'({toplam:.1f} GB), şimdi %{_oran() * 100:.0f}.\n{maclar}\n'
        'Bu maçlarda elle kesit düzeltme ve Kesit Al artık yapılamaz.')
