"""ÖNEMLİ ANLAR BUL MODELİ (0 TL, Gemini yok) — maç sonrası, bilgisayardaki tam yayından.

Önemli an = kaleye tehlikeli şut, karşı karşıya, kaleci kurtarışı, çizgiden çıkarma (kullanıcı tanımı)
ve kırmızı kart (uygulamaya girilen olaydan; spikerin canlıda "kırmızı kart" dediği an, 12-22).
Alınmaz: penaltı/VAR, faul, ofsayt, duran top hazırlığı, gol pozisyonu, sakatlık, tartışma, değişiklik.

1. Adaylar (gol bulma modelinin sinyalleri): gole ait olmayan tekrarlar (tekrar öncesindeki canlı an)
   ve spiker ses tepeleri. Gol anının -15/+10 sn'si ve tekrar bölümleri aday olmaz.
2. Spiker sesi yerel Whisper ile kelime zamanlarıyla yazıya dökülür (spiker_yazi.py, ayrı ortam).
3. kural.py: ön eleme (spiker puanı) + zamana duyarlı karar (şut sözü / olumsuz söz).
4. Tür (kurtarış / direk / kaçan) spikerin sözünden; oyuncu spikerin söylediği isimden (kadroyla
   eşleşme), kurtarışta kaleci (kaleci mevkii ya da 1 numara).
5. Puan (puan.py, onay/ret geçmişinden öğrenir) → seviye yüksek/orta/düşük; sunucu ayarı
   app_settings.moments_auto_approve seviye başına oto (MP4 hazır olunca onay) / onay / gizle. Kesit penceresi kayıt
   dosyasına (goal_clips.cut_source MP4'ü bu pencereden keser: tekrar kesite girmez).
Açma: LOCAL_MOMENTS_SCAN=1 (fast_scan._scan_moments). Ölçüm: yeni maçta %89 kesinlik, Gemini'nin
5 şut anından 4'ü + 4 fazla onaylı an (2026-12-22).
"""
import difflib
import json
import os
import subprocess
import tempfile

import numpy as np

from . import atak_sonu, kural, puan as puanlama

D = os.path.dirname(os.path.abspath(__file__))
WHISPER_PY = os.environ.get('WHISPER_PY', os.path.expanduser('~/football_tournament_model_data/vlm-venv/bin/python'))
FPS = 2
SES_ESIK = 1.8
GOL_KORUMA = (-15, 10)       # gol anının 15 sn öncesi / 10 sn sonrası aday olmaz
ACIKLAMA = {'save': 'Kaleci kurtarışı', 'post': 'Direkten dönen şut', 'miss': 'Kaleye tehlikeli şut'}
# 2026-12-31 (kullanıcı): yeni önemli an modeli (yeni_model.py, an95) canlıda; hata olursa eski kural modeli
# (otomatik onaysız) devreye girer. Geri dönmek: MOMENTS_MODEL=v1 ya da uretime_al.sh --geri.
MODEL = os.environ.get('MOMENTS_MODEL', 'v2')
SOZ_PENCERE = 60.0           # v2: bölüm/maç spiker dökümü bu uzunlukta pencerelerle (canlı döküm ya da Whisper)


def kayit_yolu(match_id):
    """Önemli an kesit pencereleri {start_sec: [s, e]} (goal_clips.cut_source okur)."""
    d = os.path.expanduser('~/Library/Application Support/LigMasasi/onemli_anlar_bul_model')
    os.makedirs(d, exist_ok=True)
    return os.path.join(d, f'{match_id}.json')


def adaylar(mac, yakin_gol):
    out = []
    for e in mac.eslesme:                       # (A) gol dışı tekrarlar: tekrar öncesindeki canlı an
        t = e[3] - 2
        if any(e[2] + 0.5 < g < e[3] - 0.5 for g in mac.gec):
            continue                            # "canlı" aralık aslında önceki pozisyonun yeniden gösterimi
        if not yakin_gol(t):
            out.append({'t': t, 'kaynak': 'tekrar', 'ls': e[2], 'le': e[3]})
    r = mac.rms                                 # (B) spiker ses tepeleri (yerel en büyük, 20 sn aralık)
    sm = np.convolve(r, np.ones(4) / 4, mode='same')
    sk = sm / (np.convolve(r, np.ones(120) / 120, mode='same') + 1)
    for i in range(2, len(sk) - 2):
        if sk[i] < SES_ESIK or sk[i] != sk[max(0, i - 40):i + 40].max():
            continue
        t = i / FPS
        if mac.tekrarda(t, 2) or yakin_gol(t) or any(abs(t - o['t']) < 12 for o in out):
            continue
        out.append({'t': t, 'kaynak': 'ses'})
    return sorted(out, key=lambda o: o['t'])


