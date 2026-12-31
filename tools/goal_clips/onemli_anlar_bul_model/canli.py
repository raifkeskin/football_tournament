"""CANLI ÖNEMLİ ANLAR (0 TL; 2026-12-26, kullanıcı: "özet maçtan çok kısa süre sonra hazır olsun").

Maç sürerken canlı kayıttan (canli_gol kaydedicisinin 10 sn'lik parçaları, yayın saniyesiyle) her
~10 dakikada bir yeni bölüm taranır; maç bitince son bölüm de taranır:
  - Bölüm = önceki taramanın sonundan ONCE sn öncesinden (tekrar eşleşmesi 120 sn geriye bakar) canlı
    uca kadar parçalar tek dosyada (kopya, yeniden kodlama yok).
  - Sinyal + aday + karar + puan + tür + oyuncu + kesit TAM MAÇ TARAMASIYLA AYNI KOD (secim).
    Aday yalnız bölümün çekirdeğinde [cbas, cson) aranır: bölümler örtüşse de an iki kez bulunmaz.
  - Spiker sözleri canlı dökümden (gol_bulma_modeli/spiker_canli.py, spiker<n>.jsonl + kapsam):
    Whisper yeniden çalışmaz; dökümü olmayan (atlanmış) aday penceresi bölüm dosyasından Whisper'la.
  - Yeni an onay bekler (ayar 'oto' ise MP4 hazır olunca kendiliğinden yayında); yedek parçası
    bölümden kesilir, MP4 HEMEN hazırlanır, adminlere Telegram (video bağlantısı + puan): maç sürerken
    onaylanabilir. Aynı atakla örtüşen an varsa yazılmaz (ekle).
  - Uygulamaya girilmiş ama canlı videosu henüz bulunmamış golün çevresi aday olmaz.
Kırmızı kart canlıda aranmaz (maç sonu taraması bulur). Maç sonu taraması (tara) canlıda bulunanları
silmez, yalnız kaçanı ekler ve Whisper yerine canlı dökümü kullanır.
Kaydedici (canli_gol.AnTarayici) bunu ayrı süreçte düşük öncelikle (nice 10) çalıştırır:
    python -m onemli_anlar_bul_model.canli --mac <id> --vid <yt> --rel <yayın başı epoch>
           --bas <sn> --son <sn> --cbas <sn> --cson <sn>
Deneme (yazmadan, tam yayından bölüm keserek):
    python -m onemli_anlar_bul_model.canli --mac <id> --deneme <tam.mp4> --cbas 2400 --cson 3000
"""
import argparse
import glob
import json
import os
import subprocess
import sys
import tempfile
import time

D = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(D))

ONCE = 150            # bölüm, çekirdekten bu kadar önce başlar
SOZ_BOSLUK = 45       # kapsam dosyası yoksa: sözler arası bundan uzun sessizlik = döküm yok sayılır


def log(*a):
    print(time.strftime('%H:%M:%S'), 'canlı an:', *a, flush=True)


def kayit_klasoru(match_id):
    import goal_clips as g
    return os.path.join(g.VIDEO_DIR, 'canli', str(match_id))


# --- canlı spiker dökümü --------------------------------------------------------------

def canli_dokum(match_id):
    """Canlı kaydın spiker dökümü: (kelimeler [[baş, son, kelime]] yayın sn, kapsam [(a, b)])."""
    d = kayit_klasoru(match_id)
    kel, kap = [], []
    for f in sorted(glob.glob(os.path.join(d, 'spiker*.jsonl'))):
        bu = []
        for line in open(f):
            try:
                k = json.loads(line)
                bu.append([float(k[0]), float(k[1]), str(k[2])])
            except (ValueError, IndexError, TypeError):
                continue
        kel += bu
        kf = f[:-6] + '.kapsam'
        if os.path.exists(kf):
            for line in open(kf):
                try:
                    a, b = json.loads(line)
                    kap.append((float(a), float(b)))
                except (ValueError, TypeError):
                    continue
        elif bu:
            # Eski döküm (kapsam kaydı yok, 2026-12-26 öncesi): uzun sessizlik = atlanmış ses.
            bu.sort()
            a = b = bu[0][0]
            for x in bu[1:]:
                if x[0] - b > SOZ_BOSLUK:
                    kap.append((a - 1, b + 1))
                    a = x[0]
                b = max(b, x[1])
            kap.append((a - 1, b + 1))
    kel.sort(key=lambda k: (k[0], k[1]))
    tek = []
    for k in kel:                                   # yeniden bağlantıda aynı söz iki kez yazılmış olabilir
        if tek and abs(tek[-1][0] - k[0]) < 0.05 and tek[-1][2] == k[2]:
            continue
        tek.append(k)
    kap.sort()
    bir = []
    for a, b in kap:
        if bir and a <= bir[-1][1] + 1.0:
            bir[-1] = (bir[-1][0], max(bir[-1][1], b))
        else:
            bir.append((a, b))
    return tek, bir


