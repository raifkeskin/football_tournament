"""ÖNEMLİ AN MODELİ v2 (2026-12-31 canlıya; 0 TL, Gemini yok) — an95 çalışmasının üretim kopyası.

Model kodu (sözlük, aday, özellik, tür, oyuncu) ~/football_tournament_model_data/an95/kod/yeni.py v9 ile BİREBİR
(gövde değiştirilmeden kopyalandı); öğrenilen ağırlıklar agirlik_v2.json (an95/sonuc/agirlik.json: 10 maç, 794 örnek,
lojistik, L2=3). Üretim uyarlaması yalnız işaret kaynaklarında:
  * logo perdesi = gol bulma modelinin tekrar geçişleri (mac.gec; an95 gecis.py ile 3 maçta %97+ aynı),
  * kale görünürlüğü = aday çevresinde videodan saniyede 2 kare (an95 goruntu_tara.kale_bul kopyası, istek üzerine),
  * spiker perdesi (ses/) kullanılmaz (öğrenilen özelliklerde yok).
İki kademe (kullanıcı 12-30): EMİN (güçlü söz + veto yok + kale görünüyor + p ≥ 0.5; 10 maç dışarıda ölçüm %96)
→ seviye 'yuksek' (moments_auto_approve.yuksek 'oto' ise MP4 hazır olunca yayında); p ≥ 0.5 → 'orta', p ≥ 0.1 →
'dusuk' (onay bekler). Kesit penceresi atak_sonu.kesit (şut − 9 sn'den atak bitene).
"""
import json
import os
import re
import subprocess
import difflib

import numpy as np

D = os.path.dirname(os.path.abspath(__file__))
_YOK = os.path.join(D, '_yok')                  # an95 dosya yolları (perde/ses) üretimde yok: önden doldurulur
ONAY_MIN = 0.1                                  # bu olasılığın altı yazılmaz
EMIN_P, EMIN_KALE = 0.5, 0.3


def _norm(w):
    """an95 ortak.n: Türkçe küçük harf, noktalama yok, kesme işaretinden sonrası atılır."""
    w = (w or '').replace('İ', 'i').replace('I', 'ı').lower()
    return ''.join(ch for ch in w if ch.isalpha() or ch == "'").split("'")[0]


# ---- sözlük (normalize edilmiş kelime: küçük harf, kesme işaretinden sonrası atılmış) -------------------
SUT_TEK = ('şut', 'vurdu', 'vuruyor', 'vurmak', 'vurdi', 'vurmuş', 'vuruş', 'denedi', 'deniyor', 'denemesi', 'denemek',
           'yokladı', 'plase', 'vole', 'aşırt', 'gelişine', 'çut', 'buruş', 'doldurdu')   # çut/buruş: Whisper yazımı
SUT_IKI = ('kaleye baktı', 'kaleye doğru', 'kaleyi yokladı', 'kaleye vurdu', 'şunu yaptı', 'şutunu yaptı',
           'vuruşunu yaptı', 'buluşunu yaptı', 'kafa vuruş', 'kafa buruş', 'kafayı vur', 'kafayı denedi', 'sert vurdu',
           'gol pozisyonu', 'karşı karşıya', 'çizgi üzerinde', 'çizgiden çıkar', 'kafa bulu', 'uruş geldi',
           'çekti solunu', 'çekti sağını', 'solunu çekti', 'sağını çekti', 'çekti sol ayağ', 'çekti sağ ayağ')   # 'soluna çekti' = çalım
SAVUNMA = ('savunma', 'defans', 'kademe')
KALEYE_DEGIL = ('orta', 'pas', 'uzun', 'yüksel', 'çevir', 'gönder', 'yerden')
SUT_BULANIK = ('şunu yaptı', 'şutunu yaptı', 'vuruşunu yaptı')
VURUS_DEGIL = ('kale', 'köşe', 'koşe', 'serbest', 'taç', 'penaltı', 'kapı', 'aç', 'ta')   # "kale vuruşu" vb. şut değil
KALECI_SOZ = ('kaleci', 'kareci', 'kereci', 'kalaci', 'galeci', 'kalecide', 'kaleciden', 'kerecide')
KALECI_EYLEM = ('tuttu', 'tutuyor', 'kurtar', 'çıkardı', 'çıkarttı', 'çıkarıyor', 'çeldi', 'çeliyor', 'yumruk', 'uzan',
                'dokun', 'bloke', 'kucak', 'yakala', 'kontrol', 'sahibi', 'aldı', 'elinde', 'karşıladı', 'karşılıyor',
                'sektirdi', 'kapattı', 'parmak', 'yattı')
BASLAT = ('başlat', 'hareketlendir', 'oyuna sok', 'degaj')      # kaleci oyunu başlattı: kurtarış SONRASI ya da aut sonrası kale vuruşu
KORNER = ('korner', 'kornere', 'koner', 'koen', 'koler', 'köşe vuruş', 'koşe vuruş', 'koynay', 'kojner', 'koğner', 'kolar')
GUCLU_EYLEM = ('kurtar', 'uzand', 'uzanıyor', 'yumruk', 'çeldi', 'çeliyor', 'parmak', 'bloke')   # şut sözü olmasa da kurtarış
OLUMSUZ_EK = ('mad', 'med', 'amıyor', 'emiyor', 'amadı', 'emedi')
YAKIN = ('az farkla', 'kıl payı', 'direğin yan', 'direğin dibi', 'yandan dışarı', 'üstten dışarı', 'üstünden dışarı',
         'üst direk', 'direkten', 'direğe', 'gol olabilir', 'son anda', 'çok yakın', 'ağları yokladı', 'gol aradı',
         'üstünekten', 'üst direkten', 'az ile', 'yan ağlar', 'ağlarda', 'yanalarda', 'yan alarda',
         'net fırsat', 'büyük fırsat', 'fırsat kaçı', 'kaçan fırsat', 'kaçar mı', 'nasıl kaçtı',
         'fırsatı harca', 'fırsatı kaçır', 'nasıl kaçır', 'nasıl harca', 'golü kaçır', 'gol kaçır')   # büyük fırsat sözleri
