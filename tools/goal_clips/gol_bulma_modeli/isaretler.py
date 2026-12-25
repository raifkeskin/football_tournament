"""GOL İŞARETLERİ: modelin bulduğu gol anını bağımsız işaretlerle doğrular (canlı karar; 0 TL).

İşaretler (ağırlık; kullanıcı 2026-12-25: spiker ana işaret, spikersiz yayında diğerleri;
skorbord yalnız bir işaret; giriş saati yalnız arama yeri, koşul değil):
  S  spiker: "skoru 2-0'a getiriyor", "gol", "ağlarla buluşturdu" ... (golden 0-25 sn sonra);
     sözdeki skor beklenen skora uymuyorsa o söz başka gole aittir (sayılmaz)
  Y  sağ altta GOAL! yazısı (golden 0-25 sn sonra)
  T  gol tekrarı (tekrarın gösterdiği canlı an = gol)
  N  santra: spiker "santra" der (golden 20-240 sn sonra). Görüntüden santra (orta yuvarlak) denendi
     (2026-12-25): oyun içinde 2-3 dk'da bir yuvarlak göründüğü için ayırt etmiyor, kullanılmıyor
  K  skorbord: golü atan tarafın skoru artar (golden 3-180 sn sonra)
  C  yakın çekim / sevinç (zayıf)
Gol anı adayları: tekrar (model), spiker sözü, GOAL yazısı. Karar: puan >= KESIN ve en az iki güçlü işaret.
"""
import json
import os
import re
import subprocess

import numpy as np
import cv2

from . import sinyal as S

D = os.path.dirname(os.path.abspath(__file__))
WHISPER_PY = os.environ.get('WHISPER_PY', os.path.expanduser('~/football_tournament_model_data/vlm-venv/bin/python'))

AGIRLIK = {'S': 2.0, 'Y': 1.5, 'T': 1.5, 'N': 1.0, 'K': 1.0, 'C': 0.5}
GUCLU = ('S', 'Y', 'T', 'N')
KESIN = 4.0
SPK_ONCE = 3.0       # spiker sözü golden en çok bu kadar önce (kelime zamanı kaba)
SPK_SONRA = 25.0
YZ_SONRA = 25.0
SANTRA = (20.0, 240.0)
SKOR = (3.0, 180.0)

# --- spiker ---------------------------------------------------------------------------

_TR = str.maketrans({'İ': 'i', 'I': 'ı'})
OLUMSUZ = ('vuruş', 'pozisyon', 'fırsat', 'şans', 'olmadı', 'değil', 'iptal', 'çizgi', 'kaç', 'bulamadı',
           'yok', 'atamadı', 'olabilir', 'gelmedi', 'beklen', 'arıyor', 'ara')
FIIL = ('getir', 'taşı', 'oldu', 'yaptı', 'yazı', 'değiş', 'çıkar', 'çevir', 'eşitl', 'gel', 'gelen', 'beraber')


def _norm(w):
    return re.sub(r"[^\wçğıöşü\-']", '', w.translate(_TR).lower())


def _skor(tok):
    """'1-0', '1', '-0', "-0'a" -> skor sayıları dizisi parçası."""
    return re.findall(r'\d+', tok)


def spiker_sozleri(kelimeler):
    """kelimeler: [[baş, son, kelime]] -> [(t, tür, metin, skor)] gol sözleri.
    tür: 'skor' (skor + fiil: "skoru 2-0'a getiriyor", golden ~3 sn sonra), 'gol' (~8 sn), 'ag' (ağlarla
    buluştu), 'tekrar' (golün tekrarı: gol önceydi), 'santra'. skor: 'skor' sözündeki (a, b) ya da None."""
    tok = [(a, _norm(w)) for a, _, w in kelimeler]
    out = []
    for i, (a, w) in enumerate(tok):
        ileri = [x for _, x in tok[i + 1:i + 6]]
        metin = ' '.join([w] + ileri[:4])
        if w.startswith('skor'):
            # "skoru 2-0'a getiriyor", "skor 4-1'e geliyor", "3-3 oldu skor"
            geri = [x for _, x in tok[max(0, i - 4):i]]
            sayi = []
            for x in ileri:
                sayi += _skor(x)
                if len(sayi) >= 2:
                    break
            if len(sayi) < 2:
                sayi = [n for x in geri for n in _skor(x)][-2:]
            if len(sayi) >= 2 and any(x.startswith(FIIL) for x in geri[-2:] + ileri):
                out.append((a, 'skor', metin, (int(sayi[0]), int(sayi[1]))))
        elif re.fullmatch(r'go+l+[!.]*', w) or w in ('golü', 'golle', 'golünü', 'golüyle'):
            if w == 'gol' and any(x.startswith(OLUMSUZ) for x in ileri[:2]):
                continue
            if ileri and ileri[0].startswith('tekrar'):
                out.append((a, 'tekrar', metin, None))
                continue
            out.append((a, 'gol', metin, None))
        elif w in ('golün', 'golünün') and ileri and ileri[0].startswith('tekrar'):
            out.append((a, 'tekrar', metin, None))
        elif re.fullmatch(r'[dç]?ağ(lar|ları|lara|larla|larda)', w) or w.startswith(('filele', 'filey')):
            if any(x.startswith(('buluş', 'gönder', 'yolla', 'git', 'gid', 'havala')) for x in ileri[:3]):
                out.append((a, 'ag', metin, None))
        elif w.startswith('santra'):
            out.append((a, 'santra', metin, None))
    return out