def kapsar(kap, a, b):
    return any(x <= a + 0.5 and b - 0.5 <= y for x, y in kap)


def kelimeler(src, pencereler, match_id, log=log, t0=0.0, dokum=None):
    """pencereler [[a, b]] src saniyesi → her pencerenin sözleri (src saniyesi). Canlı dökümün kapsadığı
    pencere oradan (yayın sn = src sn + t0), kalanı src'den Whisper'la (spiker_yazi.py)."""
    from . import yaziya_dok
    try:
        kel, kap = dokum if dokum is not None else canli_dokum(match_id)
    except Exception as e:
        log('canlı spiker dökümü okunamadı:', str(e)[-150:])
        kel, kap = [], []
    out, eksik = [None] * len(pencereler), []
    for i, (a, b) in enumerate(pencereler):
        if kel and kapsar(kap, a + t0, b + t0):
            out[i] = [[x - t0, y - t0, w] for x, y, w in kel if a + t0 <= x <= b + t0]
        else:
            eksik.append(i)
    if eksik:
        r = yaziya_dok(src, [pencereler[i] for i in eksik], log)
        for i, k in zip(eksik, r):
            out[i] = k
    log(f'spiker sözleri: {len(pencereler) - len(eksik)} pencere canlı dökümden, {len(eksik)} pencere Whisper')
    return out


def canli_tarandi(match_id, log=log, bekle=600):
    """Maç canlıda tarandı mı (kaydedicinin durumunda an_son). Canlı bölüm taraması hâlâ sürüyorsa
    bitmesi beklenir (en çok `bekle` sn): maç sonu taraması onun yazacağını yinelemesin."""
    import fast_scan as fs
    p = os.path.join(fs.CANLI_DURUM, str(match_id), 'durum.json')
    t = time.time()
    while True:
        try:
            d = json.load(open(p))
        except (OSError, ValueError):
            return False
        pid = d.get('an_pid')
        if not pid or time.time() - t > bekle:
            return d.get('an_son') is not None
        try:
            os.kill(int(pid), 0)
        except (OSError, TypeError, ValueError):
            return d.get('an_son') is not None
        log('canlı önemli an taraması sürüyor; bitmesi bekleniyor')
        time.sleep(15)


# --- bölüm --------------------------------------------------------------------------

def _parcalar(match_id):
    """Kayıttaki parçalar [(dosya, yayın_baş, yayın_son)], örtüşmesiz (canli_gol.tam_yayin ile aynı kural)."""
    import canli_gol as cg
    k = cg.Kayit.__new__(cg.Kayit)                 # ağ / klasör işi yok: yalnız parça listesi
    k.d = kayit_klasoru(match_id)
    sec = []
    for f, a, b in k.tum_parcalar():
        if sec and b <= sec[-1][2] + 0.5:
            continue
        if sec and a <= sec[-1][1] + 0.5:
            sec[-1] = (f, a, b)
            continue
        if sec and a < sec[-1][2] - 0.5:
            continue
        sec.append((f, a, b))
    return sec


def bolum(match_id, bas, son, out):
    """[bas, son] yayın saniyelerini kapsayan parçalar tek dosyada (kopya). Dönen: dosyanın yayındaki başı."""
    import goal_clips as g
    sec = [p for p in _parcalar(match_id) if p[2] > bas and p[1] < son]
    if len(sec) < 6:
        raise RuntimeError(f'bölümde yeterli kayıt yok ({len(sec)} parça)')
    lst = out + '.txt'
    with open(lst, 'w') as f:
        f.write('ffconcat version 1.0\n')
        for i, (p, a, b) in enumerate(sec):
            nxt = sec[i + 1][1] if i + 1 < len(sec) else b
            f.write(f"file '{p}'\nduration {max(b, nxt) - a:.6f}\n")
    subprocess.run([f'{g.BREW}/ffmpeg', '-v', 'error', '-y', '-f', 'concat', '-safe', '0', '-i', lst,
                    '-c', 'copy', out], check=True, capture_output=True, timeout=900)
    return sec[0][1]


