"""Mac yerel görüntü ve ses analiz yardımcıları (0 TL, Gemini gerektirmez).

Sağlananlar:
  1. Apple Vision OCR (Swift ile tek seferlik derlenir): skorbord ve 'TEKRAR'
     grafiği okuma.
  2. Ses RMS enerjisi (ffmpeg PCM -> Python array): spiker heyecan tepe
     noktaları ve tersine zaman çapası.
  3. Tersine Zaman Çapası (Anchor Timing): skorbord golü geç güncellediğinde
     [T_skor - 45 sn, T_skor] aralığında gerçek gol anını (T_gol) bulur.
  4. Tekrar (Replay) Koruma ve 20 sn Denge Kuralı: golden hemen sonra ekrana
     'TEKRAR' grafiği girerse kesiti tekrar başlamadan keser, kalan saniyeleri
     golün öncesine ekler.
"""
from __future__ import annotations

import array
import json
import math
import os
import re
import statistics
import subprocess
import tempfile

BREW = '/opt/homebrew/bin'
CACHE_DIR = os.path.expanduser('~/Library/Caches/LigMasasi')
BIN_DIR = os.path.join(CACHE_DIR, 'bin')
OCR_BIN = os.path.join(BIN_DIR, 'vision_ocr')
OCR_SRC = os.path.join(BIN_DIR, 'vision_ocr.swift')

REPLAY_WORDS = ('tekrar', 'replay', 'yeniden')
SCORE_RE = re.compile(r'(?<![A-Za-z0-9:])([0-9OoIl]{1,2})\s*[-:|/\s]\s*([0-9OoIl]{1,2})(?![A-Za-z0-9:])')
CLOCK_RE = re.compile(r'\b(\d{1,3})\s*:\s*(\d{2})\b')

_SWIFT_OCR_CODE = r"""import Foundation
import Vision
import AppKit

func runOCR(path: String, fast: Bool) -> [String] {
    let url = URL(fileURLWithPath: path)
    guard let img = NSImage(contentsOf: url),
          let tiff = img.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let cg = rep.cgImage else {
        return []
    }
    var lines: [String] = []
    let req = VNRecognizeTextRequest { request, _ in
        guard let obs = request.results as? [VNRecognizedTextObservation] else { return }
        for o in obs {
            if let top = o.topCandidates(1).first {
                lines.append(top.string)
            }
        }
    }
    req.recognitionLevel = fast ? .fast : .accurate
    req.recognitionLanguages = ["tr-TR", "en-US"]
    req.usesLanguageCorrection = false
    let handler = VNImageRequestHandler(cgImage: cg, options: [:])
    try? handler.perform([req])
    return lines
}

let args = CommandLine.arguments
var fast = false
var paths: [String] = []
for a in args.dropFirst() {
    if a == "--fast" { fast = true }
    else { paths.append(a) }
}
var result: [String: [String]] = [:]
for p in paths {
    result[p] = runOCR(path: p, fast: fast)
}
if let data = try? JSONSerialization.data(withJSONObject: result, options: []),
   let s = String(data: data, encoding: .utf8) {
    print(s)
} else {
    print("{}")
}
"""


def _tool(name):
    p = os.path.join(BREW, name)
    return p if os.path.exists(p) else name


def ensure_ocr_bin():
    """Apple Vision OCR ikili dosyasını gerekirse tek seferlik derler."""
    if os.path.exists(OCR_BIN):
        return OCR_BIN
    os.makedirs(BIN_DIR, exist_ok=True)
    with open(OCR_SRC, 'w') as f:
        f.write(_SWIFT_OCR_CODE)
    mod_cache = os.path.join('/tmp', 'ligmasasi_swift_cache')
    os.makedirs(mod_cache, exist_ok=True)
    out = subprocess.run(
        ['/usr/bin/swiftc', '-O', '-module-cache-path', mod_cache, OCR_SRC, '-o', OCR_BIN],
        capture_output=True, text=True)
    if out.returncode != 0:
        raise RuntimeError('swiftc vision_ocr derlenemedi: ' + (out.stderr or '')[-300:])
    return OCR_BIN


