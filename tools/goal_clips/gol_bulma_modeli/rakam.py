"""Adım 1: skorbord rakam okuyucu (Champions yapımcısı, 1280x720).

Kare kesiti: x 130..350, y 63..89 (220x26, gri). İçinde:
  skor ev   : x 3..29   (133..159)
  skor dep  : x 31..58  (161..188)
  saat      : x 167..213 (297..343)
Rakam koyu, zemin açık. Rakamlar sütun izdüşümüyle ayrılır, yüksekliğe göre
16 px'e ölçeklenip 14 px genişlikte ortalanır (oran korunur). Sınıflandırma:
etiketli şablonlara en yakın komşu (şablon.npz). DB/Gemini yok.
"""
import os
import numpy as np
import cv2

W, H = 220, 26
BOLGE = {'ev': (3, 30), 'dep': (31, 59), 'saat': (167, 214)}
SATIR = (3, 23)
GH, GW = 16, 14
D = os.path.dirname(os.path.abspath(__file__))


def kareler(vid):
    raw = np.fromfile(os.path.join(D, 'kare', vid + '.gray'), np.uint8)
    n = raw.size // (W * H)
    return raw[:n * W * H].reshape(n, H, W)


def gorunur(fr):
    """Skor kutusu ve saat kutusu beyaz zeminli mi (skorbord ekranda mı)."""
    r0, r1 = SATIR
    out = []
    for k in ('ev', 'dep', 'saat'):
        a, b = BOLGE[k]
        p = fr[r0:r1, a:b]
        out.append(np.percentile(p, 60) > 170)
    return all(out)


SAAT_YUVA = [(3, 12), (12, 22), (25, 35), (35, 45)]


def esik(img):
    lo, hi = np.percentile(img, 3), np.percentile(img, 90)
    return (lo + hi) / 2 if hi - lo > 60 else -1


def kutu(koyu, a, b):
    sub = koyu[:, a:b]
    cols = np.where(sub.any(0))[0]
    rows = np.where(sub.any(1))[0]
    if len(cols) == 0 or rows[-1] - rows[0] + 1 < 8:
        return None
    return (a + cols[0], a + cols[-1] + 1, rows[0], rows[-1] + 1)


def parcala(img, saat=False):
    """img: bölge (gri) -> rakam kutuları (x0, x1, y0, y1)."""
    e = esik(img)
    if e < 0:
        return []
    koyu = img < e
    if saat:
        out = []
        for a, b in SAAT_YUVA:
            k = kutu(koyu, a, b)
            if k is None:
                return []
            out.append(k)
        return out
    koyu[:, :2] = False
    koyu[:, -2:] = False
    col = koyu.sum(0)
    kutular, i, n = [], 0, len(col)
    while i < n:
        if col[i] > 0:
            j = i
            while j < n and col[j] > 0:
                j += 1
            if j - i >= 4:
                parts = [(i, j)]
                if j - i > 16:                      # bitişik iki rakam
                    m = i + 6 + int(np.argmin(col[i + 6:j - 6]))
                    parts = [(i, m), (m, j)]
                for a, b in parts:
                    k = kutu(koyu, a, b)
                    if k is not None and k[3] - k[2] >= 12:
                        kutular.append(k)
            i = j
        else:
            i += 1
    return kutular


def normalle(img, k):
    a, b, r0, r1 = k
    g = img[r0:r1, a:b].astype(np.float32)
    lo, hi = g.min(), np.percentile(img, 90)
    g = np.clip((hi - g) / max(1.0, hi - lo), 0, 1)
    h, w = g.shape
    nw = max(1, min(GW, round(w * GH / h)))
    g = cv2.resize(g, (nw, GH), interpolation=cv2.INTER_AREA)
    c = np.zeros((GH, GW), np.float32)
    x0 = (GW - nw) // 2
    c[:, x0:x0 + nw] = g
    return c


def glifler(fr, bolge):
    r0, r1 = SATIR
    a, b = BOLGE[bolge]
    img = fr[r0:r1, a:b]
    return [normalle(img, k) for k in parcala(img, bolge == 'saat')]


