"""Bilinmeyen skorbord: maç saatini kendisi bulur, rakamları saatin akışından öğrenir
(2026-12-24; kullanıcı: her yeni yayıncı için elle ayar olmasın).

1. Bul: ekranda rakamı tam saniyede bir değişen tek yer maç saatinin birler hanesidir.
   2 kare/sn'de bu pikseller hep aynı tekil/çift kare çiftinde değişir, canlı görüntü
   ise her iki çiftte de değişir. Tüm kare (1280x720) taranır: sağ/sol/üst/alt fark etmez.
2. Öğren: birler hanesinin glifleri kümelenir; onlar hanesinin değiştiği saniyede birler
   = 0, sonrası geçen süreyle etiketlenir. Dakika/onlar haneleri aynı yazı tipi.
3. Doğrula: öğrenilen şablonla saat saniyede bir artıyor mu (≥%80).
4. Skor (2026-12-24): skor rakamları maç boyunca sabittir, yalnız golde değişir. Saatin
   çevresinde (arama alanı) maç boyunca 1-12 kez değişen, aksi halde sabit bölgeler skor
   kutusudur (takım adı hiç değişmez, arkadaki görüntü sürekli değişir). Rakam tanınmaz:
   bir tarafın görüntüsü kalıcı olarak değişince o tarafın sayacı artar (model yalnız
   "hangi taraf, ne zaman arttı" bilgisini kullanır). Golü olmayan tarafın kutusu, bulunan
   kutunun aynı satır/sütundaki eş boyutlu sabit rakam görüntüsünden çıkarılır.
Öğrenilen profil (saat + bulunduysa skor kutuları) kaydedilir ve sonraki maçlarda önce o
denenir (yeniden öğrenmez).
"""
import glob
import hashlib
import os
import subprocess

import numpy as np
import cv2

from . import rakam as R

FFMPEG = '/opt/homebrew/bin/ffmpeg'
FFPROBE = '/opt/homebrew/bin/ffprobe'
KAYIT = os.path.expanduser('~/Library/Application Support/LigMasasi/skorbord_profilleri')
FPS = 2
PENCERE = 60            # öğrenme penceresi (sn)
ARA_FPS = 0.2           # skor arama kesiti (kare/sn): skor dakikalarca sabit kalır
SKOR_PIKSEL = 40        # piksel farklı sayılır (gri düzey)
SKOR_FARK = 0.06        # iki skor görüntüsü farklı: piksellerin ≥%6'sı değişmiş
SKOR_KALICI = 6         # yeni skor görüntüsü en az 6 okuma (3 sn ekranda) sürmeli


def _d2(a, b):
    return float(((a - b) ** 2).sum())


def sure(src):
    try:
        return float(subprocess.run([FFPROBE, '-v', 'error', '-show_entries', 'format=duration', '-of',
                                     'csv=p=0', src], capture_output=True, text=True).stdout.strip())
    except ValueError:
        return 0.0


def kareler(src, bas, sn):
    out = subprocess.run([FFMPEG, '-v', 'error', '-ss', f'{bas:.2f}', '-i', src, '-t', str(sn), '-an', '-vf',
                          f'fps={FPS},scale=1280:720,format=gray', '-f', 'rawvideo', '-'],
                         capture_output=True, check=True).stdout
    n = len(out) // (1280 * 720)
    return np.frombuffer(out[:n * 1280 * 720], np.uint8).reshape(n, 720, 1280)


def saniye_adaylari(F):
    """Birler hanesi adayları: [(piksel, x, y, w, h)] büyükten küçüğe."""
    if len(F) < 20:
        return []
    d = np.abs(np.diff(F.astype(np.int16), axis=0)) > 30
    ev, od = d[0::2].sum(0), d[1::2].sum(0)
    n2 = len(d) // 2
    hi, lo = np.maximum(ev, od), np.minimum(ev, od)
    cand = ((hi >= 0.25 * n2) & (lo <= 0.05 * n2 + 1)).astype(np.uint8)
    cand = cv2.morphologyEx(cand, cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8))
    n, _, st, _ = cv2.connectedComponentsWithStats(cand)
    out = []
    for i in range(1, n):
        x, y, w, h, a = (int(v) for v in st[i])
        if 6 <= h <= 48 and 3 <= w <= 36 and a >= 12 and 0.8 <= h / w <= 4.5:
            out.append((a, x, y, w, h))
    return sorted(out, reverse=True)[:3]