def ocr_images(paths, fast=False):
    """Verilen görüntü dosyaları için {yol: [satırlar]} döndürür."""
    if not paths:
        return {}
    bin_path = ensure_ocr_bin()
    cmd = [bin_path] + (['--fast'] if fast else []) + list(paths)
    out = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
    if out.returncode != 0:
        raise RuntimeError('vision_ocr: ' + (out.stderr or '')[-200:])
    return json.loads(out.stdout or '{}')


def ocr_image(path, fast=False):
    """Tek görüntü için tanınan metin satırlarını döndürür."""
    return ocr_images([path], fast=fast).get(path, [])


def _norm_tr(text):
    s = (text or '').replace('İ', 'i').replace('I', 'i').lower().replace('\u0307', '')
    for a, b in (('ı', 'i'), ('ş', 's'), ('ğ', 'g'), ('ü', 'u'), ('ö', 'o'), ('ç', 'c')):
        s = s.replace(a, b)
    return s


def has_replay_graphic(lines):
    """OCR satırlarında 'TEKRAR' / 'REPLAY' grafiği var mı?"""
    joined = _norm_tr(' '.join(lines or []))
    return any(w in joined for w in REPLAY_WORDS)


def _ocr_digit(tok):
    s = tok.replace('O', '0').replace('o', '0').replace('I', '1').replace('l', '1')
    return int(s) if s.isdigit() else None


def parse_scoreboard(lines):
    """Skorbord OCR çıktısından (home_score, away_score, clock_text) çıkarır."""
    raw_lines = [l.strip() for l in (lines or []) if l and l.strip()]
    joined = ' '.join(raw_lines)
    clock = None
    cm = CLOCK_RE.search(joined)
    if cm:
        clock = f'{int(cm.group(1)):02d}:{cm.group(2)}'
    # Saat bilgisini çıkar ki dakika:saniye skor sanılmasın.
    no_clock = CLOCK_RE.sub(' ', joined)
    score = None
    for m in SCORE_RE.finditer(no_clock):
        h, a = _ocr_digit(m.group(1)), _ocr_digit(m.group(2))
        if h is not None and a is not None and h <= 20 and a <= 20:
            # Yalnız iki tarafı da harf olmayan gerçek skor token'ı (ör. "O 0", "1|2", "2 |3")
            score = (h, a)
            break
    return score, clock


def audio_rms_series(src, start_sec=0.0, end_sec=None, sr=16000):
    """Video/ses dosyasından 1 saniyelik pencerelerle RMS enerji listesi döndürür.

    Dönen: [(mutlak_sn, rms_degeri), ...]
    """
    cmd = [_tool('ffmpeg'), '-v', 'error', '-ss', str(max(0.0, start_sec)), '-i', src]
    if end_sec is not None and end_sec > start_sec:
        cmd += ['-t', str(end_sec - start_sec)]
    cmd += ['-vn', '-ac', '1', '-ar', str(sr), '-f', 's16le', '-']
    proc = subprocess.run(cmd, capture_output=True, timeout=600)
    if proc.returncode != 0:
        raise RuntimeError('ffmpeg ses okunamadı: ' + (proc.stderr or b'').decode('utf-8', 'ignore')[-200:])
    samples = array.array('h')
    samples.frombytes(proc.stdout)
    n = len(samples)
    out = []
    sec_idx = 0
    for off in range(0, n, sr):
        chunk = samples[off:off + sr]
        if len(chunk) < sr // 4:
            break
        sq = sum(x * x for x in chunk) / len(chunk)
        out.append((start_sec + sec_idx, math.sqrt(sq)))
        sec_idx += 1
    return out


