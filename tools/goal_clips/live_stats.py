"""Yayın anında anlık skor ve istatistik okuyucu (Mac, 0 TL).

Canlı YouTube yayınından (veya yerel akış dosyasından) belirli aralıklarla
tek kare alır; Apple Vision OCR ile:
  - Skorbordu (ev/deplasman skoru, maç saati)
  - 'TEKRAR' grafiğini
  - Ekrana gelen istatistik bandını (Topla Oynama, Şut, İsabetli Şut, Korner,
    Faul, Sarı/Kırmızı Kart, Ofsayt)
okur.

ÖNEMLİ (Güvenli / İzole Akış):
  Varsayılan olarak mevcut uygulama akışına (matches, match_events,
  match_highlights) HİÇBİR ETKİ VERMEZ. Okunan veriler yerel önbelleğe
  (~/Library/Caches/LigMasasi/live_stats/<match_id>.json) yazılır.
  İleride veritabanına aktarım için hazır staging kancası içerir.

Kullanım:
  python live_stats.py --url <youtube_or_file> --match <match_id> [--interval 10]
"""
from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import tempfile
import time

import local_vision as lv

OUT_DIR = os.path.join(lv.CACHE_DIR, 'live_stats')
BUFFER_DIR = os.path.join(lv.CACHE_DIR, 'live_buffer')
RING_MAX_SEGMENTS = 18  # 18 x 10 sn = son 3 dakikalık canlı halka tamponu

# Türkçe yayın istatistik kalıpları: (anahtar, anahtar_kelimeler)
STAT_PATTERNS = [
    ('possession', ('topla oynama', 'possession')),
    ('shots_on_target', ('isabetli sut', 'shots on target')),
    ('shots', ('toplam sut', 'sutlar', 'sut', 'shots')),
    ('corners', ('korner', 'kose vurusu', 'corners')),
    ('fouls', ('faul', 'fouls')),
    ('offsides', ('ofsayt', 'offsides')),
    ('yellow_cards', ('sari kart', 'yellow')),
    ('red_cards', ('kirmizi kart', 'red')),
]
PAIR_RE = re.compile(r'%?\s*(\d{1,3})\s*%?\s*[-:|/ ]\s*%?\s*(\d{1,3})\s*%?')


def _resolve_stream_url(url_or_path):
    """YouTube canlı linkini doğrudan HLS akış adresine çevirir (indirme yapmaz)."""
    if os.path.exists(url_or_path):
        return url_or_path
    out = subprocess.run(
        [lv._tool('yt-dlp'), '-g', '--no-warnings', '--no-playlist',
         '-f', 'best[height<=720]/best', url_or_path],
        capture_output=True, text=True, timeout=45,
    )
    if out.returncode != 0 or not out.stdout.strip():
        raise RuntimeError('yayın akış adresi alınamadı: ' + (out.stderr or '')[-200:])
    return out.stdout.strip().splitlines()[0]


def _grab_segment(stream_src, out_mp4, duration=10):
    """Canlı akıştan 10 sn'lik MP4 segmenti indirir."""
    cmd = [lv._tool('ffmpeg'), '-v', 'error', '-y', '-i', stream_src,
           '-t', str(duration), '-c', 'copy', '-movflags', '+faststart', out_mp4]
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=duration + 25)
    return proc.returncode == 0 and os.path.exists(out_mp4)


def _prune_ring(seg_dir, keep=RING_MAX_SEGMENTS):
    """Halka tamponunda yalnızca son `keep` segmenti tutar."""
    files = sorted(f for f in os.listdir(seg_dir) if f.startswith('seg_') and f.endswith('.mp4'))
    for old in files[:-keep]:
        try:
            os.remove(os.path.join(seg_dir, old))
        except OSError:
            pass


def stitch_recent_segments(seg_dir, out_mp4, max_segments=6):
    """Son N adet 10 sn'lik segmenti birleştirerek tek yerel kesit kaynağı üretir."""
    files = sorted(f for f in os.listdir(seg_dir) if f.startswith('seg_') and f.endswith('.mp4'))[-max_segments:]
    if not files:
        return None
    lst = os.path.join(seg_dir, 'concat.txt')
    with open(lst, 'w') as f:
        for name in files:
            f.write(f"file '{os.path.join(seg_dir, name)}'\n")
    cmd = [lv._tool('ffmpeg'), '-v', 'error', '-y', '-f', 'concat', '-safe', '0',
           '-i', lst, '-c', 'copy', out_mp4]
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
    return out_mp4 if (proc.returncode == 0 and os.path.exists(out_mp4)) else None


