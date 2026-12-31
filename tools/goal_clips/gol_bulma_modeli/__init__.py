"""GOL BULMA MODELİ (yerel, 0 TL, Gemini yok).

Turnuva sorumlusunun girdiği gollerin (dakika + takım) tam yayındaki
saniyesini bulur ve gol kesitinin penceresini hesaplar.

Kanıtlar (ağırlık sırasıyla):
  1. Gol tekrarı: mor ÖZSOY geçişi arasındaki tekrar canlı görüntüyle
     eşleştirilir; tekrarın gösterdiği canlı bölümün sonu ≈ gol.
  2. Skorbord: saat (dakika ±1 penceresi) ve skor değişimi (golden sonra).
  3. Spiker sesi (tekrarı olmayan goller).
Tekrar / çoklu açı ekranı / TEKRAR yazısı olan bölümler gol sayılmaz.

Kesit penceresi smart_cut kuralıyla (golden 12 sn önce, tekrar ≤30 sn,
spiker duraklaması) + peş peşe gol kuralı:
  - kesit önceki tekrarın / çoklu açı ekranının bitişinden sonra başlar
    (golden en az 5 sn önce),
  - gol canlıda görünmeyip tekrarla gösterildiyse ilk mor geçişte biter,
  - sonraki golün girişinden (golden 5 sn önce) önce biter.

Eğitim ve ölçüm: ~/football_tournament_model_data/model (BENIOKU.txt),
6 maçta 41/41 gol (2026-12-21). Yayın düzeni Champions/Özsoy (skorbord
sol üst); skorbord okunamayan yayında None döner (Gemini yoluna düşülür).
"""
import os

import numpy as np

from . import sinyal
from .model import Mac

MIN_GIRIS = 5.0      # gol öncesi en kısa giriş (sn)
S_FPS = sinyal.FPS
MIN_SURE = 6.0       # en kısa kesit (sn)


def golleri_bul(src, goller, klasor, onek='', log=print, isaret=True):
    """goller: [{'dk': uygulama dakikası, 'taraf': 'ev'|'dep'[, 'yari', 'devre', 'beklenen', 'ad',
    'digerleri']}] (kendi kalesine gol için taraf golün yazıldığı takım). -> aynı sırada
    [{'t', 'kanit', 's', 'e', 'puan', 'isaret'}]; bulunamayan golde {'t': None, 'neden'}.
    Hiçbiri bulunamazsa ya da yayın tanınmazsa None (bu yayında model kullanılamaz).

    2026-12-27 (kullanıcı "uygula"): 2. yarı dakikası skorbordun 2. yarı başlangıcına göre; skorbordsuz /
    kesik bölümde ya da işaretlerle doğrulanamayan golde kesit üretilmez (eski: en yakın görüntü seçilirdi);
    isaret=True: canlı yoldaki işaret puanlaması (spiker, GOAL yazısı, tekrar, santra, skorbord) maç sonunda da."""
    k = sinyal.hazirla(src, klasor, onek)
    try:
        mac = Mac(k)
    except Exception as e:
        log('gol bulma modeli: sinyaller okunamadı:', str(e)[-150:])
        return None
    oran = sum(1 for r in mac.ok if r) / max(1, len(mac.ok))
    if oran < 0.4 or len(mac.canli) < 120:
        log(f'gol bulma modeli: skorbord okunamıyor (%{round(100 * oran)}); bu yayın düzeni tanınmıyor')
        return None
    if mac.yari2:
        y = mac.yari2
        log(f"gol bulma modeli: 2. yarı videonun {round(y['v'])}. sn'sinde, skorbord {int(y['saat'] // 60)}:00'dan başlıyor")
    sonuc = mac.bul_hepsi(goller)
    for r in sonuc:
        # tekrarla doğrulanan an canlı görüntüde var demektir (skorbord yalnız gizli olabilir)
        if r.get('t') is not None and r.get('kanit') != 'tekrar' and mac.skorbord_yok(r['t']):
            r.update(t=None, neden='yayın kesik (skorbord yok)', model_t=r['t'])
    if isaret:
        isaretle(mac, k, src, goller, sonuc, log)
    eksik = [g['dk'] for g, r in zip(goller, sonuc) if r.get('t') is None]
    if eksik:
        log('gol bulma modeli: bulunamayan gol:', ', '.join(
            f"{g['dk']}' ({r.get('neden') or '?'})" for g, r in zip(goller, sonuc) if r.get('t') is None))
    bulunan = [r for r in sonuc if r.get('t') is not None]
    if not bulunan:
        return None
    pencereler(mac, bulunan, src, log)
    return sonuc