def audio_peaks(rms_series, min_gap=20, z_thresh=1.6, top_n=12):
    """RMS serisinden belirgin heyecan / spiker tepe noktalarını seçer."""
    if len(rms_series) < 3:
        return []
    vals = [v for _, v in rms_series]
    med = statistics.median(vals)
    mad = statistics.median(abs(v - med) for v in vals) or 1.0
    threshold = med + z_thresh * 1.4826 * mad
    cands = []
    for i in range(1, len(rms_series) - 1):
        t, v = rms_series[i]
        if v >= threshold and v >= rms_series[i - 1][1] and v >= rms_series[i + 1][1]:
            cands.append((t, v))
    cands.sort(key=lambda x: x[1], reverse=True)
    picked = []
    for t, v in cands:
        if all(abs(t - pt) >= min_gap for pt, _ in picked):
            picked.append((t, v))
        if len(picked) >= top_n:
            break
    picked.sort(key=lambda x: x[0])
    return picked


def _extract_frames(src, start_sec, end_sec, fps=1.0, crop_norm=None, out_dir=None):
    """[start_sec, end_sec] aralığından kareleri PNG olarak çıkarır.

    crop_norm: (x, y, w, h) 0..1 arası normalize kırpma alanı (opsiyonel).
    Dönen: [(mutlak_sn, dosya_yolu), ...]
    """
    vf_parts = [f'fps={fps}']
    if crop_norm:
        x, y, w, h = crop_norm
        vf_parts.append(f'crop=iw*{w}:ih*{h}:iw*{x}:ih*{y}')
    pattern = os.path.join(out_dir, 'f_%05d.png')
    cmd = [_tool('ffmpeg'), '-v', 'error', '-y']
    if fps <= 0.5:
        cmd += ['-skip_frame', 'nokey']
    cmd += [
        '-ss', str(max(0.0, start_sec)), '-i', src,
        '-t', str(max(0.5, end_sec - start_sec)),
        '-vf', ','.join(vf_parts), pattern,
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=300)
    if proc.returncode != 0:
        raise RuntimeError('ffmpeg kare çıkarılamadı: ' + (proc.stderr or '')[-200:])
    files = sorted(f for f in os.listdir(out_dir) if f.startswith('f_') and f.endswith('.png'))
    return [(start_sec + i / fps, os.path.join(out_dir, f)) for i, f in enumerate(files)]


def resolve_goal_anchor(src, t_skor, pre_sec=45.0, default_delay=18.0):
    """Tersine Zaman Çapası: skorbordun arttığı T_skor anından geriye giderek
    [T_skor - pre_sec, T_skor] aralığındaki ses RMS tepe noktasıyla gerçek
    gol anını (T_gol) bulur. Spiker sessizse varsayılan gecikme düşülür.
    """
    win_start = max(0.0, t_skor - pre_sec)
    series = audio_rms_series(src, start_sec=win_start, end_sec=t_skor)
    if not series:
        return max(0.0, t_skor - default_delay), 'fallback'
    vals = [v for _, v in series]
    med = statistics.median(vals) or 1.0
    peak_t, peak_v = max(series, key=lambda x: x[1])
    if peak_v >= med * 1.45:
        return peak_t, 'audio_rms'
    return max(0.0, t_skor - default_delay), 'fallback'


def find_replay_start(src, t_gol, max_after=15.0, fps=1.0, crop_norm=None):
    """Golden sonra [t_gol + 1, t_gol + max_after] aralığında 'TEKRAR' /
    'REPLAY' grafiğinin ekrana girdiği ilk saniyeyi döndürür (yoksa None).
    """
    with tempfile.TemporaryDirectory() as tmp:
        frames = _extract_frames(src, t_gol + 1.0, t_gol + max_after,
                                 fps=fps, crop_norm=crop_norm, out_dir=tmp)
        if not frames:
            return None
        ocr_map = ocr_images([p for _, p in frames], fast=True)
        for t, p in frames:
            if has_replay_graphic(ocr_map.get(p, [])):
                return t
    return None