def pencere(a, gec):
    """Kesit: canlı andan, tekrar geçişinden önce biter; içinde geçiş olmaz (14 sn)."""
    t = a['t']
    e = a['le'] + 2 if a['kaynak'] == 'tekrar' else t + 4
    nx = [g for g in gec if g > t - 3]
    if nx:
        e = min(e, nx[0] - 0.5)
    e -= 0.8
    s = e - 14
    once = [g for g in gec if g < e - 3]
    if once:
        s = max(s, once[-1] + 1.5)
    return (round(s, 1), round(e, 1)) if e - s >= 5 else None


# Şut kesitin başına düşmesin (kullanıcı 2026-12-24, Boğaziçi-Sivas 22'): ses adayında
# pencere ses tepesine göre kurulur, şut ondan ~10 sn önce olabilir. Kesitte ilk şut sözü
# GIRIS_MIN sn'den erken geliyorsa kesit şut sözünden GIRIS_ONCE sn önce başlar (önceki
# tekrar/geçişten sonra), en çok GIRIS_UZUN sn.
GIRIS_MIN, GIRIS_ONCE, GIRIS_UZUN = 6.0, 10.0, 20.0


def giris_hizala(a, kel, gec):
    z = kural.zamanlar(kel, a['s'] - 1, a['e'] + 3, kural.SUT_AN)
    if not z or min(z) - a['s'] >= GIRIS_MIN:
        return
    w = min(z)
    s = w - GIRIS_ONCE
    once = [g for g in gec if g < w - 3]
    if once:
        s = max(s, once[-1] + 1.5)
    if s < a['s'] - 0.5:
        a['s'] = round(s, 1)
        a['e'] = round(min(a['e'], s + GIRIS_UZUN), 1)


# --- kırmızı kart: uygulamaya girilen olaydan ------------------------------------------
# Olayın dakikası (uygulama saati) çevresinde spikerin CANLIDA ilk "kırmızı kart" dediği an
# bulunur; kesit o sözün 12 sn öncesi - 14 sn sonrası (tekrara girmez). Duyulmazsa an yazılmaz.
KK_ARA = (-150, 90)          # dakikanın sonundan (ms._clock) yazıya dökülecek aralık
KK_ONCE, KK_SONRA = 12, 14
KK_AYNI = 90                 # bu kadar yakın kırmızı kartlar tek pozisyon (aynı kesit)


def kk_sozleri(kel, mac):
    """Canlıda (tekrar dışı) "kırmızı kart" denen saniyeler."""
    out = []
    for i, (x, y, w) in enumerate(kel):
        k = _n(w)
        if not k.startswith('kırmızı') or mac.tekrarda(x, 1):
            continue
        yakin = [_n(kel[j][2]) for j in range(max(0, i - 3), min(len(kel), i + 4)) if j != i]
        if 'kart' in k or any(z.startswith('kart') for z in yakin):
            out.append(x)
    return out


def kk_pencere(k, gec):
    e = k + KK_SONRA
    nx = [g for g in gec if g > k - 1]
    if nx:
        e = min(e, nx[0] - 0.5)
    s = e - (KK_ONCE + KK_SONRA)
    once = [g for g in gec if g < k - 1]
    if once:
        s = max(s, once[-1] + 1.5)
    return round(s, 1), round(e, 1)


def kirmizi_kartlar(olaylar, kel_hepsi, mac, log=print):
    """olaylar: ms._events (red_card) + 'c' (ms._clock); kel_hepsi: her olayın yazıya dökümü.
    -> [(olay, s, e)]; duyulmayan olay atlanır."""
    gec = sorted(mac.gec)
    out = []
    for ev, kel in zip(olaylar, kel_hepsi):
        once = [o for o in out if abs(o[0]['c'] - ev['c']) <= KK_AYNI]
        if once:                                   # aynı pozisyonda ikinci oyuncu: aynı kesit
            out.append((ev, once[0][1], once[0][2]))
            continue
        soz = kk_sozleri(kel, mac)
        sec = [x for x in soz if x >= ev['c'] - 90] or soz
        if not sec:
            log(f"kırmızı kart {ev['minute']}' ({ev.get('player') or ''}): yayında duyulmadı, atlandı")
            continue
        s, e = kk_pencere(sec[0], gec)
        out.append((ev, s, e))
    return out


def yaziya_dok(src, pencereler, log=print):
    if not pencereler:
        return []
    with tempfile.TemporaryDirectory() as tmp:
        pj, oj = os.path.join(tmp, 'p.json'), os.path.join(tmp, 'o.json')
        json.dump(pencereler, open(pj, 'w'))
        r = subprocess.run([WHISPER_PY, os.path.join(D, 'spiker_yazi.py'), src, pj, oj],
                           capture_output=True, text=True, timeout=3 * 3600)
        if r.returncode != 0:
            raise RuntimeError('spiker yazıya dökülemedi: ' + (r.stderr or '')[-300:])
        return json.load(open(oj))


# --- oyuncu: spikerin söylediği isim ---------------------------------------------