def _skor_uyar(skor, beklenen):
    """Spikerin söylediği skor bu golün skoru mu (sıra ev-dep ya da tersi söylenebilir)."""
    return beklenen is not None and skor in (tuple(beklenen), tuple(beklenen)[::-1])


def ad_parcalari(ad):
    """'Rasim Özgür Koç' -> {'rasim', 'özgür', 'koç'} (spikerin söylediği adla karşılaştırma)."""
    return {_norm(x) for x in (ad or '').split() if len(_norm(x)) >= 3}


def _ad_gecti(kelimeler, parcalar):
    for _, _, w in kelimeler:
        x = _norm(w)
        if len(x) >= 3 and any(x.startswith(p) or (len(x) >= 4 and p.startswith(x)) for p in parcalar):
            return True
    return False


def spiker_dosyadan(src, a, b):
    """src'nin [a, b] bölümünü yazıya döker (spiker_yazi.py, ayrı ortam). -> [[baş, son, kelime]]"""
    import tempfile
    with tempfile.TemporaryDirectory() as tmp:
        pj, oj = os.path.join(tmp, 'p.json'), os.path.join(tmp, 'o.json')
        json.dump([[max(0.0, a), b]], open(pj, 'w'))
        subprocess.run([WHISPER_PY, os.path.join(os.path.dirname(D), 'onemli_anlar_bul_model', 'spiker_yazi.py'),
                        src, pj, oj], capture_output=True, timeout=600)
        try:
            return json.load(open(oj))[0]
        except (OSError, ValueError, IndexError):
            return []


# --- görüntü --------------------------------------------------------------------------

def goal_yazisi(mac, esik=0.05):
    """GOAL! yazısının göründüğü anlar (en az 1 sn süren blokların başı)."""
    on = mac.sari > esik
    out, i, n = [], 0, len(on)
    while i < n:
        if on[i]:
            j = i
            while j < n and on[j]:
                j += 1
            if j - i >= 2:
                out.append(i / S.FPS)
            i = j
        else:
            i += 1
    return out


def yakin_cekim(k):
    """Kare başına yakın çekim (büyük oyuncu: alt bölgede çim azalır) -> bool dizisi (2 kare/sn)."""
    kk = S._raw(k, 'kucuk', (36, 64, 3))
    hsv = np.stack([cv2.cvtColor(f, cv2.COLOR_BGR2HSV) for f in kk])
    h, s, v = hsv[..., 0], hsv[..., 1], hsv[..., 2]
    cim = (h >= 30) & (h <= 90) & (s >= 50) & (v >= 40)
    mor = (h >= 125) & (h <= 165) & (s >= 90) & (v >= 50)
    return (cim.mean((1, 2)) > 0.5) & (mor.mean((1, 2)) < 0.05) & (cim[:, 14:].mean((1, 2)) < 0.85)


# --- karar ----------------------------------------------------------------------------

