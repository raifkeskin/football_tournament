"""GOL BULMA MODELİ sinyalleri (2 kare/sn): skorbord okuma, mor tekrar geçişi,
GOAL! yazısı, çoklu açı tekrar ekranı, ses RMS. hazirla() çıktılarından okur.
Her fonksiyonun ilk argümanı k = (klasör, önek): dosya = klasör/önek + ad + '.raw'."""
import os
import subprocess
import numpy as np
import cv2
from . import rakam as R

D = os.path.dirname(os.path.abspath(__file__))
FPS = 2
FFMPEG = '/opt/homebrew/bin/ffmpeg'
# Otomatik skorbordda skor kutuları yalnız bu uzunluktan (sn) uzun videoda aranır (tam maç);
# canlının 6-15 dk penceresinde tek gol olayı yanlış kutu buldurabiliyor (2026-12-24 denemesi).
SKOR_ARA_MIN = 1200


def dosya(k, ad):
    return os.path.join(k[0], k[1] + ad + '.raw')


def _kes(r):
    return f'crop={r[2] - r[0]}:{r[3] - r[1]}:{r[0]}:{r[1]}'   # gri: tek sayı genişlik kırpılmaz


def hazirla(src, klasor, onek='', oto=None):
    """Tam yayından tek geçişte sinyal dosyaları (skorbord kesiti, küçük kare,
    sağ alt köşe, 8 kHz ses). Varsa yeniden üretmez. -> k

    oto: önceki pencerede öğrenilmiş skorbord_oto profili (canlı kayıt): kesitleri
    aynı geçişte çıkarılır, profil yeniden aranmaz (okumazsa profil_sec)."""
    import subprocess
    os.makedirs(klasor, exist_ok=True)
    k = (klasor, onek)
    # 'skor2' (geniş skorbord kesiti, profiller için) 2026-12-23'te eklendi; eski
    # klasörlerde yoksa yeniden üretilmez (skorbord() eski 'skor' ile Champions okur).
    if all(os.path.exists(dosya(k, a)) for a in ('skor', 'kucuk', 'kose', 'ses')):
        return k
    tmp = {a: dosya(k, a) + '.tmp' for a in ('skor', 'skor2', 'kucuk', 'kose', 'ses')}
    parca = ['[a]crop=220:26:130:63,format=gray[sa]', '[b]scale=64:36,format=bgr24[sb]',
             '[c]crop=280:140:1000:560,scale=70:35,format=bgr24[sc]',
             f'[d]crop={R.GW2}:{R.GH2}:{R.GX0}:{R.GY0},format=gray[sd]']
    cikti = [('[sa]', 'skor'), ('[sd]', 'skor2'), ('[sb]', 'kucuk'), ('[sc]', 'kose')]
    ara = None
    if oto is not None:
        from . import skorbord_oto as SO
        U = oto.skor_birlesik()
        parca.append(f'[e]format=gray,{_kes(oto.rect)}[se]')
        cikti.append(('[se]', 'skor_oto'))
        if U:
            parca.append(f'[f]format=gray,{_kes(U)}[sf]')
            cikti.append(('[sf]', 'skor_oto_s'))
        elif SO.sure(src) >= SKOR_ARA_MIN:
            ara = SO.arama_alani(oto)
            parca.append(f'[f]fps={SO.ARA_FPS},format=gray,{_kes(ara)}[sf]')
            cikti.append(('[sf]', 'ara'))
        for _, a in cikti[4:]:
            tmp[a] = dosya(k, a) + '.tmp'
    harf = '[a][b][c][d][e][f]'[:3 * len(parca)]
    cmd = [FFMPEG, '-v', 'error', '-y', '-i', src, '-filter_complex',
           f'[0:v]fps={FPS},scale=1280:720,format=yuv420p,split={len(parca)}{harf};' + ';'.join(parca)]
    for et, a in cikti:
        cmd += ['-map', et, '-f', 'rawvideo', tmp[a]]
    cmd += ['-map', '0:a:0', '-ac', '1', '-ar', '8000', '-f', 's16le', tmp['ses']]
    subprocess.run(cmd, check=True)
    for a, p in tmp.items():
        if a == 'ara':
            continue
        os.replace(p, dosya(k, a))
    try:
        if oto is None or not _oto_kullan(k, src, oto, tmp.get('ara'), ara):
            profil_sec(k, src)
    except Exception as e:                       # profil seçilemezse eski davranış (skorbord())
        print('skorbord profili seçilemedi:', str(e)[-200:])
    finally:
        if tmp.get('ara') and os.path.exists(tmp['ara']):
            os.remove(tmp['ara'])
    return k