def _n(w):
    w = (w or '').replace('İ', 'i').replace('I', 'ı').lower()
    w = w.split("'")[0].split('’')[0]
    return ''.join(ch for ch in w if ch.isalpha())


def _benzer(a, b):
    return a == b or (len(a) >= 4 and len(b) >= 4 and difflib.SequenceMatcher(None, a, b).ratio() >= 0.85)


def _anilanlar(kel, a, b, kadro):
    """[(saniye, oyuncu, önceki kelime)]: kadroda TEK oyuncuya uyan isimler (ad ya da soyad)."""
    w = [(x, _n(k)) for (x, y, k) in kel if a <= x <= b]
    out = []
    for i, (x, k) in enumerate(w):
        if len(k) < 3:
            continue
        c = [p for p in kadro if any(_benzer(k, t) for t in p['tok'])]
        if len(c) > 1 and i + 1 < len(w):          # aynı ad: sonraki kelime soyadıysa ayırır
            c2 = [p for p in c if any(_benzer(w[i + 1][1], t) for t in p['tok'])]
            c = c2 if len(c2) == 1 else c
        if len(c) == 1:
            out.append((x, c[0], w[i - 1][1] if i else ''))
    return out


def oyuncu(kel, s, e, tur, kadro, kaleci):
    """-> (player_id, team_id) ya da (None, None)."""
    an = _anilanlar(kel, s - 2, e + 6 + kural.SPK_EK, kadro)
    if tur == 'save':
        for x, p, once in an:
            if p['kaleci'] or once == 'kaleci':
                return p['player_id'], p['team_id']
        for x, p, _ in an:                          # şutu atan anıldı: rakip takımın kalecisi
            for tid, gk in kaleci.items():
                if tid != p['team_id'] and gk:
                    return gk['player_id'], tid
        return None, None
    sut = [p for x, p, _ in an if x <= e + 2 and not p['kaleci']]
    return (sut[-1]['player_id'], sut[-1]['team_id']) if sut else (None, None)


def _kadro(g, m):
    raw = g.psql(f"""
select coalesce(json_agg(x), '[]') from (
  select r.player_id, r.team_id, r.jersey_number as no, p.name, p.surname, coalesce(p.main_position, '') as pos,
         (r.is_starting and r.pos_x = 0) as esame_kaleci
    from public.match_rosters r join public.players p on p.id = r.player_id
   where r.match_id = {g.q(m['id'])}) x""")
    kadro = json.loads(raw or '[]')
    for p in kadro:
        p['tok'] = [t for t in (_n(x) for x in f"{p.get('name') or ''} {p.get('surname') or ''}".split()) if len(t) >= 3]
        # Esamede kaleci olarak girilen (ilk 11, pos_x = 0) da kaleci (2026-12-27 BMR: mevkii boştu)
        p['kaleci'] = bool(p.get('esame_kaleci')) or 'kaleci' in _n(p['pos']) or p['pos'].lower().startswith('gk')
    kaleci = {}
    for tid in (m['home_team_id'], m['away_team_id']):
        t = [p for p in kadro if p['team_id'] == tid]
        gk = ([p for p in t if p.get('esame_kaleci')] or [p for p in t if p['kaleci']]
              or [p for p in t if p.get('no') == 1])
        kaleci[tid] = gk[0] if len(gk) == 1 else None
        if kaleci[tid]:
            kaleci[tid]['kaleci'] = True
    return kadro, kaleci


# --- tarama -------------------------------------------------------------------------

def baglam(g, ms, m, log=print):
    """Taramanın maça bağlı sabitleri: kadro, kaleciler, an türleri, puan modeli, sunucu ayarı."""
    kadro, kaleci = _kadro(g, m)
    return {'kadro': kadro, 'kaleci': kaleci, 'turler': {t['key'] for t in ms._types()},
            'pm': puanlama.model(log), 'ayar': puanlama.ayar(log)}