def _kutular(im, h):
    lo, hi = np.percentile(im, 3), np.percentile(im, 90)
    if hi - lo < 50:
        return []
    k = im < (lo + hi) / 2
    col = k.sum(0)
    out, i = [], 0
    while i < len(col):
        if col[i]:
            j = i
            while j < len(col) and col[j]:
                j += 1
            rows = np.where(k[:, i:j].any(1))[0]
            if len(rows):
                hh = rows[-1] - rows[0] + 1
                # rakam: boyu birler hanesine yakın, satırları kesintisiz (iki nokta elenir), dar
                if 0.65 * h <= hh <= 1.35 * h and len(rows) >= 0.85 * hh and j - i <= 1.3 * h:
                    out.append((i, j, int(rows[0]), int(rows[-1]) + 1))
            i = j
        else:
            i += 1
    return out


class OtoProfil:
    ad = 'oto'

    def __init__(self, rect, h, ux, ters, X, y, esik, skor=None):
        self.rect, self.h, self.ux, self.ters = tuple(int(v) for v in rect), int(h), int(ux), bool(ters)
        self.X, self.y, self.esik = np.asarray(X, np.float32).reshape(len(X), -1), np.asarray(y), float(esik)
        # skor kutuları (mutlak x0,y0,x1,y1): [ev, dep]; taraf bulunamadıysa None
        self.skor = [tuple(int(v) for v in r) if r is not None and len(r) else None for r in skor] if skor else None
        self.yol = None

    @classmethod
    def yukle(cls, yol):
        z = np.load(yol)
        skor = None
        if 'skor' in z.files and z['skor'].size:
            skor = [None if (r < 0).any() else r for r in z['skor']]
        p = cls(z['rect'], z['h'], z['ux'], z['ters'], z['X'], z['y'], z['esik'], skor)
        p.yol = yol
        return p

    def kaydet(self, yol):
        sk = np.array([r if r is not None else (-1, -1, -1, -1) for r in self.skor]) if self.skor else np.zeros((0, 4))
        np.savez(yol, rect=np.array(self.rect), h=self.h, ux=self.ux, ters=self.ters,
                 X=self.X, y=self.y, esik=self.esik, skor=sk)

    def skor_birlesik(self):
        """Skor kutularını kapsayan dikdörtgen (mutlak) ya da None."""
        rs = [r for r in (self.skor or []) if r is not None]
        if not rs:
            return None
        return (min(r[0] for r in rs), min(r[1] for r in rs), max(r[2] for r in rs), max(r[3] for r in rs))

    def oku_hepsi(self, bantlar, skorlar=None):
        """Tüm video (2 kare/sn): saat + skor sayaçları. skorlar: skor_birlesik() kesitleri."""
        out = [self.oku(b) for b in bantlar]
        U = self.skor_birlesik()
        if not U or skorlar is None:
            return out
        n = min(len(out), len(skorlar))
        fark = lambda a, b: float((np.abs(a - b) > SKOR_PIKSEL).mean())   # değişen piksel oranı
        olay = {0: [], 1: []}                         # taraf -> [yeni skorun ilk göründüğü kare]
        for taraf, r in enumerate(self.skor):
            if r is None:
                continue
            x0, y0, x1, y1 = (r[0] - U[0], r[1] - U[1], r[2] - U[0], r[3] - U[1])
            ref, gecmis, aday, aday_n, son = None, [], None, 0, []
            for i in range(n):
                if out[i] is None:                    # skorbord ekranda değil
                    continue
                im = skorlar[i][y0:y1, x0:x1].astype(np.float32)
                if ref is None:
                    ref = im
                    gecmis.append(im)
                    continue
                if fark(im, ref) < SKOR_FARK:
                    aday, aday_n = None, 0
                    continue
                son.append((i, im))                   # ref'ten farklı okumalar (geri tarih için)
                if aday is not None and fark(im, aday) < SKOR_FARK:
                    aday_n += 1
                else:
                    aday, aday_n = im, 1
                if aday_n >= SKOR_KALICI:
                    # daha önce görülmüş görüntüye dönüş (animasyon sonrası) sayılmaz
                    if all(fark(aday, h_) >= SKOR_FARK for h_ in gecmis):
                        # yeni skor devre arası/tekrar öncesi kısa süre görünmüş olabilir: ilk görüldüğü an
                        ilk = next(j for j, x in son if fark(x, aday) < SKOR_FARK)
                        olay[taraf].append(ilk)
                    gecmis.append(aday)
                    ref, aday, aday_n, son = aday, None, 0, []
        # iki taraf aynı anda (±2 sn) değiştiyse gol değil (skorbord biçimi/animasyon)
        if self.skor[0] != self.skor[1]:
            a, b = olay[0], olay[1]
            olay = {0: [i for i in a if not any(abs(i - j) <= 4 for j in b)],
                    1: [j for j in b if not any(abs(i - j) <= 4 for i in a)]}
        for i in range(n):
            if out[i] is not None:
                out[i]['ev'] = sum(1 for j in olay[0] if j <= i)
                out[i]['dep'] = sum(1 for j in olay[1] if j <= i)
        return out

    def kes(self, f):
        """Tam kareden (720x1280) bant."""
        x0, y0, x1, y1 = self.rect
        return f[y0:y1, x0:x1]

    def glifler(self, b):
        im = 255 - b if self.ters else b
        ks = _kutular(im, self.h)
        u = [k for k in ks if k[0] <= self.ux + 3 and k[1] >= self.ux]
        if not u:
            return None
        i = ks.index(u[-1])
        if i < 2:
            return None
        sol = ks[:i + 1][::-1]
        gl = [sol[0], sol[1]]
        if sol[0][0] - sol[1][1] > 0.8 * self.h:
            return None
        prev = sol[1]
        for k in sol[2:]:
            if prev[0] - k[1] > (1.6 if len(gl) == 2 else 0.8) * self.h:   # iki nokta boşluğu geniş
                break
            gl.append(k)
            prev = k
            if len(gl) == 5:
                break
        if len(gl) < 3:
            return None
        return [R.normalle(im, k) for k in gl[::-1]]

    def oku(self, b):
        """b: bant görüntüsü -> {'saat': sn, 'ev': None, 'dep': None} ya da None."""
        gs = self.glifler(b)
        if gs is None:
            return None
        G = np.array(gs).reshape(len(gs), -1)
        d = ((G[:, None, :] - self.X[None, :, :]) ** 2).sum(2)
        j = d.argmin(1)
        if d[np.arange(len(gs)), j].max() > self.esik:
            return None
        ds = [int(self.y[v]) for v in j]
        if ds[-2] > 5:
            return None
        mm = int(''.join(map(str, ds[:-2])))
        return {'saat': mm * 60 + ds[-2] * 10 + ds[-1], 'ev': None, 'dep': None}