def isaretle(mac, k, src, goller, sonuc, log=print):
    """Maç sonu işaret puanlaması (canlı yolla aynı: isaretler.degerlendir). Her golün arama aralığı
    (skor değişimi varsa ondan önceki 150 sn, yoksa dakika penceresi ±60 sn) yazıya dökülür; adaylar
    (model, spiker sözü, GOAL yazısı) puanlanır, en yükseği seçilir. Puanı ESIK_MAC_SONU altında ya da
    elenen golde kesit yok. sonuc yerinde güncellenir ('puan', 'isaret', 'kesin')."""
    from . import isaretler as I
    try:
        yakin = I.yakin_cekim(k)
    except Exception:
        yakin = None
    # 12-31 Boğaziçi: maçta gerçekten oluşan skorlar; spiker/skorbord bunların dışında bir skor söylüyorsa
    # (başka maçtan söz, okuma hatası) o skor golü elemez (isaretler.degerlendir).
    mac.skorlar = {(0, 0)} | {tuple(g['beklenen']) for g in goller if g.get('beklenen') is not None}
    for i, (g, r) in enumerate(zip(goller, sonuc)):
        ar = r.get('aralik')
        if not ar:
            continue
        tsc = r.get('tsc')
        lo, hi = (tsc - 180, tsc) if tsc is not None else (ar[0] - 60, ar[1] + 60)   # gol95 v1: 150 -> 180 (C70 41': skorbord 149 sn geç)
        try:
            kel = I.spiker_dosyadan(src, lo - 5, hi + 45)
        except Exception as e:
            log('spiker yazıya dökülemedi:', str(e)[-120:])
            kel = []
        baska = [x['t'] for j, x in enumerate(sonuc) if j != i and x.get('t') is not None]
        mt = r.get('t')
        bek, adp = g.get('beklenen'), I.ad_parcalari(g.get('ad'))
        dig = set().union(*[I.ad_parcalari(x) for x in g.get('digerleri') or ()]) - adp
        # Adaylar: spiker sözü + GOAL yazısı (aralıkta, başka golün anından uzak, yayın kesik değil) +
        # modelin kendi anı (her zaman).
        ad = [(t, s) for t, s in I.adaylar(mac, {}, kel, bek, a=lo, b=hi)
              if all(abs(t - u) > 20 for u in baska) and not mac.skorbord_yok(t)]
        if mt is not None:
            ad.append((mt, r.get('kanit') or 'model'))
        tekrar_t = mt if r.get('kanit') == 'tekrar' else None
        en = I.sec(mac, ad, kel, bek, g['taraf'], tekrar_t, yakin, ad=adp, digerleri=dig)
        if tekrar_t is not None:
            # Tekrarla doğrulanmış an (ölçüm 40/41) ancak çok daha güçlü bir aday varsa değişir
            # (GOP-BMR 7' 12-26: yanlış tekrar; doğru anda spiker + skorbord + GOAL yazısı).
            evm = I.degerlendir(mac, mt, kel, bek, g['taraf'], tekrar_t, yakin, ad=adp, digerleri=dig)
            if not (en and abs(en[0] - mt) > 8 and not en[2]['veto']
                    and (evm['veto'] or en[2]['puan'] >= evm['puan'] + 1.5)):
                en = (mt, 'tekrar', evm)
        esik = 1.5 if en and en[1] == 'tekrar' else I.ESIK_MAC_SONU    # tekrar tek başına yeter
        ard = r.get('aralik_dk')
        if ard is not None and tsc is not None:
            # gol95 v6 (m): beklenen skora giden değişim dakika penceresinin dışındaydı, arama ona taşındı (v1 g).
            # Skorbord golü dakikalarca geç yazmış olabilir (12-27 Dinamo Tonya 47': 3-3 golden 11.5 dk sonra;
            # taşınan aralıkta "3-3'lük beraberlik var" sözü seçilmişti). Dakika penceresi de puanlanır; oradaki
            # aday kesinse, elenmemişse ve daha yüksek puanlıysa (ya da taşınan aday kabul edilemiyorsa) o seçilir.
            lo3, hi3 = ard[0] - 60, ard[1] + 60
            try:
                kel3 = I.spiker_dosyadan(src, lo3 - 5, hi3 + 45)
            except Exception as e:
                log('spiker yazıya dökülemedi:', str(e)[-120:])
                kel3 = []
            ad3 = [(t, s) for t, s in I.adaylar(mac, {}, kel3, bek, a=lo3, b=hi3)
                   if all(abs(t - u) > 20 for u in baska) and not mac.skorbord_yok(t)]
            tekrarlar3 = [x for x in (e[2] + 7 if (e[0] - e[3] <= 2 and e[3] - e[2] > 12) else e[3] - 2
                                      for e in mac.eslesme if lo3 <= e[3] <= hi3 and e[3] - e[2] <= 30)
                          if all(abs(x - u) > 20 for u in baska)]
            en3 = None
            for tt in [None] + tekrarlar3:
                x = I.sec(mac, ad3 + ([(tt, 'tekrar')] if tt is not None else []), kel3, bek, g['taraf'], tt,
                          yakin, ad=adp, digerleri=dig)
                if x and not x[2]['veto'] and (en3 is None or x[2]['puan'] > en3[2]['puan']):
                    en3 = x
            kabul = en is not None and not en[2]['veto'] and en[2]['puan'] >= esik
            if en3 and en3[2]['kesin'] and (not kabul or en3[2]['puan'] > en[2]['puan']):
                log(f"gol bulma modeli: {g['dk']}' dakika penceresinde daha güçlü an "
                    f"({round(en3[0])}, {en3[2]['puan']:g} > {en[2]['puan'] if en else 0:g}); skorbord geç yazmış")
                en, kel = en3, kel3
                r['_aralik_ara'] = (lo3, hi3); r['_dk_secildi'] = True
                esik = I.ESIK_MAC_SONU
        if (en is None or en[2]['veto'] or en[2]['puan'] < esik) and tsc is None:
            # gol95 v5 (k): skorbord beklenen skoru hiç göstermedi (yayından kalktı) ve dakika penceresinde
            # kabul edilir aday yok -> yayın saati uygulama dakikasından kaymış olabilir (8. hafta Autur 54':
            # saat 9 dk ileride, skorbord son 2 dk'da yok). Önceki ve sonraki golün arasındaki boşlukta ara;
            # yalnız spiker gol sözü + en az bir başka işaret (puan >= 3.5) ve elenmeden kabul.
            once = [x['t'] for x, h in zip(sonuc, goller) if x.get('t') is not None and h['dk'] < g['dk']]
            sonra = [x['t'] for x, h in zip(sonuc, goller) if x.get('t') is not None and h['dk'] > g['dk']]
            lo2 = max(once) + 20 if once else 0.0
            hi2 = min(sonra) - 20 if sonra else len(mac.ok) / sinyal.FPS - 5
            if hi2 - lo2 >= 30 and (hi2 - lo2) <= 1200 and not (lo2 >= lo and hi2 <= hi):
                try:
                    kel2 = I.spiker_dosyadan(src, lo2 - 5, hi2 + 45)
                except Exception as e:
                    log('spiker yazıya dökülemedi:', str(e)[-120:])
                    kel2 = []
                ad2 = [(t, s) for t, s in I.adaylar(mac, {}, kel2, bek, a=lo2, b=hi2)
                       if all(abs(t - u) > 20 for u in baska) and not mac.skorbord_yok(t)]
                # boşluktaki doğrulanmış tekrarlar da aday (gösterdiği canlı an) ve T işareti için tekrar_t
                tekrarlar = [e[2] + 7 if (e[0] - e[3] <= 2 and e[3] - e[2] > 12) else e[3] - 2
                             for e in mac.eslesme if lo2 <= e[3] <= hi2 and e[3] - e[2] <= 30]
                en2 = None
                for tt in [None] + tekrarlar:
                    x = I.sec(mac, ad2 + ([(tt, 'tekrar')] if tt is not None else []), kel2, bek, g['taraf'], tt,
                              yakin, ad=adp, digerleri=dig)
                    if x and not x[2]['veto'] and (en2 is None or x[2]['puan'] > en2[2]['puan']):
                        en2 = x
                if en2 and not en2[2]['veto'] and 'S' in en2[2]['isaret'] and en2[2]['puan'] >= 3.5:
                    log(f"gol bulma modeli: {g['dk']}' skorbordsuz boşlukta bulundu ({round(lo2)}-{round(hi2)})")
                    en, kel = en2, kel2
                    r['_aralik_ara'] = (lo2, hi2); r['_bosluk'] = True
                    esik = I.ESIK_MAC_SONU
        if en is None or en[2]['veto'] or en[2]['puan'] < esik:
            neden = 'işaret yetersiz (' + (I.metin(en[2]) if en else 'aday yok') + ')'
            # Yayının sesi kesikse spiker işareti olamaz (Aras-Yıldız 12-27 42': 2.5 dk ses yok)
            ses = mac.rms[max(0, int(lo * S_FPS)):max(0, int(hi * S_FPS))]
            if len(ses) and float(np.median(ses)) < 1.0:
                neden = 'yayında ses yok; ' + neden
            log(f"gol bulma modeli: {g['dk']}' {neden}")
            r.update(t=None, neden=neden, model_t=mt)
            continue
        t, kay, ev = en
        if mt is None or abs(t - mt) > 0.5:
            log(f"gol bulma modeli: {g['dk']}' an işaretlerle değişti {mt and round(mt)} -> {round(t)} ({kay})")
            r.update(t=t, kanit=kay)
        r.update(puan=ev['puan'], kesin=ev['kesin'], isaret=I.metin(ev))