def secim(m, mac, ad, kel_hepsi, goller, bg, log=print, t0=0.0, oto_izin=True):
    """Adaylar + spiker sözleri → (satırlar, pencereler, özellikler, ön elemeden geçen sayısı).
    mac / ad / kel_hepsi / goller mac'in saniyesiyle; t0 eklenince yayın saniyesi (canlı bölümde
    bölümün yayındaki başı, tam maçta 0). Tam maç (tara) ve canlı bölüm (canli.py) aynı kodu kullanır."""
    import moments_scan as ms
    gec = sorted(mac.gec)
    sec = []
    for a, kel in zip(ad, kel_hepsi):
        t = a['t']
        if not kural.on_eleme(a['kaynak'], ' '.join(w for (x, y, w) in kel if t - 12 <= x <= t + 30)):
            continue
        p = pencere(a, gec)
        if not p:
            continue
        a['s'], a['e'] = p
        a['puan'] = kural.puan(' '.join(w for (x, y, w) in kel if t - 12 <= x <= t + 30))
        a['karar'], a['neden'] = kural.karar(a, kel)
        a['kel'] = kel
        giris_hizala(a, kel, gec)
        sec.append(a)
    tek = []
    for c in sec:                               # 15 sn içindeki komşulardan puanı yüksek olan kalır
        if tek and c['t'] - tek[-1]['t'] < 15:
            if c['puan'] > tek[-1]['puan']:
                tek[-1] = c
            continue
        tek.append(c)
    kadro, kaleci, turler, pm, ayar = bg['kadro'], bg['kaleci'], bg['turler'], bg['pm'], bg['ayar']
    # Kesit (MP4 + özet) atak bitince biter (atak_sonu, 2026-12-26); karar/puan penceresi değişmez.
    try:
        hv = atak_sonu.goruntu(mac.vid)
    except Exception as e:
        hv = None
        log('kesit görüntü sinyali atlandı:', str(e)[-120:])
    sk = puanlama.ses_tepeleri(mac.rms)
    rows, pen, oz = [], {}, {}
    for c in tek:
        if not c['karar']:
            continue
        x = puanlama.ozellik(c, c['kel'], puanlama.ses_tepe(sk, c['t']))
        skor, seviye = puanlama.puanla(pm, x)
        if ayar[seviye] == 'gizle':
            log(f"önemli an gizlendi ({seviye}, puan {skor}): {int(c['t'] + t0)} sn")
            continue
        tur = kural.tur(c['kel'], c['s'], c['e'], [t for gk in kaleci.values() if gk for t in gk['tok']])
        if tur not in turler:
            tur = 'miss' if 'miss' in turler else next(iter(turler), None)
            if tur is None:
                continue
        pid, tid = oyuncu(c['kel'], c['s'], c['e'], tur, kadro, kaleci)
        try:
            ks, ke, kn = atak_sonu.kesit(c['s'], c['t'], c['kel'], gec, mac.cerceve, goller, hv)
        except Exception as e:
            ks, ke, kn = c['s'], c['e'], 'eski pencere (' + str(e)[-80:] + ')'
        ks, ke = round(ks + t0, 1), round(ke + t0, 1)
        log(f"önemli an kesiti {int(c['t'] + t0)} sn: {ks}-{ke} ({ke - ks:.1f} sn; {kn})")
        st, en = int(ks), int(np.ceil(ke))
        pen[str(st)] = [ks, ke]
        oto = oto_izin and ayar[seviye] == 'oto'     # v2 hata verip eski modele dönüldüyse otomatik onay yok
        oz[str(st)] = {'x': x, 'puan': skor, 'seviye': seviye, 'oto': oto}
        rows.append({'match_id': m['id'], 'moment_type': tur, 'team_id': tid, 'player_id': pid,
                     'minute': ms._minute(m, c['e'] - 3 + t0), 'video_id': m['video_id'], 'start_sec': st,
                     'end_sec': en, 'description': ACIKLAMA.get(tur), 'confidence': puanlama.SEVIYE_DB[seviye],
                     'status': 'pending', 'source': 'ai', 'approve_after_clip': oto, 'ai_score': skor,
                     '_spiker': kural.metin(c['kel'], c['s'] - 1, c['e'] + 3).strip()[:160], '_puan': skor,
                     '_seviye': seviye})
    return rows, pen, oz, len(tek)


def soz_pencereleri(sure):
    """v2: bölümün tamamı SOZ_PENCERE'lik bitişik pencereler (canlı döküm kapsıyorsa oradan, yoksa Whisper)."""
    sure = max(0.0, float(sure))
    return [[float(a), float(min(a + SOZ_PENCERE, sure))] for a in np.arange(0.0, sure, SOZ_PENCERE)]


DONUK_FARK = 0.5    # 2 fps 160x90 gri karede ortalama piksel farkı bunun altındaysa kare donuk
DONUK_AT = 0.5      # kesitin bu oranı donuksa an yazılmaz (yayın donmuş, izlenecek bir şey yok)
DONUK_OTO = 0.2     # bu oranı geçerse otomatik yayın yok, yetkili baksın


def donuk_oran(src, s, e):
    """Kesitin [s, e] (src sn) kaç oranı donuk görüntü (yayın takılması)? Okunamazsa 0."""
    try:
        raw = subprocess.run(['ffmpeg', '-loglevel', 'error', '-ss', f'{max(0.0, s):.2f}', '-t', f'{max(1.0, e - s):.2f}',
                              '-i', src, '-vf', 'fps=2,scale=160:90,format=gray', '-f', 'rawvideo', '-'],
                             capture_output=True, timeout=60).stdout
        a = np.frombuffer(raw, np.uint8)
        n = a.size // (160 * 90)
        if n < 3:
            return 0.0
        a = a[:n * 160 * 90].reshape(n, 90, 160).astype(np.int16)
        d = np.abs(np.diff(a, axis=0)).mean(axis=(1, 2))
        return float((d < DONUK_FARK).mean())
    except Exception:
        return 0.0