def ogren(G):
    """G: kare başına glif listesi ya da None. -> ((X, y), bilgi) ya da (None, neden)."""
    idx = [i for i, g in enumerate(G) if g]
    if len(idx) < 30:
        return None, 'az kare'
    U = [G[i][-1] for i in idx]
    mer, uye = [], []
    for j, u in enumerate(U):
        ds = [_d2(u, m / len(uye[c])) for c, m in enumerate(mer)]
        c = int(np.argmin(ds)) if ds else -1
        if c >= 0 and ds[c] < 4.0:
            mer[c] = mer[c] + u
            uye[c].append(j)
        else:
            mer.append(u.copy())
            uye.append([j])
    kid = {j: c for c in range(len(mer)) if len(uye[c]) >= 2 for j in uye[c]}
    # Koşu: aynı birler glifinin ardışık temiz kareleri. Yumuşak geçişli saatlerde (Champions)
    # ara kare tek kalan küme olarak atılır; onlar değişimi ara karede görülse de sıradaki
    # temiz koşuya yazılır (koşu başları aynı evrede: saniye farkı tam sayı).
    kos, last, lastT, bekleyen = [], None, None, False
    for j, i in enumerate(idx):
        t = G[i][-2]
        if lastT is not None and _d2(t, lastT) > 12.0:
            bekleyen = True
        lastT = t
        c = kid.get(j)
        if c is None:
            continue
        if c != last:
            kos.append((i, c, bekleyen))
            last, bekleyen = c, False
    # Etiket süreye değil SIRAYA göre (saat video süresiyle tam aynı akmayabilir: Champions
    # zaman zaman saniye atlıyor): birler kümeleri 10'luk bir döngü izler (en sık ardıl);
    # '0' onlar hanesinin değiştiği koşunun kümesidir.
    from collections import Counter
    ardil = {}
    for (_, a, _), (_, b, _) in zip(kos, kos[1:]):
        if a != b:
            ardil.setdefault(a, Counter())[b] += 1
    sifir = Counter(c for _, c, r in kos if r)
    if not sifir:
        return None, 'onlar değişimi yok'
    z = sifir.most_common(1)[0][0]
    etiket, c = {}, z
    for d in range(10):
        if c in etiket or c not in ardil and d < 9:
            break
        etiket[c] = d
        if d < 9:
            c = ardil[c].most_common(1)[0][0]
    X, y = [], []
    if len(etiket) == 10 and z in ardil and ardil[c].most_common(1)[0][0] == z:   # döngü kapanıyor
        for c, d in etiket.items():
            X.append(mer[c] / len(uye[c]))
            y.append(d)
    if sorted(set(y)) != list(range(10)):
        return None, f'eksik rakam {sorted(set(y))}'
    return (np.array(X, np.float32), np.array(y)), f'{len(y)} şablon'


