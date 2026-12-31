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
SKOR_DUZELTME = 12.0  # spiker yanlış skoru bu kadar sn içinde doğru skorla düzeltirse yanlış söz sayılmaz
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
        if re.match(r'\d', w) and not any(x.startswith('skor') for _, x in tok[max(0, i - 4):i]):
            # gol95 v1: 'skor' kelimesi olmadan skor + fiil: "2-0'a geliyor", "gol geldi 1 -0 oldu"
            # (Whisper "skoru"yu "skoç" yazabiliyor: Qlwwm 30' penaltı)
            # yalnız skor yazımı: "2-0'a" tek kelime ya da "2" + "-0'a" (dakika gibi tek sayı skor sayılmaz:
            # "Dakika 28. Skor 2-1'e geliyor" 28-2 okunmuştu, Qg2 26')
            if re.match(r'\d+-\d+', w):
                sayi, j = _skor(w)[:2], i + 1
            elif re.fullmatch(r"\d+[.,']?", w) and i + 1 < len(tok) and re.match(r'-\d+', tok[i + 1][1]):
                sayi, j = _skor(w)[:1] + _skor(tok[i + 1][1])[:1], i + 2
            else:
                continue
            if len(sayi) >= 2 and any(x.startswith(FIIL) for _, x in tok[j:j + 3]):
                out.append((a, 'skor', metin, (int(sayi[0]), int(sayi[1]))))
            continue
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
        elif re.search(r'ağ(lar|ları|lara|larla|larda)$', w) or w.startswith(('filele', 'filey')):
            # gol95 v1: 'topağlara' (Whisper "top ağlara"yı bitişik yazıyor: Qg2 4')
            if any(x.startswith(('buluş', 'gönder', 'yolla', 'git', 'gid', 'havala')) for x in ileri[:3]):
                out.append((a, 'ag', metin, None))
        elif w.startswith('santra'):
            out.append((a, 'santra', metin, None))
        elif _gol_kalibi(w, ileri):
            # gol95 v1: skorsuz gol kalıpları ("Fenerbahçe ekibi öne geçiyor": C70 41' bulunamamıştı)
            out.append((a, 'gol', metin, None))
    return out


def _gol_kalibi(w, ileri):
    """'öne geçiyor/geçti', 'beraberliği/eşitliği buldu/yakaladı/sağladı', 'eşitledi', 'farkı açtı/... çıkardı',
    'ağları sarstı/havalandırdı' (golden birkaç sn sonra söylenir)."""
    n1 = ileri[0] if ileri else ''
    if w == 'öne' and re.match(r'geç(iyor|ti|tı|tiler|iyorlar)\b', n1):
        return True
    if w.startswith(('beraberliğ', 'eşitliğ', 'beraberlik')) and n1.startswith(('buld', 'bulu', 'yakal', 'sağla', 'getir')):
        return True
    if re.match(r'eşitle(di|diler|yor)\b', w):
        return True
    if w == 'farkı' and any(x.startswith(('açtı', 'açıyor', 'çıkar', 'artır', 'ikiye', 'üçe', 'dörde', 'beşe')) for x in ileri[:2]):
        return True
    if re.fullmatch(r'ağlar[ıi]?', w) and n1.startswith(('sars', 'salla', 'havaland')):
        return True
    return False


def _gercek_skor(mac, skor):
    """skor maçta gerçekten oluşan skorlardan biri mi (mac.skorlar yoksa her skor sayılır: eski davranış)."""
    sk = getattr(mac, 'skorlar', None)
    return sk is None or tuple(skor) in sk or tuple(skor)[::-1] in sk


def _skor_uyar(skor, beklenen):
    """Spikerin söylediği skor bu golün skoru mu (sıra ev-dep ya da tersi söylenebilir)."""
    return beklenen is not None and skor in (tuple(beklenen), tuple(beklenen)[::-1])


def ad_parcalari(ad):
    """'Rasim Özgür Koç' -> {'rasim', 'özgür', 'koç'} (spikerin söylediği adla karşılaştırma)."""
    return {_norm(x) for x in (ad or '').split() if len(_norm(x)) >= 3}


def _ad_gecti(kelimeler, parcalar):
    """gol95 v1: bitişik iki kelime de denenir ve uzun adlarda benzerlik (Whisper "Abamüslüm"ü "Abah Müslüm" yazıyor: Qg2)."""
    from difflib import SequenceMatcher
    tok = [_norm(w) for _, _, w in kelimeler]
    for x in tok + [a + b for a, b in zip(tok, tok[1:])]:
        if len(x) < 3:
            continue
        for p in parcalar:
            if x.startswith(p) or (len(x) >= 4 and p.startswith(x)):
                return True
            if len(p) >= 7 and len(x) >= 6 and SequenceMatcher(None, x[:len(p) + 1], p).ratio() >= 0.8:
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