FIRSAT = ('fırsatı harca', 'fırsatı kaçır', 'kaçan fırsat', 'nasıl kaçır', 'nasıl harca', 'nasıl kaçtı', 'fırsat kaçı',
          'golü kaçır', 'gol kaçır', 'fırsatı değerlendire', 'gol fırsat', 'golü önledi')   # kaçan fırsat: şut sözü olmasa da şut vardı (Qg2V 12')
BLOK = ('savunmaya çarp', 'savunmadan dön', 'savunma araya', 'savunma uzaklaştır', 'savunmaya takıl', 'defansa çarp',
        'barajı', 'baraja', 'blok', 'araya girdi', 'savunma son anda', 'önünü kesti', 'uzaklaştırdı savunma',
        'savunmadan döndü', 'defanstan döndü', 'savunma oyuncusuna çarp', 'girdi araya')
UZAK = ('uzak mesafe', 'uzaktan')                                         # şuttan hemen önce/anında
ZAYIF = ('zayıf', 'rahat bir', 'çok rahat', 'rahatlıkla', 'yumuşak')      # şuttan sonra: kaleci rahat aldı
RED = {'ofsayt': ('ofsayt', 'offside', 'bayrak kalktı', 'bayrağını kaldır'),
       'gol': ('gol oldu', 'golü geldi', 'gol geçerli', 'golünü', 'santra', 'goool', 'gooo'),
       'penaltı': ('penaltı', 'beyaz nokta'),
       'faul': ('faul', 'düdük çaldı', 'hakem durdurdu')}
TEKRAR_GELECEK = ('gideceğ', 'gelecek', 'izleyeceğ', 'göreceğ', 'bakacağ', 'döneceğ')


def anlatim_tekrari(tk, xs):
    """xs spikerin anlattığı bir tekrarın içinde mi ('golün tekrarına gittik', 'tekrarını izliyoruz', 'ekranlara böyle
    geliyor')? Görüntü eşleşmesi kaçırınca gol tekrarı an sanılıyordu (Qg2V 6'). Yalın 'tekrar/tekrardan' = yine, sayılmaz;
    gelecek zaman ('tekrarına gideceğiz') henüz tekrar değil."""
    for i, (x, k) in enumerate(tk):
        if not (xs - 12 <= x <= xs):
            continue
        ipucu = (k.startswith('tekrar') and k not in ('tekrar', 'tekrardan')) or \
                (k in ('ekranlara', 'ekrana') and any(kk.startswith(('geliyor', 'geldi', 'böyle', 'yansı'))
                                                       for _, kk in tk[i + 1:i + 3]))
        if ipucu and not any(kk.startswith(TEKRAR_GELECEK) for _, kk in tk[i + 1:i + 5]):
            return True
    return False


YAZIM = {'kareci': 'kaleci', 'kereci': 'kaleci', 'kalaci': 'kaleci', 'galeci': 'kaleci', 'kalecide': 'kaleci',
         'kaleciden': 'kaleci', 'kerecide': 'kaleci'}


def _n(w):
    return _norm(w)


def _tokens(kel, a, b):
    return [(x, _n(w)) for (x, y, w) in kel if a <= x <= b and _n(w)]


def _iki(t, i):
    return t[i][1] + ' ' + (t[i + 1][1] if i + 1 < len(t) else '')


def sut_zamanlari(tk):
    """şut sözlerinin zamanları [(sn, söz)]"""
    out = []
    for i, (x, k) in enumerate(tk):
        iki = _iki(tk, i)
        if i and any(tk[j][1].startswith(SAVUNMA) for j in range(max(0, i - 2), i)):
            continue                                           # 'savunma kafayı vurdu' = uzaklaştırma, şut değil
        if any(iki.startswith(p) for p in SUT_IKI):
            if iki.startswith('kaleye doğru') and i + 2 < len(tk) and tk[i + 2][1].startswith(KALEYE_DEGIL):
                continue                                       # 'kaleye doğru orta/pas' şut değil
            out.append((x, iki)); continue
        if k.startswith(('vuruş', 'buruş')) and i and any(tk[i - 1][1].startswith(v) for v in VURUS_DEGIL):
            # 'kapı vuruşu dışarı gidiyor' = kafa vuruşu (Whisper); kale vuruşunun ardından 'kullan…' gelir (lsjS 14')
            if not (tk[i - 1][1] == 'kapı' and any(kk.startswith(('dışarı', 'auta', 'avut', 'üst', 'kaleci', 'kareci', 'direk'))
                                                   for _, kk in tk[i + 1:i + 3])):
                continue
        if any(difflib.SequenceMatcher(None, iki.strip(), p).ratio() >= 0.88 for p in SUT_BULANIK):
            out.append((x, iki)); continue                      # 'şunu yatı' = 'şunu yaptı' (Whisper)
        if any(k.startswith(p) for p in SUT_TEK):
            out.append((x, k))
    return out


def kaleci_eylemleri(tk, kaleci_adlari, eylemler=KALECI_EYLEM):
    """[(sn, kaleci sözü/adı, eylem)] — kaleci sözü ya da kaleci adından sonraki 5 kelimede eylem."""
    out = []
    for i, (x, k) in enumerate(tk):
        if not (k.startswith(KALECI_SOZ) or _kaleci_adi(k, kaleci_adlari)):
            continue
        for x2, k2 in tk[i + 1:i + 6]:
            if any(k2.startswith(v) for v in eylemler) and not any(e in k2 for e in OLUMSUZ_EK):
                out.append((x2, k, k2)); break
    return out


def kalip(tk, kaliplar):
    out = []
    for i, (x, k) in enumerate(tk):
        uc = ' '.join(t for _, t in tk[i:i + 4])
        if any(uc.startswith(p) for p in kaliplar):
            out.append(x)
        elif kaliplar is KORNER and len(k) >= 5 and max(difflib.SequenceMatcher(None, k, w).ratio()
                                                         for w in ('korner', 'kornere', 'koler')) >= 0.72:
            out.append(x)
    return out