def degerlendir(mac, t, kelimeler=(), beklenen=None, taraf=None, tekrar_t=None, yakin=None,
                ad=(), digerleri=()):
    """t (kaynak sn) gol anı için işaretler -> {'puan', 'isaret': {harf: açıklama}, 'kesin', 'veto'}.
    kelimeler: [[baş, son, kelime]] (kaynak sn). tekrar_t: modelin tekrarla bulduğu gol anı.
    taraf: 'ev'|'dep'. yakin: yakin_cekim dizisi. ad: golü atanın ad parçaları; digerleri: maçın
    diğer gollerini atanların ad parçaları (bu golü atanla ortak olmayanlar).
    VETO (an başka gole ait; 2026-12-25 Albatros 14' denemesi önceki penaltı golünü almıştı):
      - spiker bu anın hemen ardından başka bir skor söylüyor,
      - skorbordun bu andan sonraki ilk değişimi önceki bir skora (önceki golün geç işlenmesi),
      - spiker başka golün atanının adını söylüyor, bu golü atanınkini söylemiyor."""
    isr, veto = {}, []
    soz = spiker_sozleri(kelimeler)
    yakin_soz = [x for x in soz if t - SPK_ONCE <= x[0] <= t + SPK_SONRA]
    for x, tur, m, sk in yakin_soz:
        if tur == 'skor' and beklenen is not None and not _skor_uyar(sk, beklenen):
            veto.append(f'spiker başka skor: {m}')
            break
    gs = [x for x in yakin_soz if x[1] in ('gol', 'ag') or (x[1] == 'skor' and _skor_uyar(x[3], beklenen))]
    if gs:
        isr['S'] = gs[0][2]
    elif any(tur == 'tekrar' and t + 5 <= x <= t + 90 for x, tur, _, _ in soz):
        isr['S'] = 'golün tekrarı'
    cevre = [k for k in kelimeler if t - SPK_ONCE <= k[0] <= t + 40]
    # Ad tek başına işaret değil (12-25 Albatros 12': "Tuna yerde kaldı, penaltı kararı" faulün
    # tekrarıyla kesin sayılmıştı): yalnız gol sözüne ek puan.
    if 'S' in isr and ad and _ad_gecti(cevre, ad):
        isr['S'] += ' · adı geçti'
    elif digerleri and _ad_gecti(cevre, digerleri) and not (ad and _ad_gecti(cevre, ad)):
        veto.append('spiker başka golü atanın adını söylüyor')
    if not gs and any(_norm(k[2]).startswith('penaltı') for k in kelimeler if t - 5 <= k[0] <= t + 20):
        veto.append('penaltı pozisyonu (gol sözü yok)')
    yz = [x for x in goal_yazisi(mac) if t - 1 <= x <= t + YZ_SONRA]
    if yz:
        isr['Y'] = f'+{round(yz[0] - t)} sn'
    if tekrar_t is not None and abs(tekrar_t - t) <= 6:
        isr['T'] = 'gol tekrarı'
    ss = [x for x, tur, _, _ in soz if tur == 'santra' and t + SANTRA[0] <= x <= t + SANTRA[1]]
    if ss:
        isr['N'] = f"+{round(ss[0] - t)} sn"
    if taraf in ('ev', 'dep'):
        k = 0 if taraf == 'ev' else 1
        for x, e, y in mac.degisim:
            if not (t + SKOR[0] <= x <= t + SKOR[1]):
                continue
            if beklenen is not None and sum(y) < sum(beklenen):
                veto.append(f'skorbord önce {y[0]}-{y[1]} oluyor (önceki gol)')
            elif y[k] > e[k] and (beklenen is None or tuple(y) == tuple(beklenen)):
                isr['K'] = f'+{round(x - t)} sn'
            break                                       # yalnız ilk değişim
    if yakin is not None:
        i0, i1 = int(t * S.FPS), int((t + 30) * S.FPS)
        if yakin[i0:i1].sum() / S.FPS >= 6:
            isr['C'] = 'yakın çekim'
    puan = sum(AGIRLIK[h] for h in isr) + (0.5 if 'adı geçti' in isr.get('S', '') else 0)
    guclu = sum(1 for h in isr if h in GUCLU)
    return {'puan': puan, 'isaret': isr, 'veto': veto, 'kesin': not veto and puan >= KESIN and guclu >= 2}


def adaylar(mac, r, kelimeler=(), beklenen=None, a=0.0, b=None):
    """Gol anı adayları [(t, kaynak)]: model (tekrar/ses) + spiker sözü + GOAL yazısı. [a, b] içinde.
    Söz gecikmeleri (Bosphorus 12-23 ölçümü): skor sözü golden ~3 sn, "gol" ~8 sn, GOAL! yazısı ~3 sn sonra."""
    b = b if b is not None else len(mac.ok) / S.FPS
    out = []
    if r and r.get('t') is not None:
        out.append((r['t'], r.get('kanit') or 'model'))
    for x, tur, _, sk in spiker_sozleri(kelimeler):
        if tur == 'skor' and (beklenen is None or _skor_uyar(sk, beklenen)):
            out.append((x - 3, 'spiker'))
        elif tur == 'gol':
            out.append((x - 8, 'spiker'))
    for x in goal_yazisi(mac):
        out.append((x - 3, 'goal yazısı'))
    # Tekrar elemesi yalnız model adayına: spiker / GOAL yazısı canlı sevinçte gelir (29' Albatros
    # penaltısında model canlı golü tekrar sanmıştı).
    return [(t, k) for t, k in out if a <= t <= b and (k in ('spiker', 'goal yazısı') or not mac.tekrarda(t, 1.0))]