def secim_v2(m, mac, src, kel, goller, bg, log=print, t0=0.0, cekirdek=None, girilen=(), sure=None):
    """Yeni model (yeni_model.bul) → secim() ile aynı biçim (satırlar, pencereler, özellikler, eşiği geçen sayısı).
    kel: bölümün tüm sözleri (src sn); goller: gol kesitleri (src sn); cekirdek: yayın sn aralığı (canlı bölüm)."""
    import moments_scan as ms
    from . import yeni_model as Y
    an, say = Y.bul(m, mac, src, kel, goller, bg, log, t0=t0, cekirdek=cekirdek, girilen=girilen, sure=sure)
    gec = sorted(mac.gec)
    try:
        hv = atak_sonu.goruntu(mac.vid)
    except Exception as e:
        hv = None
        log('kesit görüntü sinyali atlandı:', str(e)[-120:])
    turler, ayar = bg['turler'], bg['ayar']
    rows, pen, oz = [], {}, {}
    for a in an:
        sv, t = a['seviye'], a['t']
        skor = int(round(100 * a['p']))
        if ayar[sv] == 'gizle':
            log(f"önemli an gizlendi ({sv}, olasılık %{skor}): {int(t + t0)} sn")
            continue
        tur = a['tur']
        if tur not in turler:
            tur = 'miss' if 'miss' in turler else next(iter(turler), None)
            if tur is None:
                continue
        try:
            ks, ke, kn = atak_sonu.kesit(t - 9, t, kel, gec, mac.cerceve, goller, hv)
        except Exception as e:
            ks, ke, kn = t - 9, t + 6, 'varsayılan pencere (' + str(e)[-80:] + ')'
        don = donuk_oran(src, ks, ke)
        if don >= DONUK_AT:
            log(f"önemli an atlandı (görüntü %{int(100 * don)} donuk): {int(t + t0)} sn · v2 %{skor} {sv}")
            continue
        ks, ke = round(ks + t0, 1), round(ke + t0, 1)
        log(f"önemli an kesiti {int(t + t0)} sn: {ks}-{ke} ({ke - ks:.1f} sn; {kn}) · v2 %{skor} {sv}"
            + (f" · görüntü %{int(100 * don)} donuk, otomatik yok" if don >= DONUK_OTO else ''))
        st, en = int(ks), int(np.ceil(ke))
        pen[str(st)] = [ks, ke]
        oto = ayar[sv] == 'oto' and don < DONUK_OTO
        oz[str(st)] = {'x': None, 'v2': True, 'p': round(a['p'], 4), 'puan': skor, 'seviye': sv, 'oto': oto,
                       'v2x': {k: v for k, v in a['x'].items() if k != 'metin'}}
        rows.append({'match_id': m['id'], 'moment_type': tur, 'team_id': a['team_id'], 'player_id': a['player_id'],
                     'minute': ms._minute(m, t + t0), 'video_id': m['video_id'], 'start_sec': st,
                     'end_sec': en, 'description': ACIKLAMA.get(tur), 'confidence': puanlama.SEVIYE_DB[sv],
                     'status': 'pending', 'source': 'ai', 'approve_after_clip': oto, 'ai_score': skor,
                     '_spiker': kural.metin(kel, t - 10, t + 8).strip()[:160], '_puan': skor, '_seviye': sv})
    log(f"önemli anlar (model v2): {say['aday']} olay → eşiği geçen {say['esik']} → {len(rows)} an "
        f"({sum(1 for r in rows if r['_seviye'] == 'yuksek')} emin)")
    return rows, pen, oz, say['esik']


def kayitlari_birlestir(match_id, pen, oz):
    """Pencere + özellik kayıtlarına ekler (canlı bölümler ve maç sonu taraması aynı dosyaya;
    var olan anahtar korunur: o an veritabanında zaten var)."""
    import fcntl
    kp = kayit_yolu(match_id)
    with open(kp + '.kilit', 'w') as kl:
        fcntl.flock(kl, fcntl.LOCK_EX)
        try:
            eski = json.load(open(kp))
        except (OSError, ValueError):
            eski = {}
        for k, v in pen.items():
            eski.setdefault(k, v)
        json.dump(eski, open(kp + '.tmp', 'w'))
        os.replace(kp + '.tmp', kp)
        try:
            eoz = json.load(open(os.path.join(puanlama.OZ_DIR, f'{match_id}.json')))
        except (OSError, ValueError):
            eoz = {}
        for k, v in oz.items():
            eoz.setdefault(k, v)
        puanlama.kaydet(match_id, eoz)


_KOLON = """match_id, kind, team_id, player_id, minute, video_id,
  start_sec, end_sec, description, confidence, status, source, approve_after_clip, ai_score"""