def goal_yazisi(mac, esik=0.05, tepe=0.2):
    """GOAL! yazısının göründüğü anlar (en az 1 sn süren blokların başı).
    gol95 v6 (o): blokta sarı oranı en az bir karede >= tepe olmalı. Gerçek GOAL! yazısında ~0.45; sarı forma
    köşeye girince 0.05-0.1 (7. hafta wPn 61': 3971'deki sarı forma GOAL yazısı sanıldı, canlıda yanlış kesin kesit)."""
    on = mac.sari > esik
    out, i, n = [], 0, len(on)
    while i < n:
        if on[i]:
            j = i
            while j < n and on[j]:
                j += 1
            if j - i >= 2 and float(mac.sari[i:j].max()) >= tepe:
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
            if not _gercek_skor(mac, sk):
                continue                                # maçta hiç oluşmamış skor (başka maç, yanlış duyum)
            # 12-31 GOP 15': spiker yanlış skoru söyleyip hemen düzeltiyor ("skoru 2-0'a getiriyor … düzeltiyorum
            # 3-0'a getiriyor"): ardından SKOR_DUZELTME sn içinde bu golün skoru söylendiyse yanlış söz sayılmaz.
            if any(y[1] == 'skor' and _skor_uyar(y[3], beklenen) and x < y[0] <= x + SKOR_DUZELTME for y in soz):
                continue
            veto.append(f'spiker başka skor: {m}')
            break
    gs = [x for x in yakin_soz if x[1] in ('gol', 'ag') or (x[1] == 'skor' and _skor_uyar(x[3], beklenen))]
    if gs:
        isr['S'] = gs[0][2]
    else:
        for x, tur, _, _ in soz:
            if tur != 'tekrar' or not (t + 5 <= x <= t + 90):
                continue
            # gol95 v6 (s): söz doğrulanmış bir tekrarın içinde söylendiyse yalnız o tekrarın gösterdiği an için
            # (7. hafta Qg2 18': 685'teki "golün tekrarı" golün tekrarı sırasında; 641'deki kaçan pozisyon da S
            # alıp golle 4.5'te eşitlenmiş, canlıda yanlış kesin olmuştu).
            ic = [e for e in getattr(mac, 'eslesme', ()) if e[0] - 3 <= x <= e[1] + 3]
            if ic and not any(abs((e[2] + 7 if (e[0] - e[3] <= 2 and e[3] - e[2] > 12) else e[3] - 2) - t) <= 6
                              for e in ic):
                continue
            isr['S'] = 'golün tekrarı'
            break
    # gol95 v5 (l): santradan sonra spiker yeni atağı anlatır; o adlar bu gole ait değil (8. hafta YmMY 59':
    # serbest vuruş golü 7 puanla "Santra yapılacak. Hasan." yüzünden elenmişti).
    _san = [x for x, tur, _, _ in soz if tur == 'santra' and t + SANTRA[0] <= x <= t + 40]
    cevre = [k for k in kelimeler if t - SPK_ONCE <= k[0] <= (min(_san) if _san else t + 40)]
    # Ad tek başına işaret değil (12-25 Albatros 12': "Tuna yerde kaldı, penaltı kararı" faulün
    # tekrarıyla kesin sayılmıştı): yalnız gol sözüne ek puan.
    if 'S' in isr and ad and _ad_gecti(cevre, ad):
        isr['S'] += ' · adı geçti'
    elif digerleri and _ad_gecti(cevre, digerleri) and not (ad and _ad_gecti(cevre, ad)) and \
            not any(x[1] == 'skor' and _skor_uyar(x[3], beklenen) for x in yakin_soz):
        # gol95 v1: spiker bu golün skorunu söylüyorsa başka adın geçmesi (asist, pas) eleme değil (Qg2 26')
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
            if x in getattr(mac, 'belirsiz', ()):
                continue                                # skorbord yalnız kesintiden döndü (2026-12-27)
            if beklenen is not None and sum(y) < sum(beklenen) and _gercek_skor(mac, y):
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
    # gol95 v3: tekrar (canlı anı tekrarla eşleşmiş) + spiker ya da skorbord da kesin (ayar maçlarında yanlış anlı 24 adayın
    # hiçbirinde tekrar yoktu; nkyzd 69' S+T 3.5, 72' T+K+C 3 canlıda kesin olamıyordu)
    tekrarli = 'T' in isr and ('S' in isr or 'K' in isr)
    return {'puan': puan, 'isaret': isr, 'veto': veto, 'kesin': not veto and ((puan >= KESIN and guclu >= 2) or tekrarli)}