def dogrula(p, bantlar):
    """Okunan saat saniyede bir artıyor mu: (okunan oranı, tutarlı oran)."""
    r = [p.oku(b) for b in bantlar]
    ok = [(i, x['saat']) for i, x in enumerate(r) if x]
    if len(ok) < 10:
        return len(ok) / max(1, len(r)), 0.0
    iyi = sum(1 for (i, a), (j, b) in zip(ok, ok[1:]) if abs((b - a) - (j - i) / FPS) <= 1.0)
    return len(ok) / len(r), iyi / (len(ok) - 1)


def kayitli():
    out = []
    for f in sorted(glob.glob(os.path.join(KAYIT, '*.npz'))):
        try:
            out.append(OtoProfil.yukle(f))
        except Exception:
            pass
    return out


def bul(src, log=print):
    """Videodan skorbord profili: önce kayıtlılar, yoksa öğrenir ve kaydeder. -> OtoProfil | None."""
    toplam = sure(src)
    if toplam < 40:
        return None
    noktalar = sorted({max(0.0, min(toplam - PENCERE, toplam * f)) for f in (0.2, 0.45, 0.7, 0.05, 0.9)})
    eski = kayitli()
    for bas in noktalar:
        F = kareler(src, bas, PENCERE)
        if len(F) < 40:
            continue
        for p in eski:
            okunan, tutarli = dogrula(p, [p.kes(f) for f in F])
            if okunan >= 0.3 and tutarli >= 0.8:
                log(f'skorbord: kayıtlı profil ({okunan:.0%} okundu)')
                return p
        for _, x, y, w, h in saniye_adaylari(F):
            x0, x1 = max(0, x - int(6.5 * w)), min(1280, x + w + 4)
            y0, y1 = max(0, y - 3), min(720, y + h + 3)
            B = F[:, y0:y1, x0:x1]
            u = B[:, :, x - x0:x - x0 + w]
            ters = bool((u > np.median(u)).mean() < 0.5 and np.median(u) < 128)
            tmp = OtoProfil((x0, y0, x1, y1), h, x - x0, ters, np.zeros((1, R.GH * R.GW)), [0], 1e9)
            sonuc, bilgi = ogren([tmp.glifler(b) for b in B])
            if sonuc is None:
                continue
            X, yy = sonuc
            G = [g for g in (tmp.glifler(b) for b in B) if g]
            Xf = X.reshape(len(X), -1)
            dd = [min(_d2(gg.reshape(-1), t) for t in Xf) for g in G for gg in g]
            esik = max(8.0, 3.0 * float(np.percentile(dd, 95)))
            p = OtoProfil((x0, y0, x1, y1), h, x - x0, ters, X, yy, esik)
            okunan, tutarli = dogrula(p, list(B))
            if okunan >= 0.3 and tutarli >= 0.8:
                os.makedirs(KAYIT, exist_ok=True)
                ad = f'oto_{x0}_{y0}_{h}_' + hashlib.md5(X.tobytes()).hexdigest()[:6]
                p.kaydet(os.path.join(KAYIT, ad + '.npz'))
                p.yol = os.path.join(KAYIT, ad + '.npz')
                log(f'skorbord: yeni profil öğrenildi {ad} ({bilgi}, okunan {okunan:.0%}, tutarlı {tutarli:.0%})')
                return p
    log('skorbord: saat bulunamadı')
    return None


def arama_alani(p):
    """Skorun aranacağı alan (mutlak): saatin satırı çevresi, iki yana ~520 px."""
    x0, y0, x1, y1 = p.rect
    h = p.h
    return (max(0, x0 - 520), max(0, y0 - int(3 * h)), min(1280, x1 + 520), min(720, y1 + int(4 * h)))