def _oto_kullan(k, src, p, ara_dosya, R_, log=print):
    """Önceden öğrenilmiş profil bu pencerede okuyor mu (saat ≥%20); okuyorsa skor kutusu
    yoksa aranır, profil 'oto' yazılır. -> bool"""
    from . import skorbord_oto as SO
    p.kaydet(os.path.join(k[0], k[1] + 'oto_profil.npz'))
    profil(k, 'oto')
    r = skorbord(k)
    if sum(1 for x in r if x and x.get('saat') is not None) < 0.2 * max(1, len(r)):
        log('skorbord: önceki profil bu pencerede okumuyor; yeniden aranıyor')
        for a in ('skor_oto', 'skor_oto_s'):
            if os.path.exists(dosya(k, a)):
                os.remove(dosya(k, a))
        return False
    if R_ is not None and ara_dosya:
        A = np.fromfile(ara_dosya, np.uint8)
        _skor_ara(k, src, p, A, R_, log)
        p.kaydet(os.path.join(k[0], k[1] + 'oto_profil.npz'))
    return True


def _skor_ara(k, src, p, A, R_, log=print):
    """Seyrek arama alanı karelerinden (A) skor kutuları; bulunursa profile eklenir
    (kayıtlıysa kayda da) ve skor bandı ('skor_oto_s') ayrı geçişte çıkarılır."""
    from . import skorbord_oto as SO
    hw = (R_[3] - R_[1]) * (R_[2] - R_[0])
    A = A[:A.size // hw * hw].reshape(-1, R_[3] - R_[1], R_[2] - R_[0])
    try:
        sk = SO.skor_bul(p, A, R_, log=log)
    except Exception as e:
        log('skor kutusu aranamadı:', str(e)[-200:])
        sk = None
    if not sk:
        return
    p.skor = sk
    if p.yol:
        p.kaydet(p.yol)                      # kayıtlı profile skor kutuları eklenir
    U = p.skor_birlesik()
    ts = dosya(k, 'skor_oto_s') + '.tmp'
    subprocess.run([FFMPEG, '-v', 'error', '-y', '-i', src, '-an', '-vf',
                    f'fps={FPS},scale=1280:720,format=gray,{_kes(U)}', '-f', 'rawvideo', ts], check=True)
    os.replace(ts, dosya(k, 'skor_oto_s'))


def profil_sec(k, src, log=print):
    """Bilinen profillerden biri (geniş kesitten) okuyorsa o; yoksa skorbord_oto saati
    bulur/öğrenir ve bandı tüm videodan keser ('skor_oto' + oto_profil.npz)."""
    fr = _raw(k, 'skor2', (R.GH2, R.GW2))
    orn = fr[::max(1, len(fr) // 300)]
    best, bn = None, -1
    for P in R.PROFILLER:
        p = P()
        n = sum(1 for f in orn if (p.oku(f) or {}).get('saat') is not None)
        if n > bn:
            best, bn = p, n
    if bn >= 0.2 * len(orn):
        return profil(k, best.ad)
    from . import skorbord_oto as SO
    p = SO.bul(src, log=log)
    if p is None:
        return profil(k, best.ad if best else 'yok')   # saat yok: eski davranış
    kes = _kes
    taban = f'scale=1280:720,format=gray'
    if p.skor is None and SO.sure(src) < SKOR_ARA_MIN:
        # kısa pencere (canlı): skor aranmaz (az gol olayı → yanlış kutu); yalnız saat bandı
        ta = dosya(k, 'skor_oto') + '.tmp'
        subprocess.run([FFMPEG, '-v', 'error', '-y', '-i', src, '-an', '-vf',
                        f'fps={FPS},{taban},{kes(p.rect)}', '-f', 'rawvideo', ta], check=True)
        os.replace(ta, dosya(k, 'skor_oto'))
    elif p.skor is None:
        # saat bandı (2 kare/sn) + skor arama alanı (seyrek) tek geçişte; skor kutuları aranır
        R_ = SO.arama_alani(p)
        ta, tb = dosya(k, 'skor_oto') + '.tmp', dosya(k, 'ara') + '.tmp'
        subprocess.run([FFMPEG, '-v', 'error', '-y', '-i', src, '-an', '-filter_complex',
                        f'[0:v]{taban},split=2[a][b];[a]fps={FPS},{kes(p.rect)}[sa];'
                        f'[b]fps={SO.ARA_FPS},{kes(R_)}[sb]',
                        '-map', '[sa]', '-f', 'rawvideo', ta, '-map', '[sb]', '-f', 'rawvideo', tb], check=True)
        os.replace(ta, dosya(k, 'skor_oto'))
        A = np.fromfile(tb, np.uint8)
        os.remove(tb)
        _skor_ara(k, src, p, A, R_, log)
    else:
        U = p.skor_birlesik()
        ta, ts = dosya(k, 'skor_oto') + '.tmp', dosya(k, 'skor_oto_s') + '.tmp'
        subprocess.run([FFMPEG, '-v', 'error', '-y', '-i', src, '-an', '-filter_complex',
                        f'[0:v]fps={FPS},{taban},split=2[a][b];[a]{kes(p.rect)}[sa];[b]{kes(U)}[sb]',
                        '-map', '[sa]', '-f', 'rawvideo', ta, '-map', '[sb]', '-f', 'rawvideo', ts], check=True)
        os.replace(ta, dosya(k, 'skor_oto'))
        os.replace(ts, dosya(k, 'skor_oto_s'))
    p.kaydet(os.path.join(k[0], k[1] + 'oto_profil.npz'))
    return profil(k, 'oto')


def _raw(k, ad, shape):
    a = np.fromfile(dosya(k, ad), np.uint8)
    n = a.size // int(np.prod(shape))
    return a[:n * int(np.prod(shape))].reshape((n,) + shape)


def skorbord(k):
    """-> liste[(t, okuma|None)] 2 kare/sn. Geniş kesit varsa skorbord profili
    videodan seçilir (en çok saat okunan); yoksa eski Champions okuyucusu."""
    ad = profil(k)
    if ad == 'oto' and os.path.exists(dosya(k, 'skor_oto')):
        from . import skorbord_oto as SO
        p = SO.OtoProfil.yukle(os.path.join(k[0], k[1] + 'oto_profil.npz'))
        x0, y0, x1, y1 = p.rect
        bantlar = _raw(k, 'skor_oto', (y1 - y0, x1 - x0))
        U = p.skor_birlesik()
        skorlar = _raw(k, 'skor_oto_s', (U[3] - U[1], U[2] - U[0])) \
            if U and os.path.exists(dosya(k, 'skor_oto_s')) else None
        return p.oku_hepsi(bantlar, skorlar)
    if ad and os.path.exists(dosya(k, 'skor2')):
        for P in R.PROFILLER:
            if P.ad == ad:
                p = P()
                return [p.oku(f) for f in _raw(k, 'skor2', (R.GH2, R.GW2))]
    if not os.path.exists(dosya(k, 'skor2')):
        fr = _raw(k, 'skor', (R.H, R.W))
        ok = R.Okuyucu()
        return [ok.oku(f) for f in fr]
    fr = _raw(k, 'skor2', (R.GH2, R.GW2))
    orn = fr[::max(1, len(fr) // 300)]
    best, bn = None, -1
    for P in R.PROFILLER:
        p = P()
        n = sum(1 for f in orn if (p.oku(f) or {}).get('saat') is not None)
        if n > bn:
            best, bn = p, n
    if best is None:
        return [None] * len(fr)
    profil(k, best.ad)
    return [best.oku(f) for f in fr]


def profil(k, ad=None):
    """Seçilen skorbord profilini klasöre yazar / okur."""
    p = dosya(k, 'profil')
    if ad is not None:
        try:
            open(p, 'w').write(ad)
        except OSError:
            pass
        return ad
    try:
        return open(p).read().strip()
    except OSError:
        return None


def mor_orani(k):
    """Özsoy tekrar geçişi: tam ekran mor/lacivert desen -> mor piksel oranı."""
    k = _raw(k, 'kucuk', (36, 64, 3))
    hsv = np.stack([cv2.cvtColor(f, cv2.COLOR_BGR2HSV) for f in k])
    h, s, v = hsv[..., 0], hsv[..., 1], hsv[..., 2]
    mor = (h >= 125) & (h <= 165) & (s >= 90) & (v >= 50)
    return mor.mean((1, 2)), k


def sari_orani(k):
    """Sağ alt köşedeki sarı GOAL! yazısı."""
    k = _raw(k, 'kose', (35, 70, 3))
    hsv = np.stack([cv2.cvtColor(f, cv2.COLOR_BGR2HSV) for f in k])
    h, s, v = hsv[..., 0], hsv[..., 1], hsv[..., 2]
    return ((h >= 18) & (h <= 35) & (s >= 150) & (v >= 170)).mean((1, 2))


def gecisler(mor, esik=0.30):
    """Mor geçiş karelerini olaylara toplar -> [saniye] (geçişin ortası)."""
    idx = np.where(mor > esik)[0]
    out, run = [], []
    for i in idx:
        if run and i - run[-1] > 2:
            out.append(np.mean(run) / FPS); run = []
        run.append(i)
    if run:
        out.append(np.mean(run) / FPS)
    return out


def tekrarlar(gec, en_uzun=60):
    """Ardışık iki geçiş arası (≤ en_uzun sn) = tekrar bölümü -> [(bas, son)]."""
    out, i = [], 0
    while i < len(gec) - 1:
        if gec[i + 1] - gec[i] <= en_uzun:
            out.append((gec[i], gec[i + 1])); i += 2
        else:
            i += 1
    return out


def ses_rms(k, pencere=0.5):
    a = np.fromfile(dosya(k, 'ses'), np.int16).astype(np.float32)
    n = int(8000 * pencere)
    m = a.size // n
    return np.sqrt((a[:m * n].reshape(m, n) ** 2).mean(1))   # 2 değer/sn


def tekrar_yazisi(src, bas, son, fps=1.0):
    """Yedek kontrol: [bas, son] aralığında ekranda 'TEKRAR'/'REPLAY' yazısı olan
    saniyeler. Yayıncı yazıyı eklediğinde çalışır; şimdilik boş döner.
    Apple Vision OCR (tools/goal_clips/local_vision.py)."""
    import sys, tempfile, subprocess
    sys.path.insert(0, os.path.dirname(D))
    import local_vision as lv
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(['/opt/homebrew/bin/ffmpeg', '-v', 'error', '-ss', str(bas), '-t', str(son - bas),
                        '-i', src, '-vf', f'fps={fps}', os.path.join(tmp, '%04d.png')], check=False)
        ps = sorted(os.path.join(tmp, f) for f in os.listdir(tmp))
        m = lv.ocr_images(ps, fast=True) if ps else {}
        return [bas + i / fps for i, p in enumerate(ps) if lv.has_replay_graphic(m.get(p, []))]


def cerceveli(k, esik=0.6, en_kisa=2.0):
    """Mavi çerçeveli çoklu açı tekrar ekranı: kenarlar mavi -> [(bas, son)]."""
    k = _raw(k, 'kucuk', (36, 64, 3))
    m = np.zeros((36, 64), bool)
    m[:2, :] = m[-2:, :] = True
    m[:, :2] = m[:, -2:] = True
    fr = []
    for f in k:
        h = cv2.cvtColor(f, cv2.COLOR_BGR2HSV)[m]
        fr.append(((h[:, 0] >= 100) & (h[:, 0] <= 125) & (h[:, 1] >= 120) & (h[:, 2] >= 60)).mean())
    idx = np.where(np.array(fr) > esik)[0]
    segs, run = [], []
    for i in idx:
        if run and i - run[-1] > 4:
            segs.append((run[0] / FPS, run[-1] / FPS)); run = []
        run.append(i)
    if run:
        segs.append((run[0] / FPS, run[-1] / FPS))
    return [(a, b) for a, b in segs if b - a >= en_kisa]
