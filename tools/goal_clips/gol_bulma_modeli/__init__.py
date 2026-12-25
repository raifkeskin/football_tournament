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

from . import sinyal
from .model import Mac

MIN_GIRIS = 5.0      # gol öncesi en kısa giriş (sn)
MIN_SURE = 6.0       # en kısa kesit (sn)


def golleri_bul(src, goller, klasor, onek='', log=print):
    """goller: [{'dk': skorbord dakikası, 'taraf': 'ev'|'dep'}] (kendi kalesine gol
    için taraf golün yazıldığı takım). -> aynı sırada [{'t', 'kanit', 's', 'e'}]
    ya da None (bu yayında model kullanılamaz)."""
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
    sonuc = mac.bul_hepsi(goller)
    if any(r.get('t') is None for r in sonuc):
        log('gol bulma modeli: bulunamayan gol var:', [g['dk'] for g, r in zip(goller, sonuc) if r.get('t') is None])
        return None
    pencereler(mac, sonuc, src, log)
    return sonuc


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