def _benzer(a, b):
    return a == b or (len(a) >= 4 and len(b) >= 4 and difflib.SequenceMatcher(None, a, b).ratio() >= 0.85)


def firsat_anlari(tk):
    """kaçan fırsat sözünden anın tahmini zamanı: 'gol fırsatı' pozisyon sırasında söylenir (−1 sn), 'fırsatı harcadı /
    kaçan fırsat / golü önledi' sonra (−8 sn)."""
    out = []
    for x in kalip(tk, FIRSAT):
        i = max(j for j, (x_, _) in enumerate(tk) if x_ <= x + 0.01)
        out.append(x - (1 if _iki(tk, i).startswith('gol fırsat') else 8))
    return out


RED_OLUMSUZ = ('kalkmadı', 'akmadı', 'kalkmıyor', 'kalkmamış', 'yok', 'değil', 'beklent', 'beklet', 'itiraz', 'istedi',
               'istiyor', 'vermedi', 'vermiyor')


def _red_olumsuz(tk, x):
    """'ofsayt bayrağı kalkmadı', 'penaltı beklentisi var, oyun devam ediyor' = ofsayt/penaltı YOK (6goL 33', 40')"""
    i = max((j for j, (x_, _) in enumerate(tk) if x_ <= x + 0.01), default=0)
    return any(k.startswith(RED_OLUMSUZ) for _, k in tk[i + 1:i + 4])


TEKRAR_SOZ = ('az önce yaşanan', 'bir kez daha izli', 'bir kez daha bak', 'pozisyonu bir kez daha', 'o pozisyon',
              'ekranlara gel', 'ekranlara böyle', 'ekrana gel')


KESEN = ('serbest', 'faul', 'düdük', 'dülük', 'çalan', 'kart', 'penaltı', 'ofsayt', 'sağlık ekip', 'sakat', 'hakem')


def kesen_olay(tk, a, b):
    """(a, b) arasında başka olay (faul/serbest vuruş/kart/düdük/sakatlık) anıldı mı: sonraki tekrar o olayındır
    (lsjS 25': çalımdan sonra faul, tekrar faulün)."""
    return bool(kalip([(x, k) for x, k in tk if a < x < b], KESEN))


def tekrar_sozu(tk, a, b):
    """[a, b] içinde spiker tekrarı anlatıyor mu: 'tekrarına gittik', 'az önce yaşananlar', 'işte Şafak, böyle dışarı
    gönderiyor' ('işte' + ≤4 kelimede 'böyle/burada'). Yönetmen yalnız önemli pozisyonu tekrar gösterir."""
    w = [(x, k) for x, k in tk if a <= x <= b]
    z = [x for x, k in w if k.startswith('tekrar') and k not in ('tekrar', 'tekrardan')]
    z += [x for i, (x, k) in enumerate(w) if k == 'işte' and any(kk in ('böyle', 'burada', 'bu', 'bunda', 'şurada')
                                                                   for _, kk in w[i + 1:i + 5])]
    z += kalip(w, TEKRAR_SOZ)
    return min(z) if z else None


_PERDE = {}


def perde_tekrarlari(vid):
    """goruntu/<vid>_gecis.json logo perdeleri [[baş, son], ...] (yayıncı tekrara perdeyle girer, kod/gecis.py);
    dosya yoksa ya da maçta perde bulunmadıysa (başka yayıncı) None = bilinmiyor."""
    if vid not in _PERDE:
        p = os.path.join(_YOK, 'goruntu', vid + '_gecis.json')
        g = json.load(open(p)) if os.path.exists(p) else {}
        _PERDE[vid] = g['perde'] if g.get('n_kare') and len(g.get('perde', [])) >= 4 else None
    return _PERDE[vid]


_SPK = {}


def spiker_sesi(vid):
    """ses/<vid>_f0.npz (kod/ses_perde.py): spiker perdesi + enerji; yoksa None."""
    if vid not in _SPK:
        p = os.path.join(_YOK, 'ses', vid + '_f0.npz')
        if os.path.exists(p):
            z = np.load(p)
            R = z['rms']
            konusma = (z['vc'] > 0.55) & (R > np.percentile(R, 40))
            _SPK[vid] = (z['t'], z['f0'], R, konusma)
        else:
            _SPK[vid] = None
    return _SPK[vid]


def spiker_ozellik(vid, t):
    """Şuttan hemen sonra [t-1, t+5] spiker yükselmesi, önceki 5-40 sn'ye göre: (enerji p90 oranı log2, perde p90 oranı).
    Ses dosyası yoksa (-9, -9) = bilinmiyor."""
    S = spiker_sesi(vid) if vid else None
    if S is None:
        return -9.0, -9.0
    T, F, R, K = S
    i, j = np.searchsorted(T, t - 1), np.searchsorted(T, t + 5)
    li, lj = np.searchsorted(T, t - 40), np.searchsorted(T, t - 5)
    if j - i < 50 or lj - li < 100:
        return -9.0, -9.0
    yuk = float(np.log2((np.percentile(R[i:j], 90) + 1e-5) / (np.median(R[li:lj]) + 1e-5)))
    fv, fl = F[i:j][K[i:j]], F[li:lj][K[li:lj]]
    tiz = float(np.percentile(fv, 90) / np.median(fl)) if len(fv) >= 10 and len(fl) >= 20 else 1.0
    return round(yuk, 2), round(tiz, 2)


def _katla(w):
    return w.translate(str.maketrans('çşğıöü', 'csgiou'))


def _kaleci_adi(k, kaleci_adlari):
    """kaleci adı; Whisper kısaltması da ('erdi' = Erdinç: adın ≥4 harflik başı); 'kaleci Engin' tek kelime yazılınca da
    ('kareçengi', Qg2V 26')"""
    if len(k) < 3:
        return False
    if any(_benzer(k, a) or (len(k) >= 4 and a.startswith(k)) or _katla(k) == _katla(a) for a in kaleci_adlari):
        return True                                    # _katla: Whisper ç/c, ş/s karışır ('Çem' = Cem, lsjS 65')
    m = re.match(r'^(?:ka|ke|ga)[lr]e[cç]i?(.{4,})$', k)
    return bool(m) and any(a.startswith(m.group(1)[:4]) or _benzer(m.group(1), a) for a in kaleci_adlari)