ESIK_EKSIK = 2.0        # Eksik Golü Bul: bulunan gol ONAYA düşer (yayına çıkmaz); maç sonu eşiğiyle aynı
GUCLU_EKSIK = ('S', 'Y', 'K')   # + spiker, GOAL yazısı ya da skorbord şart: yalnız tekrar (+ yakın çekim) kaçan
                                # pozisyonun tekrarı olabilir (GOP-Sivas 12-31 kuru deneme: 1374 sn, puan 2)
EKSIK_SKOR_ONCE = 180   # skorbord beklenen skora geçtiyse arama değişimden bu kadar önce başlar (isaretle ile aynı)
EKSIK_EN_UZUN = 1800    # skorbordsuz aramada yazıya dökülecek en uzun bölüm (sn)


def eksik_bul(src, klasor, gol, lo, hi, baska=(), skorlar=(), onek='', log=print):
    """2026-12-31 Eksik Golü Bul (Yönetim Paneli / Maç Masası › Maç Özeti): videosu olmayan TEK golü tüm yayın
    yerine önceki ve sonraki golün arasındaki bölümde [lo, hi] (tam yayın sn) arar.
      1. Skorbord bu bölümde (ya da hemen sonrasında: skorbord geç yazabilir) beklenen skora geçtiyse arama
         değişimden önceki EKSIK_SKOR_ONCE sn'ye daralır.
      2. Değişim yoksa bölümün tamamı (en çok EKSIK_EN_UZUN sn; uzunsa uygulama dakikasının çevresi).
      3. Adaylar: spiker sözü, GOAL yazısı, bölümdeki doğrulanmış tekrarlar; işaret puanı (isaretler.sec).
    gol: golleri_bul girdisi ({'dk','taraf','beklenen','ad','digerleri'[,'yari','devre']}); baska: diğer gollerin
    anları (adaylar bunlardan 20 sn uzak); skorlar: maçta oluşan bütün skorlar (spiker/skorbord elemesi).
    -> {'t','s','e','puan','kesin','isaret','kanit','aralik'} ya da {'t': None, 'neden', 'aralik'};
    sinyaller hazırlanamazsa None."""
    from . import isaretler as I
    k = sinyal.hazirla(src, klasor, onek)
    try:
        mac = Mac(k)
    except Exception as e:
        log('gol bulma modeli: sinyaller okunamadı:', str(e)[-150:])
        return None
    sure = len(mac.ok) / sinyal.FPS
    lo, hi = max(0.0, float(lo)), min(float(hi), sure - 5)
    if hi - lo < 20:
        return {'t': None, 'neden': 'önceki ve sonraki golün arasında aranacak yer yok', 'aralik': (lo, hi)}
    bek = tuple(gol['beklenen']) if gol.get('beklenen') is not None else None
    mac.skorlar = {(0, 0)} | {tuple(s) for s in skorlar}
    tsc = None
    if bek is not None:
        tsc = next((t for t, _, yeni in mac.degisim
                    if lo <= t <= hi + EKSIK_SKOR_ONCE and tuple(yeni) == bek and t not in mac.belirsiz), None)
    if tsc is not None:
        a, b = max(lo, tsc - EKSIK_SKOR_ONCE), min(hi, tsc)
        if b - a < 20:
            a, b = lo, min(hi, lo + EKSIK_EN_UZUN)
    else:
        a, b = lo, hi
        if b - a > EKSIK_EN_UZUN:
            dk, yari = gol.get('dk'), gol.get('yari')
            if dk is not None and yari == 2 and mac.yari2 and gol.get('devre'):
                dk = mac.yari2['saat'] / 60 + (dk - gol['devre'])
            orta = mac.saatten_video((dk - 0.5) * 60, yari) if dk is not None else None
            orta = orta if orta is not None and lo <= orta <= hi else (lo + hi) / 2
            a = max(lo, min(orta - EKSIK_EN_UZUN / 2, hi - EKSIK_EN_UZUN))
            b = a + EKSIK_EN_UZUN
    log(f"gol bulma modeli: eksik {gol.get('dk')}' {round(a)}-{round(b)} sn aranıyor"
        + (f" (skorbord {bek[0]}-{bek[1]}'e {round(tsc)}. sn'de geçti)" if tsc is not None else ''))
    try:
        kel = I.spiker_dosyadan(src, a - 5, b + 45)
    except Exception as e:
        log('spiker yazıya dökülemedi:', str(e)[-120:])
        kel = []
    try:
        yakin = I.yakin_cekim(k)
    except Exception:
        yakin = None
    adp = I.ad_parcalari(gol.get('ad'))
    dig = set().union(*[I.ad_parcalari(x) for x in gol.get('digerleri') or ()]) - adp
    ad = [(t, s) for t, s in I.adaylar(mac, {}, kel, bek, a=a, b=b)
          if all(abs(t - u) > 20 for u in baska) and not mac.skorbord_yok(t)]
    tekrarlar = [x for x in (e[2] + 7 if (e[0] - e[3] <= 2 and e[3] - e[2] > 12) else e[3] - 2
                             for e in mac.eslesme if a <= e[3] <= b + 30 and e[3] - e[2] <= 30)
                 if a <= x <= b and all(abs(x - u) > 20 for u in baska)]
    en = en_hepsi = None
    for tt in [None] + tekrarlar:
        x = I.sec(mac, ad + ([(tt, 'tekrar')] if tt is not None else []), kel, bek, gol['taraf'], tt, yakin,
                  ad=adp, digerleri=dig)
        if not x or x[2]['veto']:
            continue
        if en_hepsi is None or x[2]['puan'] > en_hepsi[2]['puan']:
            en_hepsi = x
        if (x[2]['puan'] >= ESIK_EKSIK and any(h in (x[2].get('isaret') or {}) for h in GUCLU_EKSIK)
                and (en is None or x[2]['puan'] > en[2]['puan'])):
            en = x
    if en is None:
        neden = 'işaret yetersiz (' + (I.metin(en_hepsi[2]) if en_hepsi else 'aday yok') + ')'
        ses = mac.rms[max(0, int(a * S_FPS)):max(0, int(b * S_FPS))]
        if len(ses) and float(np.median(ses)) < 1.0:
            neden = 'yayında ses yok; ' + neden
        orn = [t for t in np.arange(a, b, 5.0)]
        if len(mac.canli) and orn and sum(1 for t in orn if mac.skorbord_yok(t)) > len(orn) / 2:
            neden = 'bu bölümde yayın kesik / maç görüntüsü yok; ' + neden
        log(f"gol bulma modeli: eksik {gol.get('dk')}' bulunamadı — {neden}")
        return {'t': None, 'neden': neden, 'aralik': (round(a), round(b))}
    t, kay, ev = en
    r = {'t': t, 'kanit': kay, 'puan': ev['puan'], 'kesin': ev['kesin'], 'isaret': I.metin(ev),
         'aralik': (round(a), round(b))}
    sonraki = [u for u in baska if u > t]
    pencereler(mac, [r] + ([{'t': min(sonraki)}] if sonraki else []), src, log)
    log(f"gol bulma modeli: eksik {gol.get('dk')}' bulundu → {round(t)} sn · {r['isaret']}")
    return r