def _mac(match_id, vid, rel):
    """Maç bilgisi (moments_scan._match biçimi); başlama / 2. yarı yayın saniyesi uygulama saatlerinden."""
    import goal_clips as g
    m = json.loads(g.psql(f"""
select row_to_json(x) from (
  select m.id, m.home_team_id, m.away_team_id, th.name as home, ta.name as away, m.status,
         coalesce(nullif(s.match_period_duration, 0), 45) as period, s.ai_moments_enabled as moments,
         extract(epoch from m.kickoff_at)::bigint as ko_t, extract(epoch from m.second_half_at)::bigint as sh_t
    from public.matches m
    join public.seasons s on s.id = m.season_id
    join public.teams th on th.id = m.home_team_id
    join public.teams ta on ta.id = m.away_team_id
   where m.id = {g.q(match_id)}) x""") or 'null')
    if not m:
        raise RuntimeError('maç bulunamadı')
    m['video_id'] = vid
    m['ko'] = (m['ko_t'] - rel) if (m.get('ko_t') and rel) else None
    m['sh'] = (m['sh_t'] - rel) if (m.get('sh_t') and rel) else None
    return m


def _girilen_goller(g, ms, m):
    """Uygulamaya girilmiş, canlı videosu (gol satırı) henüz olmayan gollerin yaklaşık yayın saniyesi."""
    raw = g.psql(f"""
select coalesce(json_agg(e.minute), '[]') from public.match_events e
 where e.match_id = {g.q(m['id'])} and e.event_type = 'goal' and e.minute is not null
   and not exists (select 1 from public.match_highlights h where h.match_event_id = e.id
                    and h.status <> 'rejected')""")
    out = []
    for dk in json.loads(raw or '[]'):
        c = ms._clock(m, int(dk))
        if c is not None:
            out.append(c)
    return out


# --- MP4 ---------------------------------------------------------------------------

_AN_SQL = """
select row_to_json(x) from (
  select k.id, k.match_id, k.video_id, k.start_sec as start, k.minute, k.clip_tries as tries,
         m.league_id, k.moment_type, k.clip_error as err
    from public.key_moments k join public.matches m on m.id = k.match_id
   where k.id = {id}) x"""


def yedek(g, an_id, src, t0, ks, ke, vid, match_id, dur):
    """Anın yedek parçası bölümden (tam yayın yokken goal_clips.cut_source buradan keser; maç sürerken
    10 dk'lık iş anı görürse de kaynak bulur)."""
    ys = max(0.0, ks - t0 - g.RESERVE_PAD)
    ye = min(dur, max(ke - t0 + g.RESERVE_PAD, int(ks) - t0 + g.LENGTH + 2))
    yp, yi = g._reserve_paths(an_id)
    os.makedirs(g.RESERVE_DIR, exist_ok=True)
    g.run([f'{g.BREW}/ffmpeg', '-v', 'error', '-y', '-ss', f'{ys:.2f}', '-i', src, '-t', f'{ye - ys:.2f}',
           '-c:v', 'h264_videotoolbox', '-b:v', '12M', '-c:a', 'aac', '-b:a', '192k',
           '-movflags', '+faststart', yp])
    json.dump({'video_id': vid, 'match_id': match_id, 'start': ys + t0, 'end': ye + t0,
               'created': time.time(), 'canli': True}, open(yi, 'w'))


def mp4(g, an_id):
    """Yatay + hikâye MP4 (goal_clips.moment_clips ile aynı; kaynak yedek parça). Dönen: yatay adres."""
    c = json.loads(g.psql(_AN_SQL.format(id=g.q(an_id))) or 'null')
    if not c:
        raise RuntimeError('an kaydı okunamadı')
    c['plain'] = True
    g.apply_style(c)
    with tempfile.TemporaryDirectory() as tmp:
        wide, story = g.make(c, tmp, zoom=1.0)
        key = f"moments/{c['match_id']}/{c['id']}"
        ver = f'?v={int(time.time())}'
        wu = g.upload(wide, f'{key}.mp4') + ver
        su = g.upload(story, f'{key}_story.mp4') + ver
        g.upload_yan(c, key)
    g.psql(f"update public.key_moments set clip_url = {g.q(wu)}, story_url = {g.q(su)}, clip_error = null "
           f"where id = {g.q(an_id)}")
    return wu


