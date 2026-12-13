"""Akıllı kesit penceresi (gol + önemli an MP4'leri).

Sabit 20 sn yerine:
  1. Tekrar: golden / andan sonraki ~15 sn içinde yayıncı tekrara geçerse
     (skor tabelası gibi sabit yayın grafikleri ekrandan kalkar) kesit
     tekrarın sonuna kadar uzar, en çok MAX_LEN sn. Tekrar sığmıyorsa
     tekrarın sığan son açısında (sahne geçişi) biter; hiç sığmıyorsa
     tekrardan hemen önce biter (eksik kalan süre başa eklenir).
  2. Spiker: tekrar yoksa kesit sonu konuşmanın ortasına düşüyorsa ilk
     duraklamaya kadar uzar (en çok +EXTEND_SPEECH sn), yoksa geriye en
     yakın duraklamaya çekilir. Başlangıç da konuşma ortasındaysa en yakın
     önceki duraklamaya alınır.
  3. Her kesitin sesi sonda FADE_OUT sn yumuşakça kısılır (make()).

Hesap yalnız kaynak dosyadan (tam yayın ya da yedek parça); hata olursa
eski sabit pencere kullanılır. numpy gerekir (goal-clips-venv).
"""
import subprocess

import numpy as np

FFMPEG = '/opt/homebrew/bin/ffmpeg'
BASE_LEN = 20.0
MAX_LEN = 30.0
EXTEND_SPEECH = 5.0
SNAP_BACK = 3.0
FADE_OUT = 0.4
REPLAY_WINDOW = 15.0     # tekrar golden/andan en geç bu kadar sonra başlamalı
FPS = 4                  # grafik taraması kare hızı
GW, GH = 320, 180        # grafik taraması çözünürlüğü


def _frames(src, start, dur):
    """[start, start+dur) gri kareler (n, GH, GW) ve zamanları."""
    raw = subprocess.run(
        [FFMPEG, '-v', 'error', '-ss', f'{max(0.0, start):.2f}', '-i', src, '-t', f'{dur:.2f}',
         '-vf', f'fps={FPS},scale={GW}:{GH},format=gray', '-f', 'rawvideo', '-'],
        capture_output=True, timeout=180, check=True).stdout
    n = len(raw) // (GW * GH)
    arr = np.frombuffer(raw[:n * GW * GH], np.uint8).reshape(n, GH, GW).astype(np.float32)
    return arr, max(0.0, start) + np.arange(n) / FPS


def _overlay_presence(frames, ref_n):
    """Her kare için sabit yayın grafiğinin (skor tabelası, logo) görünme
    oranı. Referans: ilk ref_n kare (canlı yayın). Grafik yoksa None."""
    ref = frames[:ref_n]
    if len(ref) < 8:
        return None
    mean = ref.mean(0)
    std = ref.std(0)
    gy, gx = np.gradient(mean)
    edge = np.hypot(gx, gy)
    mask = (std < 7) & (edge > 18)
    if mask.sum() < 60:
        return None
    diff = np.abs(frames[:, mask] - mean[mask])
    return (diff < 22).mean(1)


def _runs(flags, times, need):
    """flags içinde en az need ardışık True olan bölümlerin başlangıç/bitiş zamanları."""
    out, i = [], 0
    while i < len(flags):
        if flags[i]:
            j = i
            while j < len(flags) and flags[j]:
                j += 1
            if j - i >= need:
                out.append((times[i], times[j - 1] + 1.0 / FPS, j < len(flags)))
            i = j
        else:
            i += 1
    return out


def _scene_cuts(frames, times):
    """Sahne geçişleri (art arda iki karenin ortalama farkı büyük)."""
    d = np.abs(np.diff(frames, axis=0)).mean((1, 2))
    out = []
    for i, v in enumerate(d):
        near = np.concatenate([d[max(0, i - 4):i], d[i + 1:i + 5]])
        if len(near) and v > 22 and v > 2.2 * float(np.median(near)):
            out.append(float(times[i + 1]))
    return out


