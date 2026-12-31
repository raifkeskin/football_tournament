"""Önemli an PUANI (0–100) ve SEVİYE (yüksek / orta / düşük) — onay/ret geçmişinden öğrenir (0 TL).

Özellikler (her aday için): tekrar görüntüsü var mı, seyirci/spiker ses tepesi, spikerin kesit çevresindeki
olumlu (şut, kaleci, direk…) ve olumsuz (penaltı/VAR, duran top, gol, durma, pas) sözleri, öncesindeki
olumlu sözler, şut/kurtarış sözü sayısı, eski spiker puanı. Model: lojistik bağlanım (numpy).

Seviye eşikleri etiketlerden: YÜKSEK = puanı eşiğin üstündekilerin en az %95'i doğru (en az 8 örnek);
DÜŞÜK = eşiğin altındakilerin en çok %30'u doğru. Eşik bulunamazsa o seviye boş kalır (her şey orta).

Öğrenme: her taramada adayların özellikleri yerel dosyaya yazılır (ozellik/<maç>.json). Model, son eğitimden
sonra uygulamada yeni onay/ret varsa sonraki taramada (yoksa 7 günde bir) yeniden eğitilir: başlangıç verisi (taban_veri.json: kullanıcı etiketli 79 aday, 12-21/22) + sonraki
maçlarda kullanıcının onayı (reviewed_by dolu) = doğru, reddi = yanlış; otomatik onaylanıp 3 gün içinde
reddedilmeyen = doğru. Reddedilen türden kesitlerin puanı düşer, düşük seviyeye inenler (ayara göre) gelmez.

Sunucu ayarı (sürümsüz): app_settings.moments_auto_approve =
  {"yuksek": "oto"|"onay"|"gizle", "orta": …, "dusuk": …}   yoksa hepsi "onay" (eski kural).
  oto = video hazır olunca kendiliğinden onaylanır (approve_after_clip), onay = onay bekler, gizle = yazılmaz.

  python -m onemli_anlar_bul_model.puan egit     modeli şimdi yeniden eğitir, özetini yazar
"""
import json
import os
import time

import numpy as np

from . import kural

D = os.path.dirname(os.path.abspath(__file__))
TABAN = os.path.join(D, 'taban_veri.json')
YEREL = os.path.expanduser('~/Library/Application Support/LigMasasi/onemli_anlar_bul_model')
OZ_DIR = os.path.join(YEREL, 'ozellik')
MODEL = os.path.join(YEREL, 'puan_modeli.json')
YENILE = 7 * 86400
SEVIYE_DB = {'yuksek': 'high', 'orta': 'medium', 'dusuk': 'low'}
# Seviye sınırları (kullanıcı kararı 2026-12-25, uygulandı 12-26): puan ≥85 YÜKSEK, 70-85 ORTA, <70 DÜŞÜK.
# Eskiden sınırlar eğitimde hesaplanıyordu (yüksek ~96); şimdi sabit. Yüksek = oto mu onay mı sunucu ayarında
# (moments_auto_approve; 12-26 kullanıcı: puan güvenilir olana kadar yüksek de onay bekler).
ESIK_YUKSEK, ESIK_DUSUK = 0.85, 0.70
# Sil nedeni (match_clips.reject_reason) 'wrong_clip' = an doğru, kesit yanlış yerde: puan eğitimine girmez.
EGITIM_DISI_NEDEN = ('wrong_clip',)
VARSAYILAN_AYAR = {'yuksek': 'onay', 'orta': 'onay', 'dusuk': 'onay'}

