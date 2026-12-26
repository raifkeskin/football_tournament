"""ÖNEMLİ AN KESİT PENCERESİ — atak bitince biter (2026-12-26, kullanıcı).

Eskiden kesit sabit 14 sn'ydi ve spikerin ses tepesinden ~3 sn sonra bitiyordu; bileşik
pozisyonda (ikinci vuruş) yarıda kalıyordu (Sarıyer-Kuzeyin Aslanları 10': 741,7'de bitti,
ikinci şut 744,5'te, top 750'de oyun dışı). Önemli anı BULMA / puanlama değişmez: karar
penceresi (a['s'], a['e']) aynen kalır; bu modül yalnız MP4 + maç özeti kesitini verir.

Bitiş (hibrit, gol kesitindeki spiker kuralına benzer):
  1. Sert sınırlar: yayıncının tekrar geçişi / çoklu açı ekranı (atak bitti; tekrar kesite
     girmez), sonraki gol kesitinin başı.
  2. Son aksiyon: ses tepesi, kesitteki şut sözleri ve "atak sürüyor / dönen top" gibi devam
     sözleri. Oyun durmadan gelen her yeni söz son aksiyonu ileri taşır (bileşik pozisyon).
  3. Görüntü: son aksiyondan sonra kamera + oyuncu hareketi en az 2 sn düşerse (top oyun dışı,
     kaleci tuttu, oyun durdu) ya da yakın plana geçilirse (yeşil saha oranı yarıya iner)
     atak bitti sayılır; kesit 1 sn sonra biter.
  4. Spiker: "köşe vuruşu / korner / taç / kale vuruşu / faul / dışarı ..." derse ya da aksiyonda
     konuşurken 2,5 sn susarsa atak bitti (spikersiz yayında susma işareti kullanılmaz).
  5. Görüntü ve spiker işaret vermezse son aksiyondan 6 sn sonra biter. Yeni aksiyon sözü
     gelmedikçe işaretler son aksiyondan en çok 10 sn sonrasına kadar aranır.
  6. Spiker cümlesi yarıda kalmaz (en çok +2,5 sn).
Uzunluk: tek pozisyon en çok 22 sn, bileşik pozisyon en çok 30 sn (gol kesiti kadar),
en az 8 sn. Uzarsa önce baş kısalır (ilk aksiyondan en az 6 sn önce kalır).

Görüntü sinyali gol bulma modelinin küçük karelerinden (64x36, 2 kare/sn; yeniden okuma yok).
Elle: python -m onemli_anlar_bul_model.atak_sonu <match_id> [--yaz]
  (kayıtlı anların kesitini yeni kurala göre yeniden hesaplar; --yaz olmadan yalnız gösterir).
"""
import json
import os
import sys

import numpy as np

FPS = 2
TEK_MAX, BIRLESIK_MAX, MIN_SURE = 22.0, 30.0, 8.0
VARSAYILAN_SONRA = 6.0       # işaret yoksa son aksiyondan sonra
DURUS_PAY = 1.0              # oyun durduktan sonra kesitte kalan
DURUS_KARE = 4               # 2 sn (2 kare/sn) düşük hareket = oyun durdu
CUMLE_UZAT = 2.5
SUSMA = 2.5                  # aksiyondan sonra spikerin bu kadar susması = atak bitti
ARAMA = 10.0                 # yeni aksiyon sözü yoksa oyunun durması son aksiyondan en çok bu kadar sonra aranır
GIRIS_EN_AZ = 6.0            # baş kısalırken ilk aksiyondan önce kalan en az süre

SUT = ['şut', 'vurdu', 'kafa vuruş', 'kafa buruş', 'kafaburuş', 'şunu yaptı', 'vuruşunu yaptı',
       'buluşunu yaptı', 'kafayı denedi', 'kaleye doğru', 'vole', 'plase']
DEVAM = ['atak sürüyor', 'atak devam', 'pozisyon devam', 'devam ediyor', 'dönen top', 'seken top', 'ikinci top',
         'tekrar vur', 'tekrar şut', 'tekrar dene', 'bir daha', 'yeniden dene', 'ikinci kez', 'üst üste']
BITTI = ['köşe vuruşu', 'köşe atışı', 'korner', 'taç', 'auta', 'autu', 'aut çizgi', 'kale vuruşu', 'faul',
         'düdük', 'dışarı', 'kontrol etti', 'kucakladı', 'bloke etti', 'oyun durdu']


def goruntu(k):
    """(yeşil saha oranı, hareket) dizileri, 2 kare/sn. k: gol bulma modeli sinyal klasörü."""
    import cv2
    from gol_bulma_modeli import sinyal as S
    fr = S._raw(k, 'kucuk', (36, 64, 3))
    if not len(fr):
        return None
    alt = fr[:, 6:]                                   # üst bant (skorbord, tribün) hariç
    hsv = np.stack([cv2.cvtColor(f, cv2.COLOR_BGR2HSV) for f in alt])
    h, s, v = hsv[..., 0], hsv[..., 1], hsv[..., 2]
    yesil = ((h >= 30) & (h <= 90) & (s >= 50) & (v >= 40)).mean((1, 2))
    g = alt.astype(np.float32).mean(3)
    hareket = np.r_[0.0, np.abs(np.diff(g, axis=0)).mean((1, 2))]
    return yesil, hareket