# ---- adaylar -----------------------------------------------------------------------------------------------
def adaylar(vid, kel, mac, goller, kaleci_adlari):
    """Spiker şut / kaleci eylemi sözleri (tekrar dışı) + ses tepesi + gol dışı tekrar → 8 sn içinde birleşen olaylar."""
    hep = _tokens(kel, 0, 1e9)
    tk = [(x, k) for x, k in hep if not mac.tekrarda(x, 0.5)]
    nok = [(x, 'S') for x, _ in sut_zamanlari(tk) if not anlatim_tekrari(hep, x)] + [(x, 'K') for x, *_ in kaleci_eylemleri(tk, kaleci_adlari)]
    nok += [(x, 'F') for x in firsat_anlari(hep)]
    r = mac.rms
    sm = np.convolve(r, np.ones(4) / 4, mode='same')
    sk = sm / (np.convolve(r, np.ones(120) / 120, mode='same') + 1)
    for i in range(2, len(sk) - 2):
        if sk[i] >= 1.8 and sk[i] == sk[max(0, i - 40):i + 40].max() and not mac.tekrarda(i / 2, 2):
            nok.append((i / 2 - 6, 'A'))          # ses tepesi çoğu kez şuttan ~6 sn sonra
    for e in mac.eslesme:
        if not any(e[2] + 0.5 < g < e[3] - 0.5 for g in mac.gec):
            nok.append((e[3] - 3, 'T'))
    nok = [(t, k) for t, k in nok if not any(g - 15 <= t <= g + 45 for g in goller)]
    nok.sort()
    ol = []
    for t, k in nok:
        if ol and t - ol[-1]['son'] <= 8 and t - ol[-1]['ilk'] <= 20:
            ol[-1]['son'] = t; ol[-1]['k'].add(k); ol[-1]['n'].append((t, k))
        else:
            ol.append({'ilk': t, 'son': t, 'k': {k}, 'n': [(t, k)]})
    return ol, sk


# ---- özellikler ---------------------------------------------------------------------------------------------
def _ara(tk, a, b):
    return [(x_, k) for x_, k in tk if a <= x_ <= b]


def ozellik(c, kel, mac, sk, gor, kaleci_adlari, vid=None, goller=()):
    """Olaydaki her şut sözü için özellikler şuta göre zaman pencerelerinde hesaplanır (blok/uzak/yakın o şuta ait mi?);
    en yüksek puanlı şut olayın anıdır. Şut sözü yoksa kaleci eylemi (ya da olay başı) zamanı."""
    ilk = min([t for t, k in c['n'] if k in 'SK'] or [c['ilk']])
    a, b = ilk - 4, max(c['son'], ilk) + 14
    tk = _tokens(kel, a, b)
    genis = [(x_, k) for x_, k in _tokens(kel, a, b + 45)          # tekrar anlatımı olaydan sonra gelir;
             if not any(g <= x_ <= g + 90 for g in goller)]           # gol tekrarının anlatımı sayılmaz
    pr = perde_tekrarlari(vid) if vid else None
    if pr is not None:                                 # gol tekrarlarının perdeleri sayılmaz
        pr = [r for r in pr if not any(g <= r[0] <= g + 120 for g in goller)]
    sut = sut_zamanlari(tk)
    ke = kaleci_eylemleri(tk, kaleci_adlari)
    zt = []
    for xs, _ in sut:
        if mac.tekrarda(xs, 0.5) or anlatim_tekrari(_tokens(kel, xs - 13, xs + 0.01), xs):
            continue                                   # tekrar anlatımındaki şut sözü anın zamanı olamaz
        if not zt or xs - zt[-1] > 2.0:
            zt.append(xs)
    if not zt:
        zt = firsat_anlari(tk)[:1] or [ke[0][0] - 2 if ke else c['ilk']]
    en = None
    for t_sut in zt:
        x = _ozellik_t(c, tk, sut, ke, t_sut, mac, sk, gor, kaleci_adlari)
        ts = tekrar_sozu(genis, t_sut + 2, t_sut + 40)
        x['tekrar_soz'] = int(ts is not None and not kesen_olay(genis, t_sut + 4, ts))
        x['perde'] = -1 if pr is None else int(any(t_sut + 0.5 <= r[0] <= t_sut + 45 and not kesen_olay(genis, t_sut + 4, r[0])
                                                   for r in pr))
        x['spk_yuk'], x['spk_tiz'] = spiker_ozellik(vid, t_sut)
        x['puan'] = puanla(x)
        if en is None or x['puan'] > en['puan']:
            en = x
    return en


