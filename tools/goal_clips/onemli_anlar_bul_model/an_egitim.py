"""ÖNEMLİ AN MODELİ v2 — HAFTALIK OTOMATİK EĞİTİM (kullanıcı 2026-12-31: "doğruluğumuz arttıysa otomatik canlıya").

Yalnız AĞIRLIKLAR öğrenilir; işaretler/kurallar (yeni_model.py) elle değişir ve kullanıcıya söylenir.
  Veri  : taban_v2.json (an95: 10 maç, kare kare etiketli) + uygulamadaki kararlar (v2 anları: insan onayı = 1,
          reddedilen = 0; 'yanlış kesit' reddi ve Belirsiz eğitime girmez). Özellikler maç taramasında
          ~/Library/Application Support/LigMasasi/onemli_anlar_bul_model/ozellik/<maç>.json'a yazılır (v2x).
  Ölçüm : yalnız uygulamadan gelen maçlar (eğitimde görülmemiş gerçek maçlar), maç dışarıda bırakarak:
          aday = her maç, o maç hariç tüm veriyle eğitilir. Şimdiki ağırlık aynı maçlarda ölçülür.
  Karar : aday F1 ≥ şimdiki F1 + 0.01 VE 'emin' kademesinin doğruluğu düşmüyor (≥ şimdiki − 0.02, en az %90)
          VE en az MIN_MAC maç / MIN_KARAR karar → yeni ağırlık (tüm veriyle) yerel dosyaya yazılır
          (yeni_model.AGIRLIK_YEREL; bir sonraki taramadan itibaren geçerli), adminlere Telegram.
          Aksi hâlde şimdiki kalır (yine Telegram'la kısa rapor).
Canlı kayıt sürerken çalışmaz. launchd com.ligmasasi.an-egitim (Pazartesi 05:00).
    python -m onemli_anlar_bul_model.an_egitim [--kuru]
"""
import json
import os
import subprocess
import sys
import time

import numpy as np

D = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(D))

from onemli_anlar_bul_model import yeni_model as Y  # noqa: E402

YEREL = os.path.expanduser('~/Library/Application Support/LigMasasi/onemli_anlar_bul_model')
OZ_DIR = os.path.join(YEREL, 'ozellik')
GECMIS = os.path.join(YEREL, 'an_egitim_gecmis.jsonl')
L2 = 3.0
MIN_MAC, MIN_KARAR = 3, 25
DISI = ('wrong_clip',)


def log(*a):
    print(time.strftime('%F %T'), 'an eğitimi:', *a, flush=True)


def egit(X, Y_, l2=L2, it=50):
    """an95/kod/ogren.egit ile aynı: Newton (IRLS) + L2, sabit terim cezasız, olumlu sınıf ağırlıklı."""
    A = np.hstack([X, np.ones((len(X), 1))])
    w = np.zeros(A.shape[1])
    cw = np.where(Y_ == 1, max(1.0, (Y_ == 0).sum() / max(1, (Y_ == 1).sum())) ** 0.5, 1.0)
    R = l2 * np.eye(A.shape[1]); R[-1, -1] = 0
    for _ in range(it):
        p = 1 / (1 + np.exp(-A @ w))
        g = A.T @ (cw * (p - Y_)) + R @ w
        H = A.T @ (A * (cw * p * (1 - p))[:, None]) + R + 1e-6 * np.eye(A.shape[1])
        d = np.linalg.solve(H, g)
        w -= d
        if np.abs(d).max() < 1e-7:
            break
    return w


def olasilik(w, X):
    return 1 / (1 + np.exp(-(np.hstack([X, np.ones((len(X), 1))]) @ w)))


def taban():
    t = json.load(open(os.path.join(D, 'taban_v2.json')))
    assert t['ozellik'] == Y.OZ
    return [(r['mac'], r['v'], float(r['y']), None) for r in t['ornek']]