def _zaman(kel, a, b, kaliplar):
    from . import kural
    return kural.zamanlar(kel, a, b, kaliplar)


def _durus(hv, a, b):
    """[a, b] içinde oyunun durduğu ilk saniye (hareket düşer ya da yakın plan) ya da None."""
    if hv is None:
        return None, ''
    yesil, har = hv
    i0, i1 = max(0, int(a * FPS)), min(int(b * FPS), len(har))
    if i1 - i0 < DURUS_KARE:
        return None, ''
    ref = har[max(0, i0 - 20):i0]                     # atağın hareketi (son 10 sn, üst %20)
    esik = min(4.0, max(2.0, 0.35 * float(np.percentile(ref, 80)))) if len(ref) else 3.0
    yref = float(np.median(yesil[max(0, i0 - 20):i0])) if i0 else 0.0
    run = yrun = 0
    for i in range(i0, i1):
        run = run + 1 if har[i] < esik else 0
        if run >= DURUS_KARE:
            return (i - DURUS_KARE + 1) / FPS, 'hareket durdu'
        yrun = yrun + 1 if yref > 0.35 and yesil[i] < 0.5 * yref else 0
        if yrun >= 3:
            return (i - 2) / FPS, 'yakın plan'
    return None, ''


def _cumle_sonu(kel, e, sinir):
    """e spiker konuşmasının içindeyse konuşma bitene kadar uzar (kelimeler arası <0,4 sn
    aynı konuşma), en çok CUMLE_UZAT. Kısaltmaz."""
    w = sorted((float(x), float(y)) for (x, y, k) in kel)
    for i, (x, y) in enumerate(w):
        if x <= e <= y + 0.15:
            son = y
            for x2, y2 in w[i + 1:]:
                if x2 - son >= 0.4:
                    break
                son = max(son, y2)
            return max(e, min(son + 0.3, e + CUMLE_UZAT, sinir))
    return e


def _sustu(kel, a, b):
    """Spiker aksiyonda konuşurken (a'dan önceki 5 sn) a'dan sonra ≥SUSMA sn susarsa susmanın
    başladığı saniye; spikersiz yayında / hep konuşuyorsa None."""
    w = sorted((float(x), float(y)) for (x, y, k) in kel)
    if not any(a - 5 <= x <= a + 1 for x, _ in w):
        return None
    son = max([y for x, y in w if x <= a] or [a])
    for x, y in w:
        if x <= a:
            continue
        if x - max(son, a) >= SUSMA:
            break
        son = max(son, y)
    else:
        if b - max(son, a) < SUSMA:
            return None
    t = max(son, a)
    return t if t < b else None


def kesit(s, t, kel, gec, cerceve, goller, hv):
    """Kesit penceresi (baş, son, neden). s: karar penceresinin başı, t: ses tepesi / an,
    kel: spiker kelimeleri [[sn, son, kelime]] (tam yayın saniyesi), gec: tekrar geçişleri,
    cerceve: çoklu açı ekranları [(a, b)], goller: gol kesitleri [(baş, son)], hv: goruntu()."""
    sinir, sneden, neden = s + BIRLESIK_MAX, 'en uzun süre', []
    for g in gec:
        if g > t - 1 and g - 0.5 < sinir:
            sinir, sneden = g - 0.5, 'tekrar geçişi'
    for a, _ in cerceve or ():
        if a > t - 1 and a - 0.3 < sinir:
            sinir, sneden = a - 0.3, 'çoklu açı ekranı'
    for gs, _ in goller or ():
        if gs > s and gs - 0.5 < sinir:
            sinir, sneden = gs - 0.5, 'sonraki gol'
    sutlar = _zaman(kel, s, sinir, SUT)
    devam = _zaman(kel, s, sinir, DEVAM)
    ilk = min([t] + sutlar)
    son = max([t] + [x for x in sutlar if x <= t + 1])
    birlesik = len(sutlar) > 1 or bool(devam)
    # Oyun durmadan gelen yeni şut / devam sözü son aksiyonu ileri taşır.
    while True:
        dur, dneden = _durus(hv, son + 1.0, min(sinir, son + ARAMA))
        ust = dur if dur is not None else sinir
        yeni = [x for x in sutlar + devam if son + 1.5 < x < ust]
        if not yeni:
            break
        son, birlesik = max(yeni), True
    adaylar = []
    if dur is not None:
        adaylar.append((dur + DURUS_PAY, dneden))
    bit = [x for x in _zaman(kel, son + 0.5, sinir, BITTI)]
    if bit:
        adaylar.append((bit[0] + 0.5, 'spiker: atak bitti'))
    sus = _sustu(kel, son + 0.5, min(sinir, son + ARAMA))
    if sus is not None:
        adaylar.append((sus + 1.0, 'spiker sustu'))
    adaylar = [(max(e, son + 3), n) for e, n in adaylar]   # son aksiyondan sonra en az 3 sn
    if adaylar:
        e, n = min(adaylar)
        neden.append(n)
    else:
        e = son + VARSAYILAN_SONRA
        neden.append('işaret yok, son aksiyon +6 sn')
    if e >= sinir:
        e = sinir
        neden[-1] = sneden
    e2 = _cumle_sonu(kel, e, sinir)
    if e2 > e + 0.2:
        neden.append(f'spiker cümlesi (+{e2 - e:.1f} sn)')
    e = e2
    uzun = BIRLESIK_MAX if birlesik else TEK_MAX
    if e - s > uzun:
        s = max(s, min(ilk - GIRIS_EN_AZ, e - uzun))
        if e - s > uzun:
            e = s + uzun
    if e - s < MIN_SURE:
        e = min(max(sinir, s + 5), s + MIN_SURE)
    if birlesik:
        neden.insert(0, 'bileşik pozisyon')
    return round(s, 1), round(e, 1), ', '.join(neden)