def _ozellik_t(c, tk, sut, ke, t_sut, mac, sk, gor, kaleci_adlari):
    pen = lambda a_, b_: _ara(tk, t_sut + a_, t_sut + b_)
    sut_y = [(xs, k) for xs, k in sut if t_sut - 3 <= xs <= t_sut + 8]
    ke_y = [e for e in ke if t_sut - 1 <= e[0] <= t_sut + 10]
    sonra = pen(-0.5, 16)
    x = {'t': round(t_sut, 1), 'kaynak': ''.join(sorted(c['k'])), 'n_sut': len(sut_y), 'kaleci_eylem': len(ke_y),
         'direk': int(any((k.startswith('direk') and k != 'direkt' and not k.startswith(('direktö', 'direktif')))
                          or k.startswith(('direğ', 'rekten'))
                          for _, k in pen(-2, 10)) or bool(kalip(pen(-2, 10), ('üst direk', 'direkt çarp', 'direkte çarp')))),
         'yakin': len(kalip(pen(-2, 14), YAKIN)),
         'blok': len([z for z in kalip(pen(-1, 8), BLOK)
                      if not any(t_sut < x_ < z and (k.startswith(KALECI_SOZ) or _kaleci_adi(k, kaleci_adlari))
                                 for x_, k in tk)]),
         'uzak': len(kalip(pen(-5, 3), UZAK)), 'zayif': len(kalip(pen(-2, 12), ZAYIF)),
         'korner': int(bool(kalip(pen(0, 14), KORNER))), 'firsat': int(bool(kalip(pen(-2, 16), FIRSAT))),
         'kale_vurusu': int(bool(kalip(pen(0, 14), ('kale vuruş', 'kapı vuruş')))),
         'aut': int(bool(kalip(pen(0, 14), ('dışarı', 'auta', 'aut ', 'oyun alanını terk'))))}
    # ofsayt yalnız şuttan ÖNCE anılırsa veto (şuttan sonra kalkan bayrak anı silmez: kullanıcı 12-28, C70N 64')
    ARA = {'ofsayt': (-8, 1), 'gol': (-3, 15), 'penaltı': (-5, 10), 'faul': (-4, 1)}   # şut sözüne göre
    x['dokun_korner'] = int(bool(kalip(sonra, ('dokun', 'çeldi', 'çıkardı', 'yumruk'))) and x['korner'])
    x['guclu_kurtaris'] = int(any(e[2].startswith(GUCLU_EYLEM) for e in ke_y) or
                              bool(kalip(pen(-1, 12), ('kurtarış', 'kurtardı', 'kurtarıyor'))))
    kaleci_anildi = [x_ for x_, k in sonra if k.startswith(KALECI_SOZ) or _kaleci_adi(k, kaleci_adlari)]
    x['kaleci_korner'] = int(bool(sut_y) and bool(kaleci_anildi) and x['korner'])
    x['deneme'] = int(bool(kalip(pen(-3, 4), ('şut denemesi', 'denemesi', 'deneme'))))
    x['kaleye_dogru_sut'] = int(bool(kalip(pen(-1, 3), ('kaleye doğru bir şut', 'kale doğru bir şut', 'gale doğru bir şut',
                                                          'kaleye doğrudan bir şut'))))
    x['kafa'] = int(any(k.startswith(('kafa', 'hafe', 'kapı')) for _, k in pen(-2, 2)))
    # şut sözünden hemen sonra (≤4 kelime) kaleci anılıyor; arada dışarı/aut/direk/gol yoksa kurtarış
    x['kaleci_sonra'] = 0
    for xs, _ in sut_y:
        i_s = max(i for i, (x_, k) in enumerate(tk) if x_ <= xs + 0.01)
        for x_, k in tk[i_s + 1:i_s + 5]:
            if k.startswith(('dışarı', 'aut', 'avut', 'direk', 'gol', 'korner', 'taç')):
                break
            if k.startswith(KALECI_SOZ) or _kaleci_adi(k, kaleci_adlari):
                x['kaleci_sonra'] = 1
                break
    # kaleci oyunu başlattı: arada dışarı/aut/kale vuruşu yoksa top kalecideydi (kurtarış)
    bas = [x_ for x_, *_ in kaleci_eylemleri(sonra, kaleci_adlari, BASLAT)]
    aut_z = kalip(sonra, ('dışarı', 'auta', 'avut', 'aut', 'kale vuruş', 'kapı vuruş', 'oyun alanını terk'))
    x['kaleci_baslatti'] = int(any(not any(t_sut <= z <= b_ for z in aut_z) for b_ in bas))
    kafa = [x_ for x_, k in sut_y if k.startswith(('kafa',))]
    x['savunma_kafasi'] = int(bool(kafa) and x['korner'] and not ke_y and
                              not kalip(pen(-3, 10), ('kaleye', 'şut', 'kaleci', 'kareci', 'galeci', 'kafa vuruşu dışarı')))
    for ad, ws in RED.items():
        z = [t for t in kalip(tk, ws) if not _red_olumsuz(tk, t)]
        x[ad] = int(any(t_sut + ARA[ad][0] <= t <= t_sut + ARA[ad][1] for t in z))
    i = int(max(0, t_sut) * 2)
    x['ses'] = round(float(sk[i:i + 24].max()) if i < len(sk) else 0.0, 2)          # şuttan sonraki 12 sn
    x['tekrar'] = int(any(t_sut - 2 <= e[2] <= t_sut + 30 or (e[2] <= t_sut <= e[3]) for e in mac.eslesme))
    if gor:
        kl = gor['kale']
        j0, j1 = int((t_sut - 4) * gor['fps']), int((t_sut + 4) * gor['fps'])
        x['kale'] = round(sum(1 for j in range(max(0, j0), min(len(kl), j1)) if kl[j]) / max(1, j1 - j0), 2)
    else:
        x['kale'] = -1
    x['metin'] = ' '.join(k for _, k in tk)[:300]
    return x


def tur(x):
    if x['direk']:
        return 'post'
    if (x['kaleci_eylem'] and x['n_sut']) or x['dokun_korner'] or (x['kaleci_baslatti'] and x['n_sut']) \
            or x['guclu_kurtaris'] or x['kaleci_korner'] or x['kaleci_sonra']:
        return 'save'
    return 'miss'