def compute_clip_window(t_gol, replay_at=None, length=20.0, default_lead=12.0):
    """20 sn'lik kesit penceresini (start_sec, end_sec) hesaplar.

    Golden hemen sonra 'TEKRAR' grafiği giriyorsa: kesit tekrar anından
    hemen önce biter, kalan saniyeler golün öncesine eklenir (toplam 20 sn).
    """
    normal_end = t_gol + (length - default_lead)
    if replay_at is not None and t_gol < replay_at < normal_end:
        end = max(t_gol + 2.0, replay_at - 0.5)
        start = max(0.0, end - length)
        return start, start + length
    start = max(0.0, t_gol - default_lead)
    return start, start + length


def scan_scoreboard_goals(src, duration, fps=0.5, crop_norm=(0.0, 0.0, 0.45, 0.22)):
    """Tam videodaki skorbord değişimlerinden gol tavan zamanlarını (T_skor)
    çıkarır ve Tersine Zaman Çapası ile gerçek T_gol zamanlarını döndürür.

    Dönen: [{'t_skor': float, 't_gol': float, 'anchor': str, 'score': (h, a)}, ...]
    """
    events = []
    prev_score = None
    chunk = 600.0
    t = 0.0
    while t < duration:
        end = min(duration, t + chunk)
        with tempfile.TemporaryDirectory() as tmp:
            frames = _extract_frames(src, t, end, fps=fps, crop_norm=crop_norm, out_dir=tmp)
            if frames:
                ocr_map = ocr_images([p for _, p in frames], fast=True)
                for ft, fp in frames:
                    sc, _ = parse_scoreboard(ocr_map.get(fp, []))
                    if sc is None:
                        continue
                    if prev_score is None:
                        prev_score = sc
                        continue
                    dh, da = sc[0] - prev_score[0], sc[1] - prev_score[1]
                    if (dh == 1 and da == 0) or (dh == 0 and da == 1):
                        t_gol, anchor = resolve_goal_anchor(src, ft)
                        events.append({
                            't_skor': round(ft, 1),
                            't_gol': round(t_gol, 1),
                            'anchor': anchor,
                            'score': sc,
                        })
                        prev_score = sc
                    elif 0 <= sc[0] <= 20 and 0 <= sc[1] <= 20 and (dh >= 0 and da >= 0) and (dh + da <= 2):
                        prev_score = sc
        t = end
    return events


def find_goal_in_window(src, center_sec, pad_sec=90.0, fps=1.0, crop_norm=(0.0, 0.0, 0.45, 0.22)):
    """Sorumlu gol dakikasını girdiğinde tüm videoyu taramadan [center ± pad]
    dar penceresinde (1-2 sn içinde, 0 TL) gerçek gol anını (T_gol) bulur.

    Önce skorbord artışına + Tersine Zaman Çapasına bakar; skorbord değişimi
    yakalanamazsa penceredeki en güçlü ses RMS patlamasını döndürür.
    """
    start = max(0.0, center_sec - pad_sec)
    end = center_sec + pad_sec
    with tempfile.TemporaryDirectory() as tmp:
        frames = _extract_frames(src, start, end, fps=fps, crop_norm=crop_norm, out_dir=tmp)
        if frames:
            ocr_map = ocr_images([p for _, p in frames], fast=True)
            prev = None
            for ft, fp in frames:
                sc, _ = parse_scoreboard(ocr_map.get(fp, []))
                if sc is None:
                    continue
                if prev is None:
                    prev = sc
                    continue
                dh, da = sc[0] - prev[0], sc[1] - prev[1]
                if (dh == 1 and da == 0) or (dh == 0 and da == 1):
                    t_gol, anchor = resolve_goal_anchor(src, ft)
                    return round(t_gol, 1), anchor, sc
                prev = sc
    series = audio_rms_series(src, start_sec=start, end_sec=end)
    if series:
        peak_t, _ = max(series, key=lambda x: x[1])
        return round(peak_t, 1), 'window_rms', None
    return round(center_sec, 1), 'minute_fallback', None