# --- elle: kayıtlı anları yeni kurala göre yeniden hesapla --------------------------------

def yeniden(match_id, yaz=False, log=print):
    """Maçın kayıtlı (yerel model, kırmızı kart hariç) anlarının kesitini yeniden hesaplar.
    Başlangıç (start_sec, kayıt anahtarı) değişmez. yaz: kayıt dosyası + end_sec güncellenir,
    temiz kopyalar silinir. Dönen: [(id, durum, klip_var, eski, yeni, neden)]."""
    import goal_clips as g
    import fast_scan as fs
    from gol_bulma_modeli import sinyal
    from gol_bulma_modeli.model import Mac
    from . import kayit_yolu, yaziya_dok
    rows = json.loads(g.psql(f"""
select coalesce(json_agg(x order by x.start_sec), '[]') from (
  select c.id, c.kind, c.status, c.start_sec, c.end_sec, c.video_id, (coalesce(c.clip_url, '') <> '') as klip
    from public.match_clips c
   where c.match_id = {g.q(match_id)} and c.kind <> 'goal' and c.kind <> 'red' and c.source = 'ai') x""") or '[]')
    if not rows:
        return []
    vid = rows[0]['video_id']
    src = fs.scan_source(vid)
    if not src or not os.path.exists(src):
        raise RuntimeError('tam yayın bilgisayarda yok')
    k = sinyal.hazirla(src, os.path.join(fs._dir(vid), 'gol_bulma_modeli'))
    mac = Mac(k)
    hv = goruntu(k)
    pen = json.load(open(kayit_yolu(match_id))) if os.path.exists(kayit_yolu(match_id)) else {}
    goller = json.loads(g.psql(
        "select coalesce(json_agg(json_build_array(start_sec, end_sec)), '[]') from public.match_highlights "
        f"where match_id = {g.q(match_id)} and kind = 'goal' and status <> 'rejected'") or '[]')
    eski = {r['id']: pen.get(str(r['start_sec'])) or [float(r['start_sec']), float(r['end_sec'])] for r in rows}
    kel_hepsi = yaziya_dok(src, [[max(0.0, eski[r['id']][0] - 5), eski[r['id']][0] + 45] for r in rows], log)
    out = []
    for r, kel in zip(rows, kel_hepsi):
        s0, e0 = eski[r['id']]
        # an saniyesi: eski kesitteki son şut sözü; yoksa eski bitiş - 3,2 (ses tepesi + 3,2'de biterdi)
        sz = _zaman(kel, s0, e0, SUT)
        t = max(sz) if sz else max(s0 + 3, e0 - 3.2)
        s, e, n = kesit(s0, t, kel, sorted(mac.gec), mac.cerceve, goller, hv)
        out.append((r['id'], r['status'], r['klip'], (s0, e0), (s, e), n))
        if yaz:
            pen[str(r['start_sec'])] = [s, e]
    if yaz:
        with open(kayit_yolu(match_id), 'w') as f:
            json.dump(pen, f)
        for cid, _, _, _, (s, e), _ in out:
            g.psql(f"update public.match_clips set end_sec = {int(np.ceil(e))} where id = {g.q(cid)}")
            for p in g._clean_paths(cid):
                try:
                    os.remove(p)
                except OSError:
                    pass
    return out


if __name__ == '__main__':
    sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    mid = sys.argv[1]
    for cid, st, klip, (s0, e0), (s, e), n in yeniden(mid, '--yaz' in sys.argv):
        print(f'{cid[:8]} {st:9} klip={int(klip)}  eski {s0:.1f}-{e0:.1f} ({e0 - s0:.0f} sn) → '
              f'yeni {s:.1f}-{e:.1f} ({e - s:.1f} sn)  {n}')