_SEC = """select match_id, moment_type, team_id, player_id, minute, video_id, start_sec, end_sec,
       description, confidence, status, source, approve_after_clip, ai_score
  from json_to_recordset({veri}::json) as x(match_id uuid, moment_type text,
       team_id uuid, player_id uuid, minute int, video_id text, start_sec int, end_sec int,
       description text, confidence text, status text, source text, approve_after_clip boolean,
       ai_score smallint)"""


def ekle(g, rows):
    """Yalnız yeni anları yazar (canlı bölüm / canlıda taranmış maçın maç sonu taraması): bekleyenler
    silinmez; aynı atakla örtüşen (3 sn'den fazla) herhangi bir an (onaylı / bekleyen / reddedilmiş)
    varsa yazılmaz. Dönen: yazılanlar [{id, start_sec, end_sec, ...}]."""
    yaz = [{k: v for k, v in r.items() if not k.startswith('_')} for r in rows]
    if not yaz:
        return []
    raw = g.psql(f"""
with ins as (
  insert into public.match_clips ({_KOLON})
  {_SEC.format(veri=g.q(json.dumps(yaz)))}
   where not exists (select 1 from public.match_clips c where c.match_id = x.match_id and c.kind <> 'goal'
                      and c.start_sec < x.end_sec - 3 and x.start_sec < c.end_sec - 3)
  returning id, start_sec, end_sec, kind, minute, player_id, approve_after_clip, confidence)
select coalesce(json_agg(ins), '[]') from ins""")
    return json.loads(raw or '[]')


def an_listesi(rows):
    """Telegram için an başına satır: dakika, tür, puan yüzdesi, seviye (2026-12-26)."""
    sev = {'yuksek': 'yüksek', 'orta': 'orta', 'dusuk': 'düşük'}
    return '\n'.join(f"{r.get('minute') or '?'}' {ACIKLAMA.get(r['moment_type'], 'Kırmızı kart')} · "
                     f"%{r.get('_puan')} ({sev.get(r.get('_seviye'), 'yüksek')})"
                     for r in sorted(rows, key=lambda r: r['start_sec']))


def onay_notu(g, match_id):
    """Telegram eki (2026-12-26): maçta onay bekleyen an sayısı + model doğruluğu (elle verilen son 50
    karar, yüksek = puan ≥85). Otomatik onay kapalı; yüksek seviye ≥20 kararda %90'ı geçince sorulur.
    Dönen (bekleyen, metin)."""
    try:
        r = json.loads(g.psql(f"""select json_build_object(
  'bekleyen', (select count(*) from public.match_clips where match_id = {g.q(match_id)} and kind <> 'goal'
                 and status = 'pending' and review_label is distinct from 'unsure'),
  'd', (select coalesce(json_agg(x), '[]') from (
          select ai_score >= 85 as y, status = 'approved' as o from public.match_clips
           where kind <> 'goal' and source = 'ai' and ai_score is not null and reviewed_by is not null
             and status in ('approved', 'rejected') and reject_reason is distinct from 'wrong_clip'
           order by reviewed_at desc nulls last limit 50) x))""") or '{}')
    except Exception:
        return 0, ''
    n = int(r.get('bekleyen') or 0)
    d = r.get('d') or []
    y = [x for x in d if x.get('y')]
    sat = []
    if n:
        sat.append(f"⏳ {n} an onayınızı bekliyor: Yönetim Paneli › Bekleyen Onaylar › Önemli an onayı "
                   "(İzle'de Onayla / Belirsiz / Sil). Onaylanmadan özet hazırlanmaz.")
    if y:
        oran = round(100 * sum(1 for x in y if x.get('o')) / len(y))
        sat.append(f"📊 Model doğruluğu (son {len(d)} karar): yüksek seviyede %{oran} "
                   f"({sum(1 for x in y if x.get('o'))}/{len(y)})")
        if len(y) >= 20 and oran >= 90:
            sat.append("✅ Yüksek seviye %90'ı geçti; otomatik onayı açmak isterseniz söyleyin.")
    return n, '\n'.join(sat)


def _ikinci_yari_duzelt(m, mac, log=print):
    """2. yarı düğmesi geç/erken basıldıysa (2026-12-30 Boğaziçi: 25 dk geç) an dakikaları ve kırmızı kart
    saati skorbord saatinden bulunan 2. yarı başlangıcıyla hesaplanır (gol bulma modeli _ikinci_yari).
    Dönen: başlangıç değiştiyse True."""
    try:
        y2 = mac._ikinci_yari()
        if not y2 or not m.get('period'):
            return False
        sh2 = float(y2['v']) - (float(y2['saat']) - int(m['period']) * 60)
        if m.get('sh') is not None and abs(sh2 - float(m['sh'])) <= 120:
            return False
        log(f"önemli anlar: 2. yarı başlangıcı skorbord saatinden {m.get('sh')} → {round(sh2)} sn")
        m['sh'] = sh2
        return True
    except Exception as e:
        log('2. yarı başlangıcı skorborddan bulunamadı:', str(e)[-120:])
        return False