G = {
    'pos': ['şut', 'şunu', 'vurdu', 'vuruşu', 'vuruşunu', 'kafa', 'kaleye', 'üstten', 'yandan', 'farkla', 'auta', 'direk',
            'direkten', 'çerçeve', 'kaleci', 'kurtar', 'uzan', 'çıkart', 'karşıladı', 'parmak', 'gol pozisyonu',
            'karşı karşıya', 'kaçtı', 'kaçıyor', 'tehlikeli', 'yaklaştı', 'köşe', 'korner', 'kokladı', 'çizgi'],
    'penalti': ['penaltı', 'beyaz nokta', 'vardan', 'varda', "var'", 'var kontrol', 'var incele', 'var oda', 'monitör'],
    'duran': ['baraj', 'serbest', 'frikik', 'kararı'],
    'gol': ['golü', 'golle', 'gol oldu', 'santra', 'golünü'],
    'durma': ['sakat', 'sağlık', 'yerde kaldı', 'itiraz', 'tartış', 'ofsayt', 'değişiklik', 'oyundan', 'oyuna gir', 'kenara'],
    'pas': ['pas', 'paslar', 'geri', 'orta alan', 'orta saha', 'taç', 'trafik'],
}
ADLAR = ['tekrar', 'ses_tepe', 'pos', 'penalti', 'duran', 'gol', 'durma', 'pas', 'once_pos', 'sut', 'kurtaris', 'kural_puan']


def _say(kel, a, b):
    m = ' '.join(w for (x, y, w) in kel if a <= x <= b).lower()
    for g in kural.GURULTU:
        m = m.replace(g, '')
    t = m.replace('.', ' ').replace(',', ' ').split()
    return {k: sum(m.count(w) if ' ' in w else sum(1 for x in t if x.startswith(w)) for w in ws) for k, ws in G.items()}


def ses_tepeleri(rms):
    """Ses tepe dizisi (2 kare/sn): kısa ortalama / uzun ortalama (adaylar() ile aynı)."""
    sm = np.convolve(rms, np.ones(4) / 4, mode='same')
    return sm / (np.convolve(rms, np.ones(120) / 120, mode='same') + 1)


def ses_tepe(sk, t):
    a, b = max(0, int((t - 6) * 2)), int((t + 4) * 2)
    return float(sk[a:b].max()) if b > a and a < len(sk) else 0.0


def ozellik(c, kel, tepe):
    """c: {'s','e','t','kaynak'}; kel: [(baş, son, kelime)] video sn; tepe: ses_tepe. → sözlük (ADLAR)."""
    s, e, t = c['s'], c['e'], c['t']
    yak, once = _say(kel, s - 2, e + 8), _say(kel, t - 20, s - 2)
    x = {'tekrar': 1.0 if c.get('kaynak') == 'tekrar' else 0.0, 'ses_tepe': min(float(tepe), 6.0)}
    x.update({k: float(v) for k, v in yak.items()})
    x['once_pos'] = float(once['pos'])
    x['sut'] = float(len(kural.zamanlar(kel, s - 1, e + 3, kural.SUT)))
    x['kurtaris'] = float(sum(kural.metin(kel, s - 1, e + 6).count(k) for k in kural.GUCLU_KURTARIS))
    x['kural_puan'] = float(kural.puan(' '.join(w for (a, b, w) in kel if t - 12 <= a <= t + 30)))
    return x


def _vek(x):
    v = np.array([x[k] for k in ADLAR], float)
    v[2:] = np.log1p(np.maximum(v[2:], -0.9))       # sayılar: azalan getiri
    return v


# --- model ----------------------------------------------------------------------------

def _fit(X, y, w, lam=1.0, it=3000, lr=0.1):
    mu, sd = X.mean(0), X.std(0) + 1e-6
    Z = (X - mu) / sd
    b, c = np.zeros(X.shape[1]), 0.0
    for _ in range(it):
        p = 1 / (1 + np.exp(-(Z @ b + c)))
        g = (p - y) * w
        b -= lr * (Z.T @ g / w.sum() + lam * b / len(y))
        c -= lr * g.sum() / w.sum()
    return {'mu': mu.tolist(), 'sd': sd.tolist(), 'b': b.tolist(), 'c': float(c)}


def _olasilik(m, X):
    Z = (np.atleast_2d(X) - np.array(m['mu'])) / np.array(m['sd'])
    return 1 / (1 + np.exp(-(Z @ np.array(m['b']) + m['c'])))