def find_replay(src, s, anchor):
    """Golden sonraki tekrar: (başlangıç, bitiş | None, [sahne geçişleri]) ya da None."""
    frames, times = _frames(src, s, MAX_LEN + 2)
    ref_n = int(max(2.0, anchor - s - 1) * FPS)   # gol anına kadar canlı yayın
    pres = _overlay_presence(frames, ref_n)
    if pres is None:
        return None
    # Grafik ancak 0,75 sn net görünürse "var" sayılır (geçiş grafiğinin
    # arkasından yarı görünmesi tekrarı bitirmez).
    k = 3
    stable = np.array([bool((pres[i:i + k] >= 0.85).all()) and i + k <= len(pres)
                       for i in range(len(pres))])
    absent = ~stable
    for a, b, closed in _runs(absent, times, int(2 * FPS)):
        if a <= anchor + 1 or a > anchor + REPLAY_WINDOW:
            continue
        cuts = [t for t in _scene_cuts(frames, times) if a + 3 < t]
        return a, (b if closed else None), cuts
    return None


def _speech(src, start, dur):
    """50 ms pencereli ses düzeyi (dB) ve konuşma eşiği."""
    raw = subprocess.run(
        [FFMPEG, '-v', 'error', '-ss', f'{max(0.0, start):.2f}', '-i', src, '-t', f'{dur:.2f}',
         '-vn', '-ac', '1', '-ar', '8000', '-f', 's16le', '-'],
        capture_output=True, timeout=120, check=True).stdout
    x = np.frombuffer(raw, np.int16).astype(np.float32)
    w = 400
    n = len(x) // w
    if n < 20:
        return None
    rms = np.sqrt((x[:n * w].reshape(n, w) ** 2).mean(1)) + 1.0
    db = 20 * np.log10(rms)
    floor = float(np.percentile(db, 15))
    loud = float(np.percentile(db, 85))
    if loud - floor < 8:   # ses düz (spiker yok ya da hep gürültü)
        return None
    thr = floor + (loud - floor) * 0.35
    return max(0.0, start) + np.arange(n) * 0.05, db < thr


def _pause_near(times, quiet, t, forward, limit):
    """t'den itibaren (ileri/geri) en az 0,3 sn süren ilk sessizliğin ortası."""
    need = 6
    idx = int(np.searchsorted(times, t))
    rng = range(idx, len(times)) if forward else range(min(idx, len(times) - 1), -1, -1)
    run = 0
    for i in rng:
        if abs(times[i] - t) > limit:
            break
        run = run + 1 if quiet[i] else 0
        if run >= need:
            mid = i - need // 2 if forward else i + need // 2
            return float(times[mid])
    return None


def _speaking(times, quiet, t):
    i = int(np.searchsorted(times, t))
    seg = quiet[max(0, i - 3):i + 3]
    return len(seg) and not seg.all()


def window(src, s, lead, log=print):
    """Kesit penceresi (başlangıç, süre), tam yayın / yedek parça saniyesi.
    s: eski sabit başlangıç, lead: başlangıçtan gol/an anına süre."""
    anchor = s + lead
    start, end, why = float(s), float(s) + BASE_LEN, ''
    try:
        rep = find_replay(src, s, anchor)
    except Exception as e:
        rep = None
        log('tekrar taraması atlandı:', str(e)[-120:])
    if rep:
        a, b, cuts = rep
        if b is not None and b + 0.5 - start <= MAX_LEN:
            end, why = b + 0.5, 'tekrar sonuna kadar (canlıya dönüş)'
        else:
            fit = [t for t in cuts if a + 4 <= t <= start + MAX_LEN]
            if fit:
                end, why = max(fit) - 0.1, 'tekrarın sığan açısı'
            else:
                end, why = max(anchor + 3, a - 0.2), 'tekrardan önce'
                if end - start < BASE_LEN:
                    start = max(0.0, end - BASE_LEN)
    try:
        sp = _speech(src, start - SNAP_BACK - 1, (end - start) + SNAP_BACK + EXTEND_SPEECH + 2)
    except Exception as e:
        sp = None
        log('ses taraması atlandı:', str(e)[-120:])
    if sp:
        times, quiet = sp
        if not rep and _speaking(times, quiet, end):
            room = min(EXTEND_SPEECH, start + MAX_LEN - end)
            p = _pause_near(times, quiet, end, True, room)
            if p is None:
                p = _pause_near(times, quiet, end, False, SNAP_BACK)
                if p is not None and p < anchor + 5:
                    p = None
            if p is not None:
                why = (why + ', ' if why else '') + f'spiker duraklaması ({p - end:+.1f} sn)'
                end = p
        if _speaking(times, quiet, start):
            p = _pause_near(times, quiet, start, False, min(SNAP_BACK, start + MAX_LEN - end))
            if p is not None:
                start = p
    start = max(0.0, start)
    dur = round(min(MAX_LEN, end - start), 2)
    if why:
        log('kesit penceresi:', why, f'→ {dur} sn')
    return round(start, 2), dur