def puanla(x):
    """v0 elle kural, türe göre (etiketler çoğalınca lojistik ağırlığa dönecek). Kullanıcı tanımı (12-28):
    kaleye giden / kalecinin uğraştığı şut, direk, 6 pas hizası içinden az farkla dışarı = an; engellenen,
    uzaktan zayıf, çok yukarıdan, ortayı kalecinin alması = değil."""
    if x['gol'] or x['penaltı'] or x['ofsayt']:
        return -9.0
    t = tur(x)
    p = 1.6 * min(max(x['n_sut'], x.get('firsat', 0)), 2)          # kaçan fırsat sözü = şut vardı
    if t == 'save':
        p += 2.2
    elif t == 'post':
        p += 2.5
    else:
        # az farkla aut çoğu kez metinde yazmaz (C70N/lsjS cevapları): kale görünüyorsa ceza hafif
        p += 1.5 * min(x['yakin'], 1) - ((1.0 if x['kale'] >= 0.5 else 2.5) if not x['yakin'] else 0) + 0.6 * x['korner']
        p += 0.5 * x.get('kaleye_dogru_sut', 0) - 0.9 * x['deneme']
        if x['kaleci_eylem'] and not x['n_sut']:
            p += 0.6                               # şut sözü yok, kaleci topu aldı: çoğu kez orta
    p += 0.8 * x['tekrar'] + 0.4 * min(max(x['ses'] - 1.8, 0), 2) + 1.2 * x.get('firsat', 0)
    # yönetmen yalnız önemli pozisyonu tekrar gösterir: iki bağımsız tekrar işareti (görüntü eşleşmesi, logo perdesi,
    # spikerin tekrarı anlatması) + şut = an (6 ayar maçında 4 evet, 0 hayır; v7 12-28)
    guc = x['tekrar'] + x.get('tekrar_soz', 0) + max(x.get('perde', 0), 0)
    if guc >= 2 and (x['n_sut'] or x.get('firsat', 0)):
        p += 4.0
    p -= 3.0 * min(x['blok'], 1) + 2.5 * x['savunma_kafasi'] + 1.0 * x['faul']
    guclu = x['direk'] or x['yakin'] or x['dokun_korner'] or x['guclu_kurtaris'] or x['kaleci_korner']
    if x.get('zayif') and not guclu:
        p -= 4.0 if t == 'save' else 1.8           # kaleci rahat aldı / zayıf şut (kullanıcı 12-28, fTvz)
    elif x['uzak'] and not guclu:
        p -= 0.3 if t == 'save' else 1.0           # uzaktan şut kurtarışı = an; uzaktan aut az farkla olabilir (denetim 12-28)
    if x['deneme'] and not guclu:
        p -= 0.6
    if x['kale'] == 0:
        p -= 2.0
    return round(p, 2)


ESIK = 3.0
ORTA = ('orta', 'ortası', 'ortasını', 'ortayı', 'pas', 'pası', 'pasını', 'yükseltti', 'çevirdi', 'aktardı', 'taç', 'taçı')


def kadro_hazirla(kad, m):
    kadro = [dict(p) for p in kad]
    for p in kadro:
        p['tok'] = [t for t in (_n(x) for x in f"{p.get('name') or ''} {p.get('surname') or ''}".split()) if len(t) >= 3]
        p['kaleci'] = bool(p.get('esame_kaleci')) or 'kaleci' in _n(p.get('pos') or '')
    kaleci = {}
    for tid in (m['home_team_id'], m['away_team_id']):
        t = [p for p in kadro if p['team_id'] == tid]
        gk = [p for p in t if p.get('esame_kaleci')] or [p for p in t if p['kaleci']] or [p for p in t if p.get('no') == 1]
        kaleci[tid] = gk[0] if len(gk) == 1 else None
    return kadro, kaleci


def anilan(tk, kadro, belirsiz=False):
    """[(i, sn, oyuncu)] kadroda tek oyuncuya uyan ad/soyad (benzer yazım dahil: 'boran' → Bora).
    belirsiz=True: birden çok oyuncuya uyan adlar da (oyuncu=None) döner."""
    out = []
    for i, (x, k) in enumerate(tk):
        if len(k) < 3:
            continue
        c = [p for p in kadro if any(_benzer(k, t) for t in p['tok'])]
        if len(c) > 1 and i + 1 < len(tk):
            c2 = [p for p in c if any(_benzer(tk[i + 1][1], t) for t in p['tok'])]
            c = c2 if len(c2) == 1 else c
        if len(c) == 1:
            out.append((i, x, c[0]))
        elif c and belirsiz:
            out.append((i, x, None))
    return out


ARA_EYLEM = ORTA_EK = ('mücadele', 'yükseklik', 'kazandırıldı', 'karşıladı', 'uzaklaştır', 'sekti', 'seken')


def oyuncu(x, kel, kadro, kaleci):
    """Şut/direk: şut sözünden hemen önce (≤4 kelime) anılan son ad — arada başka ad, orta/pas/mücadele yoksa —
    ya da tekrarda '<ad> … vuruşu'; kurtarış: şuttan sonra anılan kaleci (Whisper kısaltması dahil), yoksa şutçunun
    ya da şuttan önce son anılan oyuncunun rakip kalecisi. -> (player_id, takım) ya da (None, None)."""
    t = x['t']
    tk = _tokens(kel, t - 12, t + 25)
    an = anilan(tk, kadro, belirsiz=True)
    i0 = next((i for i, (xx, k) in enumerate(tk) if xx >= t - 0.3), len(tk))
    sutcu = None
    once = [a for a in an if a[0] < i0 or (a[0] == i0 and a[1] <= t + 0.3)]
    if once:
        i, xx, p = once[-1]
        ara = [k for _, k in tk[i + 1:i0]]
        if p is not None and not p['kaleci'] and i0 - i <= 4 and xx >= t - 6 and \
                not any(k.startswith(ORTA) or k.startswith(ARA_EYLEM) for k in ara):
            sutcu = p
    if sutcu is None:                                  # tekrar anlatımı: "<ad>'ın (kafa) vuruşu / şutu"
        for i, xx, p in an:
            if p is not None and xx > t + 2 and not p['kaleci'] and \
                    any(k.startswith(('vuruş', 'şut', 'kafa', 'kapı')) for _, k in tk[i + 1:i + 3]):
                sutcu = p
                break
    if tur(x) == 'save':
        gks = [g for g in kaleci.values() if g]
        for i, (xx, k) in enumerate(tk):
            if xx < t - 3 or len(k) < 3:
                continue
            for g in gks:
                if any(_benzer(k, tt) or (len(k) >= 4 and tt.startswith(k)) for tt in g['tok']):
                    return g['player_id'], g['team_id']
        ref = sutcu or next((p for i, xx, p in reversed(once) if p is not None and not p['kaleci'] and xx >= t - 12), None)
        if ref:
            for tid, gk in kaleci.items():
                if tid != ref['team_id'] and gk:
                    return gk['player_id'], tid
        return None, None
    return (sutcu['player_id'], sutcu['team_id']) if sutcu else (None, None)