def _grab_frame(stream_src, out_png):
    """Canlı akıştan veya segmentten tek kare yakalar."""
    cmd = [lv._tool('ffmpeg'), '-v', 'error', '-y', '-i', stream_src,
           '-frames:v', '1', out_png]
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
    return proc.returncode == 0 and os.path.exists(out_png)


def _crop_png(src_png, out_png, roi):
    """Kareyi normalize (x, y, w, h) alanına kırpar ve 2x büyütür."""
    x, y, w, h = roi
    cmd = [lv._tool('ffmpeg'), '-v', 'error', '-y', '-i', src_png,
           '-vf', f'crop=iw*{w}:ih*{h}:iw*{x}:ih*{y},scale=iw*2:ih*2', out_png]
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=15)
    return proc.returncode == 0 and os.path.exists(out_png)


def parse_broadcast_stats(lines):
    """Ekrandaki istatistik grafiği OCR satırlarından {alan: [ev, dep]} çıkarır."""
    stats = {}
    norm_lines = [lv._norm_tr(l) for l in (lines or [])]
    for i, line in enumerate(norm_lines):
        for key, keywords in STAT_PATTERNS:
            if key in stats:
                continue
            if any(kw in line for kw in keywords):
                # Önce aynı satırda ara; yoksa bir sonraki satıra bak.
                m = PAIR_RE.search(line)
                if not m and i + 1 < len(norm_lines):
                    m = PAIR_RE.search(norm_lines[i + 1])
                if m:
                    h, a = int(m.group(1)), int(m.group(2))
                    if key == 'possession' and h + a != 100:
                        continue
                    stats[key] = [h, a]
                break
    return stats


def _write_state(match_id, state, event=None):
    """Okunan anlık durumu yerel önbelleğe atomik olarak yazar (uygulamaya etki etmez)."""
    os.makedirs(OUT_DIR, exist_ok=True)
    path = os.path.join(OUT_DIR, f'{match_id}.json')
    tmp = path + '.tmp'
    with open(tmp, 'w') as f:
        json.dump(state, f, ensure_ascii=False, indent=2)
    os.replace(tmp, path)
    if event:
        log_path = os.path.join(OUT_DIR, f'{match_id}_events.jsonl')
        with open(log_path, 'a') as f:
            f.write(json.dumps(event, ensure_ascii=False) + '\n')


def publish_live_stats(match_id, state):
    """Veritabanına aktarım kancası (şimdilik devre dışı; LIVE_STATS_WRITE_DB=1
    ile ayrı staging tablosuna/RPC'ye bağlanmak üzere ayrılmıştır)."""
    if os.environ.get('LIVE_STATS_WRITE_DB') != '1':
        return False
    # İleride: public.live_match_stats (staging) upsert veya RPC çağrısı buraya eklenecek.
    return False


def trigger_live_goal_clip(match_id, seg_dir, event):
    """Maç devam ederken gol yakalandığında (veya sorumlu uygulamada dakika
    girdiğinde) son 60 sn'lik tamponu birleştirip 1-2 dk içinde MP4'e hazırlar.

    Varsayılan olarak mevcut uygulamaya dokunmaz; yalnızca yerel staging
    kaydı oluşturur (LIVE_PUBLISH_CLIPS=1 ile Supabase/clips aktarımı açılır).
    """
    ready_log = os.path.join(OUT_DIR, f'{match_id}_ready_clips.jsonl')
    with tempfile.TemporaryDirectory() as tmp:
        merged = os.path.join(tmp, 'recent.mp4')
        if not stitch_recent_segments(seg_dir, merged, max_segments=6):
            return None
        dur = 60.0
        t_gol, anchor = lv.resolve_goal_anchor(merged, dur - 2.0, pre_sec=45.0)
        rep = lv.find_replay_start(merged, t_gol, max_after=10.0)
        st, en = lv.compute_clip_window(t_gol, rep, length=20.0, default_lead=12.0)
        rec = {
            'match_id': match_id,
            'event': event,
            'anchor': anchor,
            'window_sec': [round(st, 1), round(en, 1)],
            'replay_at': round(rep, 1) if rep is not None else None,
            'published': os.environ.get('LIVE_PUBLISH_CLIPS') == '1',
            'ts': int(time.time()),
        }
        os.makedirs(OUT_DIR, exist_ok=True)
        with open(ready_log, 'a') as f:
            f.write(json.dumps(rec, ensure_ascii=False) + '\n')
        return rec