# --- bölüm taraması -------------------------------------------------------------------

def bolum_tara(match_id, vid, rel, bas, son, cbas, cson, deneme=None, kuru=False):
    """Canlı kaydın [bas, son] bölümünü tarar; çekirdek [cbas, cson). Dönen: yazılan an sayısı.
    deneme: tam yayın dosyası (bölüm ondan kesilir); kuru: veritabanına / MP4'e / Telegram'a yazmaz."""
    import goal_clips as g
    import moments_scan as ms
    from gol_bulma_modeli import sinyal
    from gol_bulma_modeli.model import Mac
    from . import GOL_KORUMA, MODEL, adaylar, baglam, ekle, kayitlari_birlestir, secim, secim_v2, soz_pencereleri
    from . import yeni_model
    from . import puan as puanlama
    t_bas = time.time()
    if deneme:
        mm = ms._match(match_id)
        vid, m = mm['video_id'], mm
    else:
        m = _mac(match_id, vid, rel)
    with tempfile.TemporaryDirectory() as tmp:
        src = os.path.join(tmp, 'bolum.mp4')
        if deneme:                                    # tam yayından bölüm (yayın sn = dosya sn)
            g.run([f'{g.BREW}/ffmpeg', '-v', 'error', '-y', '-ss', f'{bas:.2f}', '-i', deneme,
                   '-t', f'{son - bas:.2f}', '-c:v', 'h264_videotoolbox', '-b:v', '12M', '-c:a', 'aac', src])
            t0 = bas
        else:
            t0 = bolum(match_id, bas, son, src)
        dur = float(subprocess.run([f'{g.BREW}/ffprobe', '-v', 'error', '-show_entries', 'format=duration',
                                    '-of', 'csv=p=0', src], capture_output=True, text=True).stdout.strip() or 0)
        mac = Mac(sinyal.hazirla(src, os.path.join(tmp, 'sinyal')))
        goller = json.loads(g.psql(
            "select coalesce(json_agg(json_build_array(start_sec, end_sec)), '[]') from public.match_highlights "
            f"where match_id = {g.q(m['id'])} and kind = 'goal' and status <> 'rejected'") or '[]')
        goller = [[a - t0, b - t0] for a, b in goller]
        girilen = [] if deneme else [c - t0 for c in _girilen_goller(g, ms, m)]

        def yakin_gol(t):
            return any(gs + GOL_KORUMA[0] + 10 <= t <= ge + GOL_KORUMA[1] for gs, ge in goller) or \
                any(c - 150 <= t <= c + 90 for c in girilen)

        ad = [a for a in adaylar(mac, yakin_gol) if cbas <= a['t'] + t0 < cson]
        bg = baglam(g, ms, m, log)
        rows = None
        if MODEL == 'v2':
            try:
                sp = soz_pencereleri(dur)
                kel_tam = yeni_model.kelime_birlestir(kelimeler(src, sp, m['id'], log=log, t0=t0), sp)
                rows, pen, oz, n_tek = secim_v2(m, mac, src, kel_tam, goller, bg, log, t0=t0, cekirdek=(cbas, cson),
                                                girilen=girilen, sure=dur)
            except Exception as e:
                log('önemli an modeli v2 hata verdi, eski modelle (otomatik onaysız) devam:',
                    f'{type(e).__name__}: {e}'[-250:])
                rows = None
        if rows is None:
            kel_hepsi = kelimeler(src, [[max(0.0, a['t'] - 20), min(dur, a['t'] + 30)] for a in ad], m['id'],
                                  log=log, t0=t0)
            rows, pen, oz, n_tek = secim(m, mac, ad, kel_hepsi, goller, bg, log, t0=t0, oto_izin=MODEL != 'v2')
        log(f"{m['home']} - {m['away']} bölüm {int(cbas)}-{int(cson)} sn: {len(ad)} aday → ön eleme {n_tek} "
            f"→ {len(rows)} an (puanlar {[r['_puan'] for r in rows]})")
        if deneme or kuru:
            log(f'bölüm dosyası yayın {t0:.1f}-{t0 + dur:.1f} sn ({round(time.time() - t_bas)} sn)')
            for r in rows:
                log(f"  {r['minute']}' {r['moment_type']} {r['start_sec']}-{r['end_sec']} puan {r['_puan']} "
                    f"{r['_seviye']} | {r['_spiker'][:90]}")
            return len(rows)
        yeni = ekle(g, rows)
        bas_ = {str(r['start_sec']) for r in yeni}
        kayitlari_birlestir(m['id'], {k: v for k, v in pen.items() if k in bas_},
                            {k: v for k, v in oz.items() if k in bas_})
        satir = {r['start_sec']: r for r in rows}
        ad_m = f"{m['home']} - {m['away']}"
        for y in yeni:                                # önce hepsinin yedek parçası (hızlı)
            ks, ke = pen.get(str(y['start_sec']), [y['start_sec'], y['end_sec']])
            try:
                yedek(g, y['id'], src, t0, ks, ke, vid, m['id'], dur)
            except Exception as e:
                log('yedek parça kesilemedi:', y['id'][:8], str(e)[-200:])
        for y in yeni:
            r = satir.get(y['start_sec'], {})
            ks, ke = pen.get(str(y['start_sec']), [y['start_sec'], y['end_sec']])
            sev = {'yuksek': 'yüksek', 'orta': 'orta', 'dusuk': 'düşük'}.get(r.get('_seviye'), r.get('_seviye'))
            oy = ''
            if y.get('player_id'):
                oy = g.psql("select trim(coalesce(name, '') || ' ' || coalesce(surname, '')) from public.players "
                            f"where id = {g.q(y['player_id'])}") or ''
            bilgi = (f"{y['minute'] or '?'}' {puanlama_aciklama(y['kind'])}" + (f' · {oy}' if oy else '')
                     + f"\nPuan %{r.get('_puan')} ({sev} seviye)")
            try:
                t1 = time.time()
                wu = mp4(g, y['id'])
                log(f"MP4 hazır: {y['minute']}' {y['kind']} ({round(time.time() - t1)} sn)")
                dugme = [[{'text': 'Videoyu İzle', 'url': wu}]]
                durum = ('Video hazır: otomatik yayında.' if y.get('approve_after_clip') else
                         'Onay bekliyor: Maç › Medya › Anlar › Önemli Anlar.')
            except Exception as e:
                log('MP4 hazırlanamadı:', y['id'][:8], str(e)[-200:])
                dugme, durum = [], 'Video hazırlanamadı (maç sonu yeniden denenecek); onay bekliyor.'
                try:                                  # maç sonu 10 dk'lık iş tam yayından yeniden dener
                    g.psql("update public.key_moments set clip_tries = 0, clip_error = null "
                           f"where id = {g.q(y['id'])} and clip_url is null")
                except Exception:
                    pass
            _bildir(f"⭐ Canlı önemli an · {ad_m}\n{bilgi}\n{durum}", dugme)
        log(f'bölüm bitti: {len(yeni)} yeni an, {round(time.time() - t_bas)} sn')
        return len(yeni)


