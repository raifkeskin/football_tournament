"""GOL BULMA MODELİ: girilen gollerin video saniyesini bulur (0 TL, Gemini yok).

Girdi: girilen gol (dakika, takım tarafı) + sinyaller.
  1) Dakika penceresi: skorbord saati (m-2)*60 .. (m+1)*60 -> video zamanı
  2) Skor değişimi: o tarafın skoru artınca (golden 10-90 sn sonra)
  3) Tekrar bölümleri (mor geçiş arası) aramadan çıkarılır; TEKRAR yazısı gelince o da
  4) Ses: arama aralığında en güçlü sürekli yükselme -> gol ≈ yükselme başı
  5) İlk tekrar geçişi golden 8-40 sn sonra gelir (ek kanıt)
"""
import numpy as np
import cv2
from . import sinyal as S

FPS = S.FPS


class Mac:
    def __init__(self, k):
        self.vid = k          # (sinyal klasörü, önek)
        self.ok = S.skorbord(k)
        self.mor, _ = S.mor_orani(k)
        self.sari = S.sari_orani(k)
        self.gec = S.gecisler(self.mor)
        self.tek = [(x, y) for x, y in zip(self.gec, self.gec[1:]) if y - x <= 90]  # aday (çoklu açılı uzun tekrarlar dahil)

        self.rms = S.ses_rms(k)
        n = min(len(self.ok), len(self.rms))
        self.ok, self.rms = self.ok[:n], self.rms[:n]
        self.eslesme = self._tekrar_eslesme()
        self.tek = [(e[0], e[1]) for e in self.eslesme]       # doğrulanmış tekrarlar
        self.cerceve = S.cerceveli(k)                        # çoklu açı tekrar ekranı
        self.canli = self._canli_saat()
        self.degisim = self._skor_degisim()
        self.sc_kalan = {}

    def tekrarda(self, t, pay=1.0):
        return any(a - pay <= t <= b + pay for a, b in self.tek) or \
            any(a - pay <= t <= b + pay for a, b in getattr(self, 'cerceve', ()))

    def _canli_saat(self):
        """Tekrar dışındaki okumalar: (video_sn, saat_sn)."""
        out = []
        for i, r in enumerate(self.ok):
            t = i / FPS
            if r and not self.tekrarda(t):
                out.append((t, r['saat']))
        a = np.array(out, np.float32).reshape(-1, 2)
        if not len(a):
            return a                                   # saat hiç okunmadı (skorbord yok/tanınmadı)
        # saat geri giden (tekrar sızıntısı) okumaları at: kayan medyan ofset
        off = a[:, 0] - a[:, 1]
        keep = np.ones(len(a), bool)
        for i in range(len(a)):
            lo, hi = max(0, i - 15), min(len(a), i + 16)
            keep[i] = abs(off[i] - np.median(off[lo:hi])) <= 3
        return a[keep]

    def _tekrar_eslesme(self):
        """Her tekrarı canlı görüntüyle eşleştirir: tekrar hangi canlı anı gösteriyor?
        -> [(tekrar_bas, tekrar_son, canli_bas, canli_son, oran)]"""
        _, k = S.mor_orani(self.vid)
        g = np.stack([cv2.cvtColor(f, cv2.COLOR_BGR2GRAY) for f in k]).astype(np.float32).reshape(len(k), -1)
        g -= g.mean(1, keepdims=True)
        g /= np.linalg.norm(g, axis=1, keepdims=True) + 1e-6
        # Canlı aday yalnız tekrar DIŞI kareler: tekrar başka bir tekrarla eşleşirse
        # (aynı golün 2./3. tekrarı) "canlı an" diye tekrar görüntüsü seçiliyordu (Bosphorus 23.12).
        # Maske: yalnız doğrulanmış (eşleşmiş) tekrarlar, zaman sırasıyla eklenir.
        tk = np.zeros(len(g), bool)
        out = []
        for a, b in self.tek:
            idx = range(int((a + 1) * FPS), int((b - 0.5) * FPS))
            lo, hi = max(0, int((a - 120) * FPS)), int((a - 0.5) * FPS)
            if hi <= lo or not len(idx):
                continue
            m, fi = [], []
            for i in idx:
                sim = g[lo:hi] @ g[i]
                sim[tk[lo:hi]] = -1
                j = int(sim.argmax())
                if sim[j] > 0.8:
                    m.append((lo + j) / FPS); fi.append(i)
            if len(m) < 3:
                continue
            m, fi = np.array(m), np.array(fi)
            med = np.median(m)
            keep = np.abs(m - med) <= 15
            m, fi = m[keep], fi[keep]
            if len(m) / len(idx) < 0.4:
                # uzun tekrar: yalnız bir bölümü tam ekran (kalanı çoklu açı / yakın plan).
                # En uzun ardışık eşleşme bloğu >= 4 sn ve düzgün ileri akıyorsa kabul.
                br = np.split(np.arange(len(fi)), np.where(np.diff(fi) > 2)[0] + 1)
                blk = max(br, key=len)
                if len(blk) < 4 * FPS or np.corrcoef(fi[blk], m[blk])[0, 1] < 0.8:
                    continue
                m, fi = m[blk], fi[blk]
            # tekrar zamanda ileri akar (geniş sabit planlar rastgele eşleşir)
            if len(m) >= 5 and np.corrcoef(fi, m)[0, 1] < 0.5:
                continue
            out.append((a, b, float(m.min()), float(m.max()), len(m) / len(idx)))
            # güçlü eşleşme (≥%50 kare, ≥3 sn canlı) = kesin tekrar; zayıf "tekrar"
            # iki geçiş arasındaki canlı oyun olabilir (YmMYz 14'), maskelenmez
            if len(m) / len(idx) >= 0.5 and m.max() - m.min() >= 3:
                tk[max(0, int((a - 0.5) * FPS)):int((b + 0.5) * FPS) + 1] = True
        return out

    def saatten_video(self, c):
        """Saat saniyesi -> video saniyesi (en yakın canlı okumaların ofseti)."""
        a = self.canli
        if not len(a):
            return None
        d = np.abs(a[:, 1] - c)
        idx = np.argsort(d)[:9]
        if d[idx[0]] > 600:
            return None
        return float(c + np.median(a[idx, 0] - a[idx, 1]))

    def _skor_degisim(self):
        """Kararlı skor değişimleri: [(t, eski, yeni)] (yeni skor 3 okuma üst üste)."""
        ch, cur = [], None
        o = self.ok
        for i in range(len(o) - 4):
            rs = [o[i + k] for k in (0, 2, 4)]
            if all(rs) and all(r.get('ev') is not None for r in rs) and len({(r['ev'], r['dep']) for r in rs}) == 1:
                s = (rs[0]['ev'], rs[0]['dep'])
                if cur is None:
                    cur = s
                elif s != cur and not self.tekrarda(i / FPS):
                    ch.append((i / FPS, cur, s)); cur = s
        return ch

    def bul_hepsi(self, goller):
        """Maçın tüm golleri birlikte: her tekrar tek gole; en düşük toplam ceza (açgözlü).
        goller: [{'dk','taraf'}] -> sonuç listesi aynı sırada."""
        sira = sorted(range(len(goller)), key=lambda i: goller[i]['dk'])
        bilgi = {}
        for i in sira:
            g = goller[i]
            a = self.saatten_video((g['dk'] - 2) * 60)
            b = self.saatten_video((g['dk'] + 1) * 60)
            mer = self.saatten_video((g['dk'] - 0.5) * 60)
            if a is None or b is None:
                bilgi[i] = None
                continue
            k = 0 if g['taraf'] == 'ev' else 1
            tsc = None
            for t, e, y in self.degisim:
                if y[k] > e[k] and a + 5 <= t <= b + 180 and self.sc_kalan.get(t, y[k] - e[k]) > 0:
                    tsc = t
                    self.sc_kalan[t] = self.sc_kalan.get(t, y[k] - e[k]) - 1
                    break
            bilgi[i] = (a, b, mer, tsc)
        ciftler = []
        for i, x in bilgi.items():
            if x is None:
                continue
            a, b, mer, tsc = x
            # Skor değişimi bulunduysa tekrar onun öncesine kadar aranır (girilen dakika
            # yayın saatinin 2-3 dk gerisinde kalabiliyor: Bosphorus 23.12; Champions
            # ölçümü değişmedi 39/41).
            hi = b + 30 if tsc is None else tsc - 5
            for j, e in enumerate(self.eslesme):
                if a - 30 <= e[3] <= hi and e[3] - e[2] <= 30:
                    c = 0.3 * abs(e[3] - mer)
                    # gol tekrarı golden kısa süre sonra gelir
                    c += 0.5 * max(0, (e[0] - e[3]) - 25)
                    if tsc is not None:
                        # skorbord çoğunlukla gol tekrarı biter bitmez yeni skorla döner
                        c += min(abs(tsc - e[1] - 2), 40 + 0.2 * abs((tsc - e[3]) - 35))
                    ciftler.append((c, i, j))
        ciftler.sort()
        sonuc, kul_g, kul_e = {}, set(), set()
        for c, i, j in ciftler:
            if i in kul_g or j in kul_e:
                continue
            e = self.eslesme[j]
            kul_g.add(i); kul_e.add(j)
            # tekrar canlı yayının hemen ardından başladıysa gösterilen bölüm sevinçle sürer:
            # son = kesme anı, gol değil -> gol ≈ gösterilen bölüm başı + 7 sn
            t = e[2] + 7 if (e[0] - e[3] <= 2 and e[3] - e[2] > 12) else e[3] - 2
            sonuc[i] = {'t': t, 'tsc': bilgi[i][3], 'kanit': 'tekrar', 'ceza': round(c),
                        'tekrar': (round(e[0]), round(e[1]))}
        # tekrarı olmayanlar: ses (bulunan gollerden uzak)
        for i in sira:
            if i in sonuc:
                continue
            if bilgi[i] is None:
                sonuc[i] = {'t': None, 'neden': 'saat yok'}
                continue
            kul = [r['t'] for r in sonuc.values() if r.get('t') is not None]
            sonuc[i] = self._ses_ile(*bilgi[i], kul)
        return [sonuc[i] for i in range(len(goller))]

    def _ses_ile(self, a, b, mer, tsc, kullanilan):
        lo, hi = a - 30, b + 30
        if tsc is not None:
            # skor değişimi varsa üst sınır ona göre (girilen dakika yayın saatinin gerisinde kalabiliyor)
            lo, hi = max(lo, tsc - 90), tsc - 8
        if hi - lo < 4:
            lo, hi = a, b
        r = self.rms
        sm = np.convolve(r, np.ones(4) / 4, mode='same')
        base = np.convolve(r, np.ones(120) / 120, mode='same') + 1
        skor = sm / base
        best, bt = -1, None
        for i in range(int(lo * FPS), min(len(r), int(hi * FPS))):
            t = i / FPS
            if self.tekrarda(t, 2) or any(abs(t - u) < 25 for u in kullanilan):
                continue
            if skor[i] > best:
                best, bt = skor[i], t
        if bt is None:
            return {'t': None, 'neden': 'aralık boş', 'tsc': tsc}
        i = int(bt * FPS)
        thr = base[i] + 0.5 * (sm[i] - base[i])
        j = i
        while j > i - 16 and sm[j - 1] > thr:
            j -= 1
        return {'t': j / FPS, 'tsc': tsc, 'kanit': 'ses'}