def dakikalari_duzelt(g, m, log=print):
    """Maçın önemli anlarının (kırmızı kart hariç: uygulamaya girilen dakika) dakikası düzeltilmiş 2. yarı
    başlangıcıyla yeniden yazılır (canlıda bulunanlar dahil)."""
    import moments_scan as ms
    try:
        rows = json.loads(g.psql(
            "select coalesce(json_agg(json_build_array(id, start_sec, end_sec, minute)), '[]') from public.match_clips "
            f"where match_id = {g.q(m['id'])} and kind not in ('goal', 'red') and start_sec is not null") or '[]')
        n = 0
        for i, s, e, dk in rows:
            yeni = ms._minute(m, (float(s) + float(e)) / 2 - 3)
            if yeni and yeni != dk:
                g.psql(f"update public.match_clips set minute = {int(yeni)} where id = {g.q(i)}")
                n += 1
        if n:
            log(f'önemli anlar: {n} anın dakikası 2. yarı düzeltmesiyle güncellendi')
    except Exception as e:
        log('an dakikaları güncellenemedi:', str(e)[-150:])


def tara(match_id, log=print, dry=False):
    """Maçı tarar; key_moments'a onay bekleyen yazar. Dönen (satırlar, maliyet=0).
    Spiker sözleri canlı dökümden (canli.kelimeler; dökümü olmayan pencere Whisper'la). Maç canlıda
    tarandıysa (canli.canli_tarandi) canlıda bulunan anlar silinmez, yalnız kaçan an eklenir."""
    import goal_clips as g
    import fast_scan as fs
    import moments_scan as ms
    from gol_bulma_modeli import sinyal
    from gol_bulma_modeli.model import Mac
    from . import canli

    m = ms._match(match_id)
    if not m or not m.get('video_id'):
        raise RuntimeError('maç ya da yayın işi bulunamadı')
    vid = m['video_id']
    src = fs.scan_source(vid)
    if not src or not os.path.exists(src):
        raise RuntimeError('tam yayın dosyası yok')
    mac = Mac(sinyal.hazirla(src, os.path.join(fs._dir(vid), 'gol_bulma_modeli')))
    goller = json.loads(g.psql(
        "select coalesce(json_agg(json_build_array(start_sec, end_sec)), '[]') from public.match_highlights "
        f"where match_id = {g.q(m['id'])} and kind = 'goal' and status <> 'rejected'") or '[]')
    sh_degisti = _ikinci_yari_duzelt(m, mac, log)

    def yakin_gol(t):   # gol kesiti [başlangıç, bitiş]: gol anı içinde; -15/+10 koruması kesite göre
        return any(gs + GOL_KORUMA[0] + 10 <= t <= ge + GOL_KORUMA[1] for gs, ge in goller)

    ad = adaylar(mac, yakin_gol)
    kk = []                                     # kırmızı kartlar (uygulamaya girilen olay)
    for ev in ms._events(m):
        c = ms._clock(m, int(ev['minute'])) if ev['event_type'] == 'red_card' and ev['minute'] else None
        if c is not None:
            kk.append(dict(ev, c=c))
    kk.sort(key=lambda ev: ev['c'])
    log(f'önemli anlar (yerel): {len(ad)} aday, {len(kk)} kırmızı kart, spiker sözleri hazırlanıyor')
    kk_pen = [[max(0.0, ev['c'] + KK_ARA[0]), ev['c'] + KK_ARA[1]] for ev in kk]
    bg = baglam(g, ms, m, log)
    rows = None
    if MODEL == 'v2':
        try:
            sure = len(mac.rms) / FPS
            sp = soz_pencereleri(sure)
            kh = canli.kelimeler(src, sp + kk_pen, m['id'], log=log)
            from . import yeni_model
            kel_tam, kel_kk = yeni_model.kelime_birlestir(kh[:len(sp)], sp), kh[len(sp):]
            rows, pen, oz, n_tek = secim_v2(m, mac, src, kel_tam, goller, bg, log, sure=sure)
        except Exception as e:
            log('önemli an modeli v2 hata verdi, eski modelle (otomatik onaysız) devam:', f'{type(e).__name__}: {e}'[-250:])
            rows = None
    if rows is None:
        kel_hepsi = canli.kelimeler(src, [[max(0.0, a['t'] - 20), a['t'] + 30] for a in ad] + kk_pen, m['id'], log=log)
        kel_hepsi, kel_kk = kel_hepsi[:len(ad)], kel_hepsi[len(ad):]
        rows, pen, oz, n_tek = secim(m, mac, ad, kel_hepsi, goller, bg, log, oto_izin=MODEL != 'v2')
    kk = kirmizi_kartlar(kk, kel_kk, mac, log)
    ayar, turler = bg['ayar'], bg['turler']
    if kk and 'red' in turler:
        # Kırmızı kart pozisyonuyla örtüşen şut anı yazılmaz (aynı görüntü).
        rows = [r for r in rows if not any(r['start_sec'] < e - 5 and s + 5 < r['end_sec'] for _, s, e in kk)]
        for ev, s, e in kk:
            st, en = int(s), int(np.ceil(e))
            pen[str(st)] = [s, e]
            if ayar['yuksek'] == 'gizle':
                continue
            oto = ayar['yuksek'] == 'oto'              # uygulamaya girilmiş olay: yüksek seviye
            oz[str(st)] = {'x': None, 'puan': 100, 'seviye': 'yuksek', 'oto': oto, 'kirmizi': True}
            rows.append({'match_id': m['id'], 'moment_type': 'red', 'team_id': ev['team_id'],
                         'player_id': ev['player_id'], 'minute': int(ev['minute']), 'video_id': vid,
                         'start_sec': st, 'end_sec': en, 'description': 'Kırmızı kart', 'confidence': 'high',
                         'status': 'pending', 'source': 'ai', 'approve_after_clip': oto, 'ai_score': None,
                         '_spiker': ev.get('player') or '', '_puan': 100})
        rows.sort(key=lambda r: r['start_sec'])
    n_oto = sum(1 for r in rows if r['approve_after_clip'])
    log(f"önemli anlar (yerel): {len(ad)} aday → ön eleme {n_tek} → {len(rows)} an "
        f"({n_oto} otomatik onay; ayar {ayar}; puanlar {[r['_puan'] for r in rows]})")
    if dry:
        return rows, 0.0
    koru = canli.canli_tarandi(m['id'], log)
    if sh_degisti:
        dakikalari_duzelt(g, m, log)
    if koru:
        # Canlıda taranan maç: canlıda bulunanlar (onaylanmış / bekleyen) korunur, yalnız kaçan eklenir.
        yeni = ekle(g, rows)
        bas = {str(r['start_sec']) for r in yeni}
        kayitlari_birlestir(m['id'], {k: v for k, v in pen.items() if k in bas},
                            {k: v for k, v in oz.items() if k in bas})
        log(f'önemli anlar: maç canlıda tarandı; {len(yeni)} yeni an eklendi (diğerleri canlıda bulunmuştu)')
        n_bek, notu = onay_notu(g, m['id'])
        if yeni or n_bek:
            # 2026-12-26: maç sonu taraması bitince her zaman (bekleyen varsa) özet mesaj.
            bas_y = {r['start_sec'] for r in yeni}
            text = (f"⭐ Önemli anlar (maç sonu)\n{m['home']} - {m['away']}\n"
                    + (f"Canlıda kaçan {len(yeni)} an eklendi:\n"
                       + an_listesi([r for r in rows if r['start_sec'] in bas_y]) + "\n" if yeni else "")
                    + notu)
            try:
                g.psql("select public.telegram_notify(array(select user_id from public.admins "
                       f"where user_id is not null), {g.q(text)})")
            except Exception as e:
                log('önemli an uyarısı gönderilemedi:', str(e)[-200:])
        return yeni, 0.0
    with open(kayit_yolu(m['id']), 'w') as f:
        json.dump(pen, f)
    puanlama.kaydet(m['id'], oz)
    yaz = [{k: v for k, v in r.items() if not k.startswith('_')} for r in rows]
    # Bekleyenler yeniden yazılır; onaylanmış/reddedilmiş aynı anın (±8 sn) kopyası yazılmaz.
    # approve_after_clip: MP4 hazır olunca onaylanır (match_clips_guard) — videosuz an görünmez.
    g.psql(f"""
begin;
delete from public.key_moments where match_id = {g.q(m['id'])} and source = 'ai' and status = 'pending';
insert into public.match_clips ({_KOLON})
{_SEC.format(veri=g.q(json.dumps(yaz)))}
 where not exists (select 1 from public.match_clips c where c.match_id = x.match_id and c.kind <> 'goal'
                    and c.status <> 'pending' and abs(c.start_sec - x.start_sec) < 8);
commit;""")
    if rows:
        bekl = len(rows) - n_oto
        _, notu = onay_notu(g, m['id'])
        text = (f"⭐ Önemli anlar\n{m['home']} - {m['away']}\n{len(rows)} an bulundu (bilgisayar, 0 TL)"
                + (f": {n_oto} an video hazır olunca otomatik yayında, {bekl} an onay bekliyor" if n_oto else "")
                + ".\n" + an_listesi(rows) + ("\n" + notu if notu else ""))
        try:
            g.psql("select public.telegram_notify(array(select user_id from public.admins "
                   f"where user_id is not null), {g.q(text)})")
        except Exception as e:
            log('önemli an uyarısı gönderilemedi:', str(e)[-200:])
    return rows, 0.0