def skor_bul(p, A, R_, log=print):
    """A: arama alanı kareleri (ARA_FPS), R_: alanın mutlak dikdörtgeni.
    -> [ev_kutusu, dep_kutusu] (mutlak; bulunamayan taraf None) ya da None."""
    rx0, ry0, rx1, ry1 = R_
    cx0, cy0, cx1, cy1 = p.rect
    V = [i for i in range(len(A)) if p.oku(A[i][cy0 - ry0:cy1 - ry0, cx0 - rx0:cx1 - rx0]) is not None]
    if len(V) < 20:
        log('skor: skorbord az görünüyor')
        return None
    B = A[V].astype(np.int16)
    D = np.abs(np.diff(B, axis=0)) > 35
    C = D.sum(0)
    S = C <= 12                                       # sabit (skorbord) pikseller
    S[max(0, cy0 - ry0 - 2):cy1 - ry0 + 2, max(0, cx0 - rx0 - p.h):cx1 - rx0 + 2] = False   # saat hariç
    # Skorbordun tamamının değiştiği anlar (giriş/çıkış animasyonu) atılır; kalan yerel
    # değişimler skor güncellemesidir (Dinamo-GOP 23.12: 7 golün 7'si).
    oran_g = np.array([d[S].mean() for d in D]) if S.any() else np.zeros(len(D))
    yerel = oran_g <= 0.05
    C2 = D[yerel].sum(0) * S
    D = D[yerel]
    maske = ((C2 >= 1) & (C2 <= 12)).astype(np.uint8)
    maske = cv2.morphologyEx(maske, cv2.MORPH_OPEN, np.ones((2, 2), np.uint8))
    k = max(2, p.h // 3)
    maske = cv2.dilate(maske, np.ones((k, k), np.uint8))
    n, lab, st, _ = cv2.connectedComponentsWithStats(maske)
    h = p.h
    aday = []
    for i in range(1, n):
        x, y, w, hh, a = (int(v) for v in st[i])
        if not (0.6 * h <= hh <= 3.2 * h and 0.3 * h <= w <= 4 * h):
            continue
        piks = lab == i
        # değişim anları: bileşenin piksellerinin çoğu aynı anda değişiyor (golde skor güncellenir)
        oran = D[:, piks].mean(1)
        olay = int((oran > 0.25).sum())
        if 1 <= olay <= 12:
            aday.append((olay, x + rx0, y + ry0, w, hh))
    if not aday:
        log('skor: değişen sabit bölge yok (golsüz maç ya da skor bulunamadı)')
        return None
    aday.sort(key=lambda t: -t[0])
    secilen = aday[:2]
    M = np.median(B, axis=0).astype(np.uint8)        # sabit skorbord görüntüsü
    if len(secilen) == 1:
        # eş: aynı satırda/sütunda, aynı boyda, değişmeyen rakam benzeri görüntü (golü olmayan taraf)
        _, x, y, w, hh = secilen[0]
        ref = M[y - ry0:y - ry0 + hh, x - rx0:x - rx0 + w].astype(np.float32)
        best = None
        for dx, dy in [(s_, 0) for s_ in range(-6 * h, 6 * h + 1)] + [(0, s_) for s_ in range(-3 * h, 3 * h + 1)]:
            if abs(dx) < w + 2 and abs(dy) < hh + 1:
                continue
            xx, yy = x + dx - rx0, y + dy - ry0
            if xx < 0 or yy < 0 or xx + w > M.shape[1] or yy + hh > M.shape[0]:
                continue
            im = M[yy:yy + hh, xx:xx + w].astype(np.float32)
            if (C[yy:yy + hh, xx:xx + w] > 12).mean() > 0.2:   # arkadaki canlı görüntü
                continue
            # rakam benzeri: aynı karşıtlık düzeyi (zemin/rakam), farklı içerik olabilir
            fark = abs(float(im.std()) - float(ref.std())) + 0.3 * abs(float(im.mean()) - float(ref.mean()))
            ceza = fark + 0.15 * (abs(dx) + abs(dy))
            if best is None or ceza < best[0]:
                best = (ceza, x + dx, y + dy)
        if best is not None and best[0] < 25:
            secilen.append((0, best[1], best[2], w, hh))
    kutular = []
    for _, x, y, w, hh in secilen:
        pad = max(2, int(0.5 * h))                    # iki haneli skor için genişlik payı
        kutular.append((max(0, x - pad), max(0, y - 2), min(1280, x + w + pad), min(720, y + hh + 2)))
    if len(kutular) == 2:
        a, b = kutular
        ayni_satir = abs(a[1] - b[1]) < h
        if (ayni_satir and a[0] > b[0]) or (not ayni_satir and a[1] > b[1]):
            kutular = [b, a]                          # ev: solda (ya da üstte)
    else:
        # tek kutu (eşi bulunamadı): taraf bilinmez, değişim iki tarafa da yazılır
        kutular = [kutular[0], kutular[0]]
    log(f'skor: kutular {kutular} (aday {len(aday)})')
    return kutular
