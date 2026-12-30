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
SKOR_BOSLUK = 150.0   # eski skorun son okunuşuyla yenisi arasında bundan uzun boşluk: değişim anı belirsiz
SKORBORD_YOK = 120.0  # aday anından önceki son canlı saat okuması bundan eskiyse yayın kesik sayılır
                      # (tekrar + yakın çekimle ~100 sn skorbordsuz kalan gerçek gol var: YmMYz 14')
YARI_SICRAMA = 90.0   # ikinci yarı: saat ofsetindeki (video - saat) en az sıçrama
GIRIS_ONCE = 240.0    # girişe bağlı arama: gol girişten en çok bu kadar önce (sn)
GIRIS_SONRA = 60.0    # ... ya da yayın gecikmesiyle bu kadar sonra (video sn'si giriş saatinin önüne geçebilir)
GIRIS_CELISKI = 300.0 # dakika penceresi girişten bu kadar uzaksa dakika yayın saatine oturmuyor sayılır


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
        self.yari2 = self._ikinci_yari()
        self.belirsiz = set()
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
            # gol95 v5 (j): tekrar klibi art arda iki kez oynatılabiliyor (8. hafta Autur 47': aynı 12 sn
            # iki tur) -> eşleşen canlı an geri sıçrar, "ileri akar" sınaması düşürüyordu. Geri sıçramalarda
            # böl; her tur aynı canlı aralığı gösteriyorsa en uzun turu al.
            if len(m) >= 5 and len(m) / len(idx) >= 0.5 and b - a <= 45:
                sic = np.where(np.diff(m) < -3)[0] + 1
                if len(sic):
                    turlar = [t for t in np.split(np.arange(len(m)), sic) if len(t) >= 2 * FPS]
                    if len(turlar) >= 2:
                        en = max(turlar, key=len)
                        if np.corrcoef(fi[en], m[en])[0, 1] >= 0.8 and \
                                all(abs(np.median(m[t]) - np.median(m[en])) <= 8 for t in turlar):
                            m, fi = m[en], fi[en]
                            idx = range(int(fi.min()), int(fi.max()) + 1)
            if len(m) / len(idx) < 0.4:
                # uzun tekrar: yalnız bir bölümü tam ekran (kalanı çoklu açı / yakın plan).
                # En uzun ardışık eşleşme bloğu >= 4 sn ve düzgün ileri akıyorsa kabul.
                br = np.split(np.arange(len(fi)), np.where(np.diff(fi) > 2)[0] + 1)
                blk = max(br, key=len)
                if len(blk) < 4 * FPS or not (np.corrcoef(fi[blk], m[blk])[0, 1] >= 0.8):   # v6 (q): NaN = ret
                    continue
                m, fi = m[blk], fi[blk]
            # tekrar zamanda ileri akar (geniş sabit planlar rastgele eşleşir)
            # gol95 v6 (q): bütün kareler tek canlı kareye eşlenirse korelasyon NaN ve "NaN < 0.5" yanlış -> sahte
            # eşleşme geçiyordu (7. hafta Qg2 55' canlı: gerçek anı dilim dışında kalan 49' tekrarı dilimdeki 2848'e
            # eşlendi, yanlış kesin). Canlı aralık 0.5 sn'den kısa ya da akış sınaması geçmeyen eşleşme yok.
            if m.max() - m.min() < 0.5 or (len(m) >= 5 and not (np.corrcoef(fi, m)[0, 1] >= 0.5)):
                continue
            out.append((a, b, float(m.min()), float(m.max()), len(m) / len(idx)))
            # güçlü eşleşme (≥%50 kare, ≥3 sn canlı) = kesin tekrar; zayıf "tekrar"
            # iki geçiş arasındaki canlı oyun olabilir (YmMYz 14'), maskelenmez
            if len(m) / len(idx) >= 0.5 and m.max() - m.min() >= 3:
                tk[max(0, int((a - 0.5) * FPS)):int((b + 0.5) * FPS) + 1] = True
        return out

    def _ikinci_yari(self):
        """İkinci yarının başı: {'j': canli dizinindeki ilk 2. yarı okuması, 'v': video sn, 'saat': skorbordun
        2. yarıya başladığı saat sn} ya da None. Devre arasında saat ofseti (video - saat) sıçrar; skorbord
        2. yarıya devre süresinden değil kendi değerinden başlayabilir (2026-12-27 Aras-Yıldız: sezon 35 dk,
        skorbord 2. yarıya 30:00'dan başladı; uygulama 42' = 2. yarının 7. dk'sı -> eski eşleme 5-6 dk geç)."""
        a = self.canli
        n = len(a)
        if n < 60:
            return None
        off = a[:, 0] - a[:, 1]
        d = np.diff(off)
        # 2026-12-31 Boğaziçi-Kuzeyin Aslanları + GOP-Sivas: skorbord saati yer yer 6 dk yanlış okunuyor (30:03 -> 36:03
        # gibi, onlarca okumalık küme); kümenin dönüşü (+360) en büyük sıçrama sayılıp 2. yarı 40:00'ta (Boğaziçi) /
        # 20:00'de (GOP) sanılmıştı (Boğaziçi'nde gerçek devre sıçraması okumaların %20'sindeydi: skorbord 27. dk'ya
        # kadar yoktu). Sıçrama ancak KALICIYSA aday: sonraki 120 sn'nin medyan ofseti önceki 60 sn'ninkinden
        # YARI_SICRAMA kadar büyük olmalı ve önceki 600 sn'nin düzeyine DÖNÜŞ olmamalı (okuma hatası kümesi eski düzeye
        # döner, devre yeni düzeye çıkar; 6gCg'de saat devre sonunda 35:00'e itilmiş: yeni düzey eskiden 80 sn aşağıda).
        # Tüm okumalar aranır (eski: %20-80 dilimi), en büyük kalıcı sıçrama seçilir; 2. yarının başladığı saat de tek
        # okumadan değil sonraki okumaların medyan ofsetinden (ilk okuma 36:05 diye yanlış okunabiliyor).
        v = a[:, 0]
        en = None
        for j in np.nonzero(d >= YARI_SICRAMA)[0]:
            v1 = float(v[j + 1])
            once = off[(v >= float(v[j]) - 60) & (v <= float(v[j]))]
            uzun = off[(v >= float(v[j]) - 600) & (v <= float(v[j]))]
            sonra = off[(v >= v1) & (v <= v1 + 120)]
            if len(once) < 3 or len(sonra) < 5:
                continue
            kalici = float(np.median(sonra) - np.median(once))
            if kalici < YARI_SICRAMA or abs(float(np.median(sonra) - np.median(uzun))) <= 30:
                continue
            # 2. yarının saati: medyan ofsete uyan ilk okuma (ilk okuma yanlış okunmuş olabilir; skorbord başlama
            # öncesinde 30:00'da bekliyorsa ofsetten hesap 29:xx verir)
            ic = np.nonzero((v >= v1) & (v <= v1 + 120) & (np.abs(off - np.median(sonra)) <= 3))[0]
            if not len(ic):
                continue
            c1 = float(a[ic[0], 1])
            bas = (int(c1) // 300) * 300                  # 30:00 / 35:00 / 45:00 ... (5 dk katı)
            if bas < 15 * 60 or c1 - bas > 300:
                continue
            if en is None or kalici > en[0]:
                en = (kalici, int(j), v1, bas)
        if en is None:
            return None
        _, j, v1, bas = en
        return {'j': j + 1, 'v': v1, 'saat': float(bas)}

    def skorbord_yok(self, t, pay=SKORBORD_YOK):
        """t anından önceki son canlı saat okuması pay'dan eskiyse True (yayın kesik / skorbordsuz bölüm:
        Aras-Yıldız 12-27, 27:50'den devre sonuna sessiz "DEVRE ARASI" bantlı görüntü)."""
        a = self.canli
        if not len(a):
            return False
        i = int(np.searchsorted(a[:, 0], t, side='right'))
        return i == 0 or t - float(a[i - 1, 0]) > pay

    def saatten_video(self, c, yari=None):
        """Saat saniyesi -> video saniyesi (en yakın canlı okumaların ofseti). yari 1/2 verilirse ve
        ikinci yarı bulunduysa yalnız o yarının okumaları (aynı saat iki yarıda görünebilir)."""
        a = self.canli
        if self.yari2 and yari in (1, 2):
            a = a[:self.yari2['j']] if yari == 1 else a[self.yari2['j']:]
        if not len(a):
            return None
        d = np.abs(a[:, 1] - c)
        idx = np.argsort(d)[:9]
        if d[idx[0]] > 600:
            return None
        return float(c + np.median(a[idx, 0] - a[idx, 1]))

    def _skor_degisim(self):
        """Kararlı skor değişimleri: [(t, eski, yeni)] (yeni skor 3 okuma üst üste)."""
        ch, cur, son = [], None, None
        o = self.ok
        for i in range(len(o) - 4):
            rs = [o[i + k] for k in (0, 2, 4)]
            if all(rs) and all(r.get('ev') is not None for r in rs) and len({(r['ev'], r['dep']) for r in rs}) == 1:
                s = (rs[0]['ev'], rs[0]['dep'])
                t = i / FPS
                if cur is None:
                    cur = s
                elif s != cur and not self.tekrarda(t):
                    ch.append((t, cur, s))
                    # Eski skor uzun süredir görünmüyordu (yayın kesik / devre arası): skorbord yeni skorla
                    # yalnız geri döndü, golün zamanı değil (Aras-Yıldız 12-27: 3-0 27:50'de, 4-0 devreden sonra).
                    if son is not None and t - son > SKOR_BOSLUK:
                        self.belirsiz.add(t)
                    cur = s
                if s == cur and not self.tekrarda(t):
                    son = t
        return ch

    def _giris_penceresi(self, g, a, b):
        """2026-12-31 Boğaziçi-Kuzeyin Aslanları: uygulamada 2. yarı 25 dk geç başlatıldı; 2. yarı golleri 30+17'..30+29'
        ve 31' diye kaydedildi, maç sonu taraması 2. yarının başında (golsüz) 4 kesit çıkardı. Uygulamanın önerdiği
        dakikayla canlı girilmiş golde (g['oto']; düzenlenmemiş) dakika yalnız giriş saatinin bir hesabıdır; dakika
        penceresi giriş anından GIRIS_CELISKI'den uzaksa (ya da skorbord saatine hiç oturmuyorsa) dakika yanlıştır ve
        arama giriş anına bağlanır: (a, b, mer) ya da None (eski yol). g['giris'] = girişin video sn'si."""
        gi = g.get('giris')
        if gi is None or not g.get('oto'):
            return None
        if a is not None and b is not None and b >= gi - GIRIS_ONCE - GIRIS_CELISKI and a <= gi + GIRIS_CELISKI:
            return None
        return gi - GIRIS_ONCE, gi + GIRIS_SONRA, gi - 45

    def bul_hepsi(self, goller):
        """Maçın tüm golleri birlikte: her tekrar tek gole; en düşük toplam ceza (açgözlü).
        goller: [{'dk','taraf'[, 'yari', 'devre']}] -> sonuç listesi aynı sırada.
        yari=2 ve devre (sezonun devre süresi) verilirse uygulama dakikası (devre + 2. yarıda geçen dk)
        skorbordun 2. yarıya başladığı saate göre çevrilir ve yalnız o yarının okumalarında aranır."""
        pen0 = {}
        for i, g in enumerate(goller):
            dk, yari = g['dk'], g.get('yari')
            if yari == 2 and self.yari2 and g.get('devre'):
                dk = self.yari2['saat'] / 60 + (g['dk'] - g['devre'])
            a = self.saatten_video((dk - 2) * 60, yari)
            b = self.saatten_video((dk + 1) * 60, yari)
            mer = self.saatten_video((dk - 0.5) * 60, yari)
            gp = self._giris_penceresi(g, a, b)
            if gp is not None:
                a, b, mer = gp
            pen0[i] = (a, b, mer, gp is not None)
        self.girise_bagli = {i for i, x in pen0.items() if x[3]}
        sira = sorted(range(len(goller)), key=lambda i: goller[i]['dk'])
        if self.girise_bagli:
            # girişe bağlanan golün sırası dakikasından değil arama anından (uygulama 2. yarıyı geç başlattıysa
            # 30+18' (gerçekte 41') 31'den (gerçekte 56') önce gelir); yalnız böyle maçlarda değişir.
            sira = sorted(range(len(goller)), key=lambda i: (pen0[i][2] is None, pen0[i][2] or 0, goller[i]['dk']))
        bilgi, dk_ar = {}, {}
        for i in sira:
            g = goller[i]
            a, b, mer, _ = pen0[i]
            if a is None or b is None:
                bilgi[i] = None
                continue
            k = 0 if g['taraf'] == 'ev' else 1
            tsc = None
            bek = tuple(g['beklenen']) if g.get('beklenen') is not None else None
            uygun = [(t, e, y) for t, e, y in self.degisim if t not in self.belirsiz and y[k] > e[k]
                     and self.sc_kalan.get(t, y[k] - e[k]) > 0]
            pen = [x for x in uygun if a + 5 <= x[0] <= b + 180]
            # gol95 v1: pencerede beklenen skora giden değişim önce; pencerede hiç yoksa maçtaki TEK beklenen-skor
            # değişimi (dakika yayın saatinden dk'larca geride / saat sıçramalı yayın: Qg2 55')
            tam = [x for x in pen if bek is not None and tuple(x[2]) == bek]
            if not pen and bek is not None:
                es = [x for x in uygun if tuple(x[2]) == bek]
                tam = es if len(es) == 1 else []
            sec_ = (tam or pen)[:1]
            if sec_:
                t, e, y = sec_[0]
                tsc = t
                self.sc_kalan[t] = self.sc_kalan.get(t, y[k] - e[k]) - 1
                if not (a + 5 <= t <= b + 180):
                    dk_ar[i] = (a, b)                        # gol95 v6 (m): dakika penceresi de puanlanır
                    a, b, mer = t - 180, t, t - 30           # arama skor değişiminin öncesine taşınır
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
        for i, x in bilgi.items():
            if x is not None:
                sonuc[i]['aralik'] = (x[0], x[1])            # arama aralığı (maç sonu işaret puanlaması)
                if i in dk_ar:
                    sonuc[i]['aralik_dk'] = dk_ar[i]
        for i in self.girise_bagli:
            sonuc[i]['giris_bagli'] = True                # arama dakikadan değil giriş anından
        return [sonuc[i] for i in range(len(goller))]

    def _ses_ile(self, a, b, mer, tsc, kullanilan):
        lo, hi = a - 30, b + 30
        if tsc is not None:
            # skor değişimi varsa üst sınır ona göre (girilen dakika yayın saatinin gerisinde kalabiliyor)
            lo, hi = max(lo, tsc - 90), tsc - 8
        if hi - lo < 4:
            lo, hi = a, b
        # gol95 v6 (p): canlı dilimde aralık dilimin başından önce olabilir; negatif indeks bul_hepsi'yi
        # çökertiyordu (IndexError) ve o pencerede tekrar eşleşmesi (T) kayboluyordu (7. hafta wPn 15', C70 41').
        lo, hi = max(0.0, lo), min(hi, len(self.rms) / FPS)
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