# ==== üretim uyarlaması =========================================================================================

def _beyaz(frame):
    import cv2
    hsv = cv2.cvtColor(frame, cv2.COLOR_BGR2HSV)
    return ((hsv[:, :, 1] < 60) & (hsv[:, :, 2] > 165)).astype(np.uint8) * 255


def kale_bul(frame):
    """an95/kod/goruntu_tara.kale_bul (istatistik-egitim kale.py) kopyası: büyük kale kutusu ya da None."""
    import cv2
    H, W = frame.shape[:2]
    m = _beyaz(frame)
    kv = max(9, int(H * 0.045))
    dikey = cv2.morphologyEx(m, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_RECT, (1, kv)))
    kh = max(9, int(W * 0.03))
    yatay = cv2.morphologyEx(m, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_RECT, (kh, 1)))
    yatay = cv2.dilate(yatay, np.ones((5, 5), np.uint8))
    n, _, st, _ = cv2.connectedComponentsWithStats(dikey, 8)
    direkler = []
    for i in range(1, n):
        x, y, w, h, a = st[i]
        if h >= H * 0.075 and w <= max(16, W * 0.016) and h / max(1, w) >= 5:
            direkler.append((x + w / 2.0, y, y + h, h))
    en = None
    for i in range(len(direkler)):
        for j in range(len(direkler)):
            if i == j:
                continue
            xa, ta, ba, ha = direkler[i]
            xb, tb, bb, hb = direkler[j]
            if xb <= xa or not (0.45 <= ha / hb <= 2.2):
                continue
            dx = xb - xa; hm = max(ha, hb)
            if not (1.1 * hm <= dx <= 7.5 * hm):
                continue
            hit = 0
            for x, y in zip(np.linspace(xa, xb, 40), np.linspace(ta, tb, 40)):
                xi, yi = int(x), int(y)
                if yatay[max(0, yi - 6):min(H, yi + 7), max(0, xi - 1):min(W, xi + 2)].any():
                    hit += 1
            frac = hit / 40.0
            if frac < 0.55:
                continue
            skor = frac * min(ha, hb)
            if en is None or skor > en[4]:
                en = (int(xa), int(min(ta, tb)), int(xb), int(max(ba, bb)), round(skor, 1))
    if en is not None:
        return en
    for (x, t, b, h) in direkler:
        if h < H * 0.1:
            continue
        for yon in (1, -1):
            run, miss, xi = 0, 0, int(x)
            while 0 <= xi < W and miss < 8:
                if yatay[max(0, int(t) - 8):min(H, int(t) + 9), xi].any():
                    run += 1; miss = 0
                else:
                    miss += 1
                xi += yon
            if run >= 1.3 * h:
                lo, hi = sorted((x, x + yon * run))
                aday = (int(lo), int(t), int(hi), int(b), round(0.5 * h, 1))
                if en is None or aday[4] > en[4]:
                    en = aday
    return en