def _esikler(p, y, hedef_y=0.95, hedef_d=0.30, en_az_y=8, en_az_d=5):
    """p: olasılıklar (çapraz doğrulama), y: etiket (0/0.5/1). → (yüksek_eşik, düşük_eşik) 0–1."""
    o = np.argsort(-p)
    ys, ps = y[o], p[o]
    yuksek = 1.01
    for k in range(en_az_y, len(ps) + 1):                # en geniş kesinliği ≥ hedef olan üst grup
        if ys[:k].mean() >= hedef_y and (k == len(ps) or ps[k - 1] > ps[k]):
            yuksek = float(ps[k - 1])
    dusuk = 0.0
    for k in range(en_az_d, len(ps) + 1):                # en geniş kesinliği ≤ hedef olan alt grup
        alt = ys[len(ys) - k:]
        if alt.mean() <= hedef_d and (k == len(ps) or ps[len(ps) - k] < ps[len(ps) - k - 1]):
            dusuk = float(ps[len(ps) - k]) + 1e-9
    return yuksek, min(dusuk, yuksek)


def _veri(log=print):
    """[(özellik sözlüğü, etiket, ağırlık, karar)] — taban + uygulamadaki onay/ret."""
    out = []
    for r in json.load(open(TABAN)):
        out.append((r['x'], float(r['etiket']), 1.0, r['karar']))
    if not os.path.isdir(OZ_DIR):
        return out
    dosyalar = {f[:-5]: os.path.join(OZ_DIR, f) for f in os.listdir(OZ_DIR) if f.endswith('.json')}
    if not dosyalar:
        return out
    import goal_clips as g
    ids = ','.join(g.q(m) for m in dosyalar)
    try:
        db = json.loads(g.psql(
            "select coalesce(json_agg(json_build_array(match_id, start_sec, status, reviewed_by is not null, "
            "extract(epoch from now() - created_at), review_label, reject_reason)), '[]') from public.match_clips "
            f"where kind <> 'goal' and source = 'ai' and match_id::text in ({ids})") or '[]')
    except Exception as e:
        log('etiketler okunamadı:', str(e)[-150:])
        return out
    durum = {(m, int(s)): (st, insan, yas, et, ned) for m, s, st, insan, yas, et, ned in db}
    eklenen = 0
    for mid, p in dosyalar.items():
        try:
            oz = json.load(open(p))
        except (OSError, ValueError):
            continue
        for st, r in oz.items():
            d = durum.get((mid, int(st)))
            if not d or r.get('kirmizi') or r.get('v2'):     # v2 anları kendi öğrenicisinde
                continue
            s, insan, yas, etiket, neden = d
            if s == 'rejected' and neden in EGITIM_DISI_NEDEN:
                continue
            if s == 'rejected':
                et = 0.0
            elif s == 'pending' and etiket == 'unsure':
                et = 0.5                                   # Belirsiz: yarım etiket (12-26)
            elif s == 'approved' and (insan or (r.get('oto') and yas > 3 * 86400)):
                et = 1.0
            else:
                continue
            out.append((r['x'], et, 1.0, 1))
            eklenen += 1
    log(f'puan modeli: {len(out) - eklenen} taban + {eklenen} uygulama etiketi')
    return out