def uygulama(g):
    """[(maç, vektör, etiket, v2x)] — uygulamada insan kararı verilmiş v2 anları."""
    if not os.path.isdir(OZ_DIR):
        return []
    dos = {f[:-5]: os.path.join(OZ_DIR, f) for f in os.listdir(OZ_DIR) if f.endswith('.json')}
    if not dos:
        return []
    ids = ','.join(g.q(m) for m in dos)
    db = json.loads(g.psql(
        "select coalesce(json_agg(json_build_array(match_id, start_sec, status, reviewed_by is not null, review_label, "
        "reject_reason)), '[]') from public.match_clips where kind not in ('goal', 'red') and source = 'ai' "
        f"and match_id::text in ({ids})") or '[]')
    durum = {(m, int(s)): (st, insan, et, ned) for m, s, st, insan, et, ned in db}
    out = []
    for mid, p in dos.items():
        try:
            oz = json.load(open(p))
        except (OSError, ValueError):
            continue
        for st, r in oz.items():
            if not r.get('v2') or not r.get('v2x'):
                continue
            d = durum.get((mid, int(st)))
            if not d:
                continue
            s, insan, et, ned = d
            if et == 'unsure' or not insan:
                continue
            if s == 'approved':
                y = 1.0
            elif s == 'rejected' and ned not in DISI:
                y = 0.0
            else:
                continue
            out.append((mid, Y.vektor(r['v2x']), y, r['v2x']))
    return out


def olc(w, ornek):
    """eşik 0.5'te doğruluk/yakalama/F1 (etiketli adaylar üstünde) + 'emin' kademesinin doğruluğu."""
    if not ornek:
        return None
    X = np.array([o[1] for o in ornek], float)
    y = np.array([o[2] for o in ornek])
    p = olasilik(w, X)
    sec = p >= 0.5
    tp = float((sec & (y == 1)).sum())
    dog = tp / max(1, sec.sum())
    yak = tp / max(1, (y == 1).sum())
    f1 = 2 * dog * yak / max(1e-9, dog + yak)
    emin = [bool(o[2]) for o, q in zip(ornek, p) if o[3] is not None and Y.kademe(o[3], q) == 'yuksek']
    return {'dogruluk': round(dog, 3), 'yakalama': round(yak, 3), 'f1': round(f1, 3),
            'emin_n': len(emin), 'emin_dogruluk': round(sum(emin) / len(emin), 3) if emin else None, 'n': len(ornek)}