def _skorbord_var(mac, t):
    i = int(t * sinyal.FPS)
    return any(mac.ok[j] for j in range(max(0, i - 4), min(len(mac.ok), i + 5)))


def pencereler(mac, sonuc, src, log=print):
    """Her sonuca kesit penceresi ekler: r['s'], r['e'] (tam yayın saniyesi)."""
    import smart_cut
    bitis = sorted([b for _, b in mac.tek] + [b for _, b in mac.cerceve])
    sira = sorted(range(len(sonuc)), key=lambda i: sonuc[i]['t'])
    for n, i in enumerate(sira):
        r = sonuc[i]
        t = r['t']
        try:
            s, d = smart_cut.window(src, max(0.0, t - 12), 12, log=log)
        except Exception as e:
            log('akıllı pencere atlandı:', str(e)[-120:])
            s, d = max(0.0, t - 12), smart_cut.BASE_LEN
        e = s + d
        neden = []
        # 1) önceki tekrar / çoklu açı ekranı kesite girmesin
        once = [b for b in bitis if b < t - 2]
        if once and once[-1] + 1.5 > s:
            s = min(once[-1] + 1.5, t - MIN_GIRIS)
            neden.append('önceki tekrardan sonra')
        # 2) gol canlıda görünmedi (skorbord yok, tekrarla gösteriliyor): ilk mor geçişte bit
        if not _skorbord_var(mac, t):
            gec = [x for x in mac.gec if t + 2 < x < e]
            if gec:
                e = gec[0] - 0.6
                neden.append('tekrarla gösterilen gol, geçişte biter')
        # 3) sonraki golün girişine taşmasın
        if n + 1 < len(sira):
            sonraki = sonuc[sira[n + 1]]['t']
            if e > sonraki - MIN_GIRIS:
                e = max(t + 3, sonraki - MIN_GIRIS)
                neden.append('sonraki golden önce')
        if e - s < MIN_SURE:
            e = s + MIN_SURE
        r['s'], r['e'] = round(max(0.0, s), 2), round(e, 2)
        if neden:
            log(f'gol bulma modeli: {round(t)} sn kesit {r["s"]}-{r["e"]} ({", ".join(neden)})')
    return sonuc


def kayit_yolu(match_id):
    """Kesit pencerelerinin saklandığı dosya (goal_clips.cut_source okur)."""
    d = os.path.expanduser('~/Library/Application Support/LigMasasi/gol_bulma_modeli')
    os.makedirs(d, exist_ok=True)
    return os.path.join(d, f'{match_id}.json')