def egit(log=print):
    veri = _veri(log)
    X = np.array([_vek(x) for x, _, _, _ in veri])
    y = np.array([e for _, e, _, _ in veri])
    w = np.array([a for _, _, a, _ in veri])
    k = np.array([kr for _, _, _, kr in veri])
    cv = np.zeros(len(y))
    kat = np.arange(len(y)) % 10                           # 10 katlı çapraz doğrulama
    for f in range(10):
        tr = kat != f
        cv[~tr] = _olasilik(_fit(X[tr], y[tr], w[tr]), X[~tr])
    sec = k == 1                                           # tarama yalnız karar=1 adayları yazar
    hy, hd = _esikler(cv[sec], y[sec])                    # bilgi: eğitimin önereceği sınırlar
    yuksek, dusuk = ESIK_YUKSEK, ESIK_DUSUK
    m = _fit(X, y, w)
    m.update({'yuksek': yuksek, 'dusuk': dusuk, 'hesaplanan': [hy, hd], 'n': int(len(y)), 'n_karar': int(sec.sum()),
              'egitim': int(time.time()), 'adlar': ADLAR})
    ys, ps = y[sec], cv[sec]
    for ad, maske in (('yüksek', ps >= yuksek), ('orta', (ps < yuksek) & (ps >= dusuk)), ('düşük', ps < dusuk)):
        m['olcum_' + ad] = [int(maske.sum()), round(float(ys[maske].mean()), 3) if maske.any() else None]
    os.makedirs(YEREL, exist_ok=True)
    json.dump(m, open(MODEL + '.tmp', 'w'))
    os.replace(MODEL + '.tmp', MODEL)
    log('puan modeli eğitildi: ' + ', '.join(f"{a} {m['olcum_' + a][0]} an (%{round(100 * m['olcum_' + a][1]) if m['olcum_' + a][1] is not None else '-'} doğru)"
                                            for a in ('yüksek', 'orta', 'düşük')))
    return m


def _son_karar():
    """Önemli anlarda en son onay/ret zamanı (epoch) ya da 0."""
    try:
        import goal_clips as g
        return float(g.psql("select coalesce(extract(epoch from max(reviewed_at)), 0) from public.match_clips "
                            "where kind <> 'goal' and source = 'ai' and reviewed_at is not null").strip() or 0)
    except Exception:
        return 0.0


def model(log=print):
    """Kayıtlı model; eskiyse yeniden eğitilir. Kullanıcı 2026-12-25: maç günü sonunda verilen onay/ret
    yanıtlarıyla yenilensin → son eğitimden sonra yeni bir onay/ret varsa sonraki taramada (bir sonraki
    maçtan önce) yeniden eğitilir; yoksa en geç YENILE'de bir (otomatik onayların 3 günlük etiketi)."""
    try:
        m = json.load(open(MODEL))
        if (time.time() - m.get('egitim', 0) < YENILE and m.get('adlar') == ADLAR
                and _son_karar() <= m.get('egitim', 0)):
            return m
        log('puan modeli: yeni onay/ret yanıtları var, yeniden eğitiliyor')
    except (OSError, ValueError):
        pass
    try:
        return egit(log)
    except Exception as e:
        log('puan modeli eğitilemedi:', str(e)[-200:])
        return None


def puanla(m, x):
    """→ (puan 0–100, seviye 'yuksek'|'orta'|'dusuk')"""
    if not m:
        return None, 'orta'
    pu = round(100 * float(_olasilik(m, _vek(x))[0]))   # seviye görünen yüzdeye göre (%85 = yüksek)
    return pu, seviye(pu)


def seviye(pu):
    return 'yuksek' if pu >= round(100 * ESIK_YUKSEK) else 'dusuk' if pu < round(100 * ESIK_DUSUK) else 'orta'


def ayar(log=print):
    import goal_clips as g
    try:
        v = json.loads(g.psql("select value from public.app_settings where key = 'moments_auto_approve'") or 'null')
    except Exception as e:
        log('onay ayarı okunamadı (hepsi onay bekler):', str(e)[-150:])
        v = None
    a = dict(VARSAYILAN_AYAR)
    if isinstance(v, dict):
        a.update({k: x for k, x in v.items() if k in a and x in ('oto', 'onay', 'gizle')})
    return a


def kaydet(match_id, kayitlar):
    """{start_sec: {'x', 'puan', 'seviye', 'oto', 'kirmizi'?}} — sonraki eğitimin etiket eşleşmesi için."""
    os.makedirs(OZ_DIR, exist_ok=True)
    p = os.path.join(OZ_DIR, f'{match_id}.json')
    json.dump(kayitlar, open(p + '.tmp', 'w'))
    os.replace(p + '.tmp', p)


if __name__ == '__main__':
    import sys
    sys.path.insert(0, os.path.dirname(D))
    egit()