def tekrar_ani(mac, t):
    """t bir doğrulanmış tekrarın içindeyse tekrarın gösterdiği canlı gol anı (model.bul_hepsi ile aynı), yoksa None."""
    for e in getattr(mac, 'eslesme', ()):
        if e[0] - 1 <= t <= e[1] + 1:
            return e[2] + 7 if (e[0] - e[3] <= 2 and e[3] - e[2] > 12) else e[3] - 2
    return None


def adaylar(mac, r, kelimeler=(), beklenen=None, a=0.0, b=None):
    """Gol anı adayları [(t, kaynak)]: model (tekrar/ses) + spiker sözü + GOAL yazısı. [a, b] içinde.
    Söz gecikmeleri (Bosphorus 12-23 ölçümü): skor sözü golden ~3 sn, "gol" ~8 sn, GOAL! yazısı ~3 sn sonra."""
    b = b if b is not None else len(mac.ok) / S.FPS
    out = []
    if r and r.get('t') is not None:
        out.append((r['t'], r.get('kanit') or 'model'))
    for x, tur, _, sk in spiker_sozleri(kelimeler):
        if tur == 'skor' and (beklenen is None or _skor_uyar(sk, beklenen)):
            t = x - 3
        elif tur == 'gol':
            t = x - 8
        elif tur == 'ag':
            t = x - 3                      # gol95 v1: "top ağlara gidiyor" golle birlikte söylenir
        else:
            continue
        if mac.tekrarda(t, 0.5):
            # gol95 v1: söz tekrar SIRASINDA (spiker tekrarı anlatıyor): aday tekrarın gösterdiği canlı an;
            # doğrulanmamış tekrar / çoklu açı ekranındaysa aday yok (Qlwwm 30': kesit tekrarın üstündeydi)
            t = tekrar_ani(mac, t)
            if t is None:
                continue
        out.append((t, 'spiker'))
    for x in goal_yazisi(mac):
        out.append((x - 3, 'goal yazısı'))
    # Tekrar elemesi yalnız model adayına: spiker / GOAL yazısı canlı sevinçte gelir (29' Albatros
    # penaltısında model canlı golü tekrar sanmıştı).
    return [(t, k) for t, k in out if a <= t <= b and (k in ('spiker', 'goal yazısı') or not mac.tekrarda(t, 1.0))]


ESIK_MAC_SONU = 2.0   # maç sonu: bundan düşük puanlı (ya da elenen) gol için kesit yok -> "bulunamadı"


def sec(mac, adaylar_, kelimeler, beklenen, taraf, tekrar_t, yakin, ad=(), digerleri=()):
    """Adaylar [(t, kaynak)] -> en yüksek puanlı (t, kaynak, ev) ya da None. ±8 sn içindeki adaylar tek an
    (temsilci: tekrar > spiker > diğer). Canlı yoldaki kararla aynı (canli_gol._isaret_karari)."""
    kume = []
    for t, kay in sorted(adaylar_):
        if kume and t - kume[-1][-1][0] <= 8 and t - kume[-1][0][0] <= 15:   # gol95 v1: küme en çok 15 sn
            kume[-1].append((t, kay))
        else:
            kume.append([(t, kay)])
    en = None
    for kk in kume:
        tk = [x for x in kk if x[1] == 'tekrar']
        # gol95 v1: tekrar yoksa en erken spiker sözü / GOAL yazısı (sonraki "skor 1-0'a geliyor" tekrarı geç kalıyor: Qg2 4')
        sp = [x for x in kk if x[1] in ('spiker', 'goal yazısı')]
        t, kay = (tk or sp or kk)[0]
        ev = degerlendir(mac, t, kelimeler, beklenen, taraf, tekrar_t, yakin, ad=ad, digerleri=digerleri)
        ev['t'], ev['kaynak'] = round(t, 1), sorted({x[1] for x in kk})
        if en is None or ev['puan'] - (100 if ev['veto'] else 0) > en[2]['puan'] - (100 if en[2]['veto'] else 0):
            en = (t, kay, ev)
    return en


HARF = {'S': 'spiker', 'Y': 'GOAL yazısı', 'T': 'tekrar', 'N': 'santra', 'K': 'skorbord', 'C': 'yakın çekim'}


def metin(ev):
    """Kısa işaret özeti: 'spiker, tekrar, skorbord · puan 4.5' (+ eleme nedeni)."""
    if not ev:
        return 'işaret yok'
    isr = ev.get('isaret') or {}
    s = ', '.join(HARF[h] for h in 'SYTNKC' if h in isr) or 'işaret yok'
    s += f" · puan {ev['puan']:g}"
    if ev.get('veto'):
        s += ' · elendi: ' + '; '.join(ev['veto'])
    return s