class KaleDizisi:
    """goruntu_tara'nın 'kale' dizisi gibi davranır (kare j = j/FPS sn; kale kutusu ya da None) ama yalnız istenen
    bölgeyi (BLOK sn'lik parçalar) videodan çözer: tam maçı taramaz."""
    FPS, BLOK = 2.0, 30.0

    def __init__(self, src, sure, ffmpeg='/opt/homebrew/bin/ffmpeg'):
        self.src, self.n, self.ff, self.parca = src, int(max(0.0, sure) * self.FPS), ffmpeg, {}

    def __len__(self):
        return self.n

    def _coz(self, b):
        bas = b * self.BLOK
        kod = []
        try:
            p = subprocess.run([self.ff, '-v', 'error', '-ss', f'{bas:.2f}', '-i', self.src, '-t', f'{self.BLOK:.2f}',
                                '-vf', f'fps={self.FPS},scale=1280:720', '-pix_fmt', 'bgr24', '-f', 'rawvideo', '-'],
                               capture_output=True, timeout=300)
            raw, nb = p.stdout, 1280 * 720 * 3
            for i in range(len(raw) // nb):
                f = np.frombuffer(raw[i * nb:(i + 1) * nb], np.uint8).reshape(720, 1280, 3)
                kod.append(kale_bul(f))
        except Exception:
            kod = []
        self.parca[b] = kod

    def __getitem__(self, j):
        b = int(j // (self.FPS * self.BLOK))
        if b not in self.parca:
            self._coz(b)
        k = self.parca[b]
        i = int(j - b * self.FPS * self.BLOK)
        return k[i] if 0 <= i < len(k) else None


OZ = ['n_sut', 'yakin', 'blok', 'uzak', 'deneme', 'korner', 'aut', 'tekrar', 'ses', 'kale', 'kale0', 'kaleci_eylem',
      'kaleci_sonra', 'kaleci_baslatti', 'guclu_kurtaris', 'dokun_korner', 'kaleci_korner', 'direk', 'savunma_kafasi',
      'faul', 'veto', 'kaleye_dogru_sut', 'kafa', 'kurtaris', 'kaynak_T', 'kaynak_A', 'firsat', 'uzak_kurtaris',
      'uzak_sut', 'tekrar_soz', 'perde', 'tekrar_guc2', 'el_puan']


def vektor(x):
    """an95/kod/ogren.vektor ile birebir."""
    t = tur(x)
    guclu = x['direk'] or x['yakin'] or x['dokun_korner'] or x['guclu_kurtaris'] or x['kaleci_korner']
    uz = bool(x['uzak'] or x.get('zayif', 0)) and not guclu
    return [min(x['n_sut'], 2), min(x['yakin'], 1), min(x['blok'], 1), min(x['uzak'], 1), x['deneme'], x['korner'],
            x['aut'], x['tekrar'], min(max(x['ses'] - 1.8, 0), 3), max(x['kale'], 0), int(x['kale'] == 0),
            min(x['kaleci_eylem'], 1), x['kaleci_sonra'], x['kaleci_baslatti'], x['guclu_kurtaris'], x['dokun_korner'],
            x['kaleci_korner'], x['direk'], x['savunma_kafasi'], x['faul'],
            int(bool(x['gol'] or x['penaltı'] or x['ofsayt'])), x.get('kaleye_dogru_sut', 0), x.get('kafa', 0),
            int(t == 'save'), int('T' in x['kaynak']), int('A' in x['kaynak']), x.get('firsat', 0), int(uz and t == 'save'),
            int(uz and t == 'miss'), x.get('tekrar_soz', 0), max(x.get('perde', 0), 0),
            int(x['tekrar'] + x.get('tekrar_soz', 0) + max(x.get('perde', 0), 0) >= 2),
            max(min(x['puan'], 8), -4) / 4]


_AG = None


# Haftalık otomatik eğitim (an_egitim.py) daha iyi ağırlık bulursa buraya yazar; yoksa paketteki agirlik_v2.json.
AGIRLIK_YEREL = os.path.expanduser('~/Library/Application Support/LigMasasi/onemli_anlar_bul_model/agirlik_v2.json')


def agirlik():
    global _AG
    if _AG is None:
        for p in (AGIRLIK_YEREL, os.path.join(D, 'agirlik_v2.json')):
            try:
                a = json.load(open(p))
            except (OSError, ValueError):
                continue
            if a.get('ozellik') == OZ and len(a.get('agirlik', [])) == len(OZ) + 1:
                _AG = a
                break
        assert _AG is not None, 'önemli an modeli ağırlığı okunamadı'
    return _AG


def olasilik(x):
    w = np.array(agirlik()['agirlik'], float)
    z = float(np.dot(np.array(vektor(x) + [1.0], float), w))
    return 1.0 / (1.0 + np.exp(-z))


def guclu_soz(x):
    return bool(x['direk'] or x['guclu_kurtaris'] or x['yakin'] > 0 or x['kaleci_sonra'] or x['dokun_korner']
                or x['kaleci_korner'])


def veto_var(x):
    return bool(x['blok'] > 0 or x['uzak'] > 0 or x.get('zayif', 0) > 0 or x.get('ofsayt') or x.get('gol')
                or x.get('penaltı') or x.get('faul'))


def kademe(x, p):
    """'yuksek' (emin: otomatik olabilir) | 'orta' | 'dusuk' | None (yazılmaz)."""
    if p >= EMIN_P and guclu_soz(x) and not veto_var(x) and x.get('kale', -1) >= EMIN_KALE:
        return 'yuksek'
    if p >= 0.5:
        return 'orta'
    if p >= ONAY_MIN:
        return 'dusuk'
    return None


def kelime_birlestir(kel_parcalar, pencereler):
    """Bitişik pencerelerin sözleri tek liste (pencere sınırında tekrar eden söz atılır)."""
    out = []
    for (a, b), kel in zip(pencereler, kel_parcalar):
        out += [list(k) for k in (kel or []) if a <= k[0] < b]
    out.sort(key=lambda k: k[0])
    return out


def kaleci_adlari(kadro, kaleci):
    gk = [k for k in kadro if k.get('esame_kaleci') or 'kaleci' in _norm(k.get('pos') or '')]
    gk += [k for k in kaleci.values() if k and k not in gk]
    return [t for k in gk for t in (_norm(k.get('name')), _norm(k.get('surname'))) if len(t) >= 3]


def bul(m, mac, src, kel, goller, bg, log=print, t0=0.0, cekirdek=None, girilen=(), sure=None):
    """Yeni model → (anlar, sayılar). kel: src saniyesiyle TÜM bölümün sözleri; goller: gol kesitleri [[s, e]] (src sn);
    cekirdek: (a, b) yayın saniyesi, yalnız bu aralıktaki şutlar; girilen: girilmiş ama kesiti henüz olmayan gollerin
    saati (src sn; [c − 150, c + 90] aday olmaz). anlar: [{t, x, p, seviye, tur, player_id, team_id}] (src sn)."""
    anahtar = f"v2:{m['id']}:{t0:.0f}"
    _PERDE[anahtar] = [[g, g] for g in sorted(mac.gec)] if len(mac.gec) >= 4 else None
    _SPK[anahtar] = None
    gol_t = [float(s) + 12.0 for s, _ in goller]              # gol kesiti gol anından ~12 sn önce başlar
    kadro, kaleci = kadro_hazirla(bg['kadro'], m)
    ka = kaleci_adlari(bg['kadro'], kaleci)
    gor = {'fps': KaleDizisi.FPS, 'kale': KaleDizisi(src, sure if sure is not None else len(mac.rms) / 2.0)}
    ol, sk = adaylar(anahtar, kel, mac, gol_t, ka)
    ol = [c for c in ol if not any(c0 - 150 <= c['ilk'] <= c0 + 90 for c0 in girilen)]
    hepsi = []
    for c in ol:
        x = ozellik(c, kel, mac, sk, gor, ka, anahtar, gol_t)
        if x is None:
            continue
        x['puan'] = puanla(x)
        if cekirdek and not (cekirdek[0] <= x['t'] + t0 < cekirdek[1]):
            continue
        p = olasilik(x)
        sv = kademe(x, p)
        if sv is None:
            continue
        hepsi.append({'t': x['t'], 'x': x, 'p': p, 'seviye': sv})
    tek = []
    for a in sorted(hepsi, key=lambda a: a['t']):                # 10 sn içinde tek an (an95 ile aynı)
        if tek and a['t'] - tek[-1]['t'] < 10:
            if a['p'] > tek[-1]['p']:
                tek[-1] = a
            continue
        tek.append(a)
    for a in tek:
        a['tur'] = tur(a['x'])
        a['player_id'], a['team_id'] = oyuncu(a['x'], kel, kadro, kaleci)
    _PERDE.pop(anahtar, None); _SPK.pop(anahtar, None)
    return tek, {'aday': len(ol), 'esik': len(hepsi)}