def puanlama_aciklama(kind):
    from . import ACIKLAMA
    return {'red': 'Kırmızı kart'}.get(kind) or ACIKLAMA.get(kind) or kind


def _bildir(metin, dugmeler=None):
    import goal_clips as g
    try:
        g.psql("select public.telegram_notify(array(select user_id from public.admins where user_id is not null), "
               f"{g.q(metin)}, {g.q(json.dumps(dugmeler or []))}::jsonb)")
    except Exception as e:
        log('Telegram gönderilemedi:', str(e)[-200:])


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--mac', required=True)
    ap.add_argument('--vid')
    ap.add_argument('--rel', type=float)
    ap.add_argument('--bas', type=float)
    ap.add_argument('--son', type=float)
    ap.add_argument('--cbas', type=float, required=True)
    ap.add_argument('--cson', type=float, required=True)
    ap.add_argument('--deneme')
    ap.add_argument('--kuru', action='store_true')
    a = ap.parse_args()
    if a.kuru:
        bolum_tara(a.mac, a.vid, a.rel, a.bas, a.son, a.cbas, a.cson, kuru=True)
    elif a.deneme:
        bolum_tara(a.mac, None, None, max(0.0, a.cbas - ONCE), a.cson + 40, a.cbas, a.cson, deneme=a.deneme)
    else:
        bolum_tara(a.mac, a.vid, a.rel, a.bas, a.son, a.cbas, a.cson)