def calistir(kuru=False):
    import goal_clips as g
    if subprocess.run(['pgrep', '-f', 'canli_gol.py --mac'], capture_output=True).returncode == 0:
        log('canlı kayıt sürüyor; bu hafta atlandı')
        return
    tb, uy = taban(), uygulama(g)
    maclar = sorted({o[0] for o in uy})
    log(f'veri: taban {len(tb)} örnek, uygulama {len(uy)} karar / {len(maclar)} maç')
    simdiki = np.array(Y.agirlik()['agirlik'], float)
    if len(maclar) < MIN_MAC or len(uy) < MIN_KARAR:
        log(f'yetersiz uygulama verisi (en az {MIN_MAC} maç, {MIN_KARAR} karar); şimdiki ağırlık kalır')
        return _kaydet({'karar': 'yetersiz', 'maclar': len(maclar), 'karar_sayisi': len(uy)}, kuru)
    # maç dışarıda: aday ağırlığın her maçtaki olasılıkları
    tahmin = []
    for m in maclar:
        egitim = tb + [o for o in uy if o[0] != m]
        w = egit(np.array([o[1] for o in egitim], float), np.array([o[2] for o in egitim]))
        test = [o for o in uy if o[0] == m]
        tahmin += [(o, float(q)) for o, q in zip(test, olasilik(w, np.array([o[1] for o in test], float)))]
    # aday ölçümü: tahmin edilen olasılıklarla (olc'nin eşdeğeri)
    y = np.array([o[2] for o, _ in tahmin]); p = np.array([q for _, q in tahmin])
    sec = p >= 0.5
    tp = float((sec & (y == 1)).sum()); dog = tp / max(1, sec.sum()); yak = tp / max(1, (y == 1).sum())
    emin = [bool(o[2]) for o, q in tahmin if Y.kademe(o[3], q) == 'yuksek']
    aday = {'dogruluk': round(dog, 3), 'yakalama': round(yak, 3), 'f1': round(2 * dog * yak / max(1e-9, dog + yak), 3),
            'emin_n': len(emin), 'emin_dogruluk': round(sum(emin) / len(emin), 3) if emin else None, 'n': len(tahmin)}
    simdi = olc(simdiki, uy)
    log('şimdiki:', simdi, '· aday (maç dışarıda):', aday)
    ed_s, ed_a = simdi.get('emin_dogruluk') or 0.0, aday.get('emin_dogruluk')
    iyi = (aday['f1'] >= simdi['f1'] + 0.01 and (ed_a is None or (ed_a >= ed_s - 0.02 and ed_a >= 0.90)))
    kayit = {'simdiki': simdi, 'aday': aday, 'maclar': len(maclar), 'karar_sayisi': len(uy)}
    if not iyi:
        log('aday daha iyi değil; şimdiki ağırlık kalır')
        _bildir(g, f"⭐ Önemli an modeli haftalık eğitim\nŞimdiki model kaldı (aday daha iyi değil).\n"
                   f"Şimdiki F1 %{round(100 * simdi['f1'])}, aday %{round(100 * aday['f1'])} "
                   f"({len(uy)} karar, {len(maclar)} maç).", kuru)
        return _kaydet(dict(kayit, karar='kaldi'), kuru)
    hepsi = tb + uy
    w = egit(np.array([o[1] for o in hepsi], float), np.array([o[2] for o in hepsi]))
    yeni = {'ozellik': Y.OZ, 'agirlik': [round(float(a), 4) for a in w], 'l2': L2, 'esik': 0.5,
            'ornek': len(hepsi), 'olumlu': int(sum(o[2] for o in hepsi)), 'tarih': time.strftime('%F %T'),
            'olcum': kayit}
    if not kuru:
        os.makedirs(YEREL, exist_ok=True)
        if os.path.exists(Y.AGIRLIK_YEREL):
            os.replace(Y.AGIRLIK_YEREL, Y.AGIRLIK_YEREL + '.onceki')
        json.dump(yeni, open(Y.AGIRLIK_YEREL + '.tmp', 'w'), ensure_ascii=False, indent=1)
        os.replace(Y.AGIRLIK_YEREL + '.tmp', Y.AGIRLIK_YEREL)
    log('YENİ AĞIRLIK yazıldı' + (' (kuru: yazılmadı)' if kuru else ''))
    _bildir(g, f"⭐ Önemli an modeli güncellendi (haftalık eğitim)\n"
               f"F1 %{round(100 * simdi['f1'])} → %{round(100 * aday['f1'])}, doğruluk %{round(100 * simdi['dogruluk'])} → "
               f"%{round(100 * aday['dogruluk'])}, yakalama %{round(100 * simdi['yakalama'])} → %{round(100 * aday['yakalama'])}\n"
               f"{len(uy)} uygulama kararı, {len(maclar)} maç. Bir sonraki taramadan itibaren geçerli.\n"
               f"Geri almak: {Y.AGIRLIK_YEREL}.onceki", kuru)
    return _kaydet(dict(kayit, karar='guncellendi'), kuru)


def _bildir(g, metin, kuru):
    if kuru:
        log('Telegram (kuru):', metin.replace('\n', ' | '))
        return
    try:
        g.psql("select public.telegram_notify(array(select user_id from public.admins where user_id is not null), "
               f"{g.q(metin)})")
    except Exception as e:
        log('Telegram gönderilemedi:', str(e)[-150:])


def _kaydet(kayit, kuru):
    if not kuru:
        os.makedirs(YEREL, exist_ok=True)
        with open(GECMIS, 'a') as f:
            f.write(json.dumps(dict(kayit, tarih=time.strftime('%F %T')), ensure_ascii=False) + '\n')
    return kayit


if __name__ == '__main__':
    calistir(kuru='--kuru' in sys.argv)