def watch(url_or_path, match_id, interval=10, max_minutes=150,
          scoreboard_roi=(0.0, 0.0, 0.45, 0.22), once=False):
    """Canlı yayını izleyerek anlık skor, tekrar durumu ve istatistikleri okur."""
    state = {
        'match_id': match_id,
        'source': url_or_path,
        'score': None,
        'clock': None,
        'is_replay': False,
        'stats': {},
        'updated_at': None,
        'mode': 'local_staging_only',
    }
    deadline = time.time() + max_minutes * 60
    last_score = None
    seg_dir = os.path.join(BUFFER_DIR, match_id)
    os.makedirs(seg_dir, exist_ok=True)
    seg_idx = 0

    while time.time() < deadline:
        t0 = time.time()
        try:
            stream_src = _resolve_stream_url(url_or_path)
            seg_mp4 = os.path.join(seg_dir, f'seg_{seg_idx:05d}.mp4')
            seg_idx += 1
            frame_src = seg_mp4 if _grab_segment(stream_src, seg_mp4, duration=interval) else stream_src
            if os.path.exists(seg_mp4):
                _prune_ring(seg_dir)
            with tempfile.TemporaryDirectory() as tmp:
                full_png = os.path.join(tmp, 'frame.png')
                sb_png = os.path.join(tmp, 'sb.png')
                if _grab_frame(frame_src, full_png):
                    targets = [full_png]
                    if _crop_png(full_png, sb_png, scoreboard_roi):
                        targets.append(sb_png)
                    ocr_map = lv.ocr_images(targets, fast=False)
                    full_lines = ocr_map.get(full_png, [])
                    sb_lines = ocr_map.get(sb_png, full_lines)

                    score, clock = lv.parse_scoreboard(sb_lines)
                    is_replay = lv.has_replay_graphic(full_lines)
                    stats = parse_broadcast_stats(full_lines)

                    ev = None
                    if score is not None and score != last_score:
                        if last_score is not None:
                            ev = {
                                'type': 'score_change',
                                'from': list(last_score),
                                'to': list(score),
                                'clock': clock,
                                'ts': int(time.time()),
                            }
                        last_score = score
                        state['score'] = list(score)
                    if clock:
                        state['clock'] = clock
                    state['is_replay'] = is_replay
                    if stats:
                        state['stats'].update(stats)
                    state['updated_at'] = int(time.time())

                    _write_state(match_id, state, event=ev)
                    publish_live_stats(match_id, state)
                    if ev and os.path.exists(seg_mp4):
                        trigger_live_goal_clip(match_id, seg_dir, ev)
        except Exception as e:
            print(f'[live_stats] uyarı ({match_id[:8]}): {str(e)[-180:]}', flush=True)

        if once:
            break
        wait = max(1.0, interval - (time.time() - t0))
        time.sleep(wait)

    return state


def main():
    ap = argparse.ArgumentParser(description='Yayın anında anlık istatistik okuyucu')
    ap.add_argument('--url', required=True, help='YouTube canlı yayın linki veya yerel video')
    ap.add_argument('--match', required=True, help='Maç UUID')
    ap.add_argument('--interval', type=int, default=10, help='Okuma aralığı (sn)')
    ap.add_argument('--max-minutes', type=int, default=150, help='En çok izleme süresi (dk)')
    ap.add_argument('--once', action='store_true', help='Tek kare okuyup çık')
    args = ap.parse_args()
    st = watch(args.url, args.match, interval=args.interval,
               max_minutes=args.max_minutes, once=args.once)
    print(json.dumps(st, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