class Okuyucu:
    def __init__(self, yol=os.path.join(D, 'sablon.npz')):
        z = np.load(yol)
        self.X = z['X'].reshape(len(z['X']), -1)
        self.y = z['y']

    def rakam(self, g):
        d = ((self.X - g.reshape(1, -1)) ** 2).sum(1)
        i = int(d.argmin())
        return int(self.y[i]), float(d[i])

    def oku(self, fr, esik=6.0):
        """-> {'ev':int,'dep':int,'saat':saniye} ya da None (görünmüyor/emin değil)."""
        if not gorunur(fr):
            return None
        out = {}
        for k in ('ev', 'dep', 'saat'):
            gs = glifler(fr, k)
            if not gs:
                return None
            ds = []
            for g in gs:
                r, d = self.rakam(g)
                if d > esik or r < 0:          # -1 = çöp şablonu
                    return None
                ds.append(r)
            if k == 'saat':
                if len(ds) < 3:
                    return None
                mm, ss = ds[:-2], ds[-2:]
                s = ss[0] * 10 + ss[1]
                if s > 59:
                    return None
                out[k] = int(''.join(map(str, mm))) * 60 + s
            else:
                out[k] = int(''.join(map(str, ds)))
        return out


# --- skorbord profilleri (2026-12-23) ------------------------------------------
# Her yapımcının skorbordu farklı yerde/renkte. sinyal.hazirla geniş bir kesit
# ('skor2': 1280x720'de x 130..410, y 56..90) yazar; profiller bu kesitten kendi
# kutularını alır. Hangi profilin geçerli olduğu videodan otomatik seçilir
# (sinyal.skorbord): en çok okunabilen kare.
GX0, GY0, GW2, GH2 = 130, 56, 280, 34      # geniş kesit (mutlak 1280x720)


def _kes(f, x0, x1, y0, y1, ters=False):
    b = f[y0 - GY0:y1 - GY0, x0 - GX0:x1 - GX0]
    return 255 - b if ters else b


class ChampionsProfil:
    """Eski okuyucu: geniş kesitten Champions kutusunu (x130,y63,220x26) alır."""
    ad = 'champions'

    def __init__(self):
        self.ok = Okuyucu()

    def oku(self, f):
        return self.ok.oku(f[63 - GY0:63 - GY0 + H, 0:W])


class BosphorusProfil:
    """Master Bosphorus Legends (ozsoyproduksiyon) skorbordu: skor ortada altın
    kutuda koyu rakam (x 173..226, y 60..81); saat sağda koyu kutuda BEYAZ rakam
    (x 360..407, y 63..78; ters çevrilip okunur). Şablon: Dinamo Tonya-GOP Autur
    23.12 yayınından otomatik etiketli (saat doğrusal akış, skor gol sırası)."""
    ad = 'bosphorus'
    YUVA = [(3, 12), (12, 22), (25, 35), (35, 46)]
    SAAT_ESIK, SKOR_ESIK = 20.0, 25.0

    def __init__(self, yol=os.path.join(D, 'sablon_bosphorus.npz')):
        z = np.load(yol)
        self.saat = z['saat'].reshape(10, -1)
        sy = list(z['skor_y'])
        eks = [d for d in range(10) if d not in sy]          # skor fontunda görülmemiş rakam: saat şablonu
        self.skor = np.concatenate([z['skor'].reshape(len(sy), -1), self.saat[eks]])
        self.skor_y = np.array(sy + eks)

    @staticmethod
    def _sinif(T, Ty, gs):
        G = np.array(gs).reshape(len(gs), -1)
        d = ((G[:, None, :] - T[None, :, :]) ** 2).sum(2)
        i = d.argmin(1)
        return Ty[i], d[np.arange(len(gs)), i]

    def oku(self, f):
        s = _kes(f, 360, 407, 63, 78, True)
        if np.percentile(s, 60) <= 170:
            return None
        e = esik(s)
        if e < 0:
            return None
        koyu = s < e
        gs = []
        for a, b in self.YUVA:
            k = kutu(koyu, a, b)
            if k is None:
                return None
            gs.append(normalle(s, k))
        ds, dm = self._sinif(self.saat, np.arange(10), gs)
        if dm.max() > self.SAAT_ESIK or ds[2] > 5:
            return None
        out = {'saat': int((ds[0] * 10 + ds[1]) * 60 + ds[2] * 10 + ds[3]), 'ev': None, 'dep': None}
        sk = _kes(f, 173, 226, 60, 81)
        if np.percentile(sk, 60) > 150 and esik(sk) >= 0:
            ks = [k for k in parcala(sk) if k[1] - k[0] <= 16]
            if len(ks) >= 2:
                q, qd = self._sinif(self.skor, self.skor_y, [normalle(sk, k) for k in ks])
                if qd.max() <= self.SKOR_ESIK:
                    orta = (226 - 173) / 2
                    ev = ''.join(str(v) for v, k in zip(q, ks) if (k[0] + k[1]) / 2 < orta)
                    dep = ''.join(str(v) for v, k in zip(q, ks) if (k[0] + k[1]) / 2 >= orta)
                    if ev and dep:
                        out['ev'], out['dep'] = int(ev), int(dep)
        return out


PROFILLER = (ChampionsProfil, BosphorusProfil)
