"""Önemli Anlar taraması (faz 2, 2026-11-29): kurtarış, direk, kıl payı,
kaçan penaltı, kırmızı kart … key_moments tablosuna onay bekleyen olarak yazar.

Akış (bir maç için; fast_scan gol taramasından sonra, tam yayın silinmeden):
  1. Adaylar
     - Spikerli sezon (seasons.has_commentary): maçın yalnız SESİ Gemini'ye
       gider; spikerin heyecanlandığı gol dışı anlar aday olur (ucuz).
     - Spikersiz: maçın 480p görüntü+sesi parça parça taranır (pahalı).
     - Maçta girilmiş kırmızı kart / kaçan penaltı olayları da aday olur
       (dakikası belli; uygulamadaki saatten pencere).
  2. Doğrulama: her aday için ±25 sn'lik görüntü parçası; Gemini anın türünü
     (app_settings.moment_types listesinden), oyuncuyu ve başlangıcını verir
     ya da "önemli an değil" der.
  3. Gol anına yakın (direkten dönen top gole gittiyse) adaylar elenir.
  4. key_moments'a 'pending' yazılır (onaysız kullanıcıya görünmez); adminlere
     Telegram.
Bütçe: app_private_settings ai_moments_max_usd_per_match (vars. 0.5) ve
ai_moments_monthly_usd (vars. 10); kullanım ai_usage_log purpose 'moments'.

Elle: python moments_scan.py <match_id> [yayın dosyası yolu]
"""
from __future__ import annotations

import concurrent.futures as cf
import json
import os
import sys
import time

sys.modules.setdefault('moments_scan', sys.modules[__name__])
import goal_clips as g  # noqa: E402
import fast_scan as fs  # noqa: E402

VERIFY_PAD = 25            # doğrulama penceresi: adayın ±25 sn'si
GOAL_GUARD = (-15, 10)     # gol anının 15 sn öncesi / 10 sn sonrası: önemli an sayılmaz
EVENT_PAD = 150            # olaydan (kırmızı kart, penaltı) pencere: uygulama saati ±150 sn
CHUNK_SEC = 600            # spikersiz taramada parça boyu
CLIP_SEC = 20
SAME_EVENT_GAP = 90   # aynı türden iki olay anı bu kadar yakınsa tek pozisyon
LEAD = 10                  # kesit anın 10 sn öncesinden başlar

CAND_SCHEMA = {
    'type': 'OBJECT',
    'properties': {
        'anlar': {
            'type': 'ARRAY',
            'items': {
                'type': 'OBJECT',
                'properties': {
                    'an': {'type': 'STRING'},
                    'tur': {'type': 'STRING', 'nullable': True},
                    'neden': {'type': 'STRING', 'nullable': True},
                },
                'required': ['an'],
            },
        },
    },
    'required': ['anlar'],
}

VERIFY_SCHEMA = {
    'type': 'OBJECT',
    'properties': {
        'onemli_an': {'type': 'BOOLEAN'},
        'tur': {'type': 'STRING', 'nullable': True},
        'an': {'type': 'STRING', 'nullable': True},
        'gol_oldu': {'type': 'BOOLEAN', 'nullable': True},
        'takim': {'type': 'STRING', 'nullable': True},
        'oyuncu': {'type': 'STRING', 'nullable': True},
        'forma_no': {'type': 'INTEGER', 'nullable': True},
        'aciklama': {'type': 'STRING', 'nullable': True},
        'guven': {'type': 'STRING', 'enum': ['yuksek', 'orta', 'dusuk']},
    },
    'required': ['onemli_an', 'guven'],
}


# --- Gemini (mime + şema serbest) ---------------------------------------------

def _upload(path, mime):
    data = open(path, 'rb').read()
    hd, _ = fs._req(f'{fs.API}/upload/v1beta/files',
                    json.dumps({'file': {'display_name': os.path.basename(path)}}).encode(),
                    {'X-Goog-Upload-Protocol': 'resumable', 'X-Goog-Upload-Command': 'start',
                     'X-Goog-Upload-Header-Content-Length': str(len(data)),
                     'X-Goog-Upload-Header-Content-Type': mime,
                     'Content-Type': 'application/json'})
    _, body = fs._req(hd['x-goog-upload-url'], data,
                      {'X-Goog-Upload-Command': 'upload, finalize', 'X-Goog-Upload-Offset': '0'})
    f = json.loads(body)['file']
    t = time.time()
    while f.get('state') != 'ACTIVE':
        if f.get('state') == 'FAILED' or time.time() - t > 600:
            raise RuntimeError('Gemini: dosya işlenemedi')
        time.sleep(2)
        f = json.loads(fs._req(f"{fs.API}/v1beta/{f['name']}")[1])
    return f


def _drop(f):
    try:
        fs._req(f"{fs.API}/v1beta/{f['name']}", method='DELETE')
    except Exception:
        pass


def _ask(model, f, mime, prompt, schema, thinking='low'):
    body = {
        'contents': [{'role': 'user', 'parts': [
            {'fileData': {'fileUri': f['uri'], 'mimeType': mime}}, {'text': prompt}]}],
        'generationConfig': {
            'temperature': 0.2, 'mediaResolution': 'MEDIA_RESOLUTION_LOW',
            'responseMimeType': 'application/json', 'responseSchema': schema,
            'thinkingConfig': {'thinkingLevel': thinking}},
    }
    # Geçici hatada aynı istek yeniden sorulur; son deneme şemasız (fs.generate).
    out = fs.generate(model, body)
    meta = out.get('usageMetadata', {})
    det = {}
    for d in meta.get('promptTokensDetails', []):
        det[d.get('modality')] = det.get(d.get('modality'), 0) + d.get('tokenCount', 0)
    text_t = det.get('TEXT', 0) + det.get('IMAGE', 0)
    video_t = det.get('VIDEO', 0)
    audio_t = det.get('AUDIO', 0)
    out_t = int(meta.get('candidatesTokenCount', 0)) + int(meta.get('thoughtsTokenCount', 0))
    cost = ((text_t + video_t) * fs.PRICE['input'] + audio_t * fs.PRICE['audio']
            + out_t * fs.PRICE['output']) / 1e6
    return out['_data'], {'text': text_t, 'video': video_t, 'audio': audio_t,
                          'output': out_t, 'cost': cost}


# --- veri ------------------------------------------------------------------------

def _types():
    raw = g.psql("select value from public.app_settings where key = 'moment_types'")
    try:
        return [t for t in json.loads(raw or '[]') if t.get('key')]
    except ValueError:
        return []


def _settings():
    raw = g.psql("select coalesce(json_object_agg(key, value), '{}') from public.app_private_settings "
                 "where key in ('ai_moments_max_usd_per_match', 'ai_moments_monthly_usd')")
    s = json.loads(raw or '{}')

    def num(k, d):
        try:
            v = float(s.get(k))
            return v if v > 0 else d
        except (TypeError, ValueError):
            return d
    spent = float(g.psql("select coalesce(sum(cost_usd), 0) from public.ai_usage_log "
                         "where purpose = 'moments' and created_at >= date_trunc('month', now() "
                         "at time zone 'UTC') at time zone 'UTC'") or 0)
    return num('ai_moments_max_usd_per_match', 0.5), num('ai_moments_monthly_usd', 10), spent


def _match(match_id):
    raw = g.psql(f"""
select row_to_json(x) from (
  select m.id, m.home_team_id, m.away_team_id, th.name as home, ta.name as away,
         coalesce(nullif(s.match_period_duration, 0), 45) as period,
         s.has_commentary, s.ai_moments_enabled,
         j.video_id, j.kickoff_sec as ko, j.second_half_sec as sh
    from public.matches m
    join public.seasons s on s.id = m.season_id
    join public.teams th on th.id = m.home_team_id
    join public.teams ta on ta.id = m.away_team_id
    left join public.match_highlight_jobs j on j.match_id = m.id
   where m.id = {g.q(match_id)}) x""")
    return json.loads(raw) if raw else None


def _roster(m):
    raw = g.psql(f"""
select coalesce(json_agg(x), '[]') from (
  select r.player_id, r.team_id, r.jersey_number as no,
         trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')) as name
    from public.match_rosters r join public.players p on p.id = r.player_id
   where r.match_id = {g.q(m['id'])}) x""")
    return json.loads(raw or '[]')


def _goal_secs(m):
    raw = g.psql(f"select coalesce(json_agg(start_sec), '[]') from public.match_highlights "
                 f"where match_id = {g.q(m['id'])} and kind = 'goal' and status <> 'rejected'")
    # Kesit golden 12 sn önce başlar.
    return [int(s) + 12 for s in json.loads(raw or '[]')]


def _events(m):
    raw = g.psql(f"""
select coalesce(json_agg(x), '[]') from (
  select e.id, e.event_type, e.minute, e.team_id, e.player_id,
         trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')) as player
    from public.match_events e left join public.players p on p.id = e.player_id
   where e.match_id = {g.q(m['id'])} and e.event_type in ('red_card', 'penalty_missed')) x""")
    return json.loads(raw or '[]')


def _clock(m, minute):
    """Maç dakikası → yayındaki saniye (uygulamadaki saatlerden)."""
    ko, sh, period = m.get('ko'), m.get('sh'), int(m['period'])
    if minute > period and sh is not None:
        return sh + (minute - period) * 60
    return None if ko is None else ko + minute * 60


def _minute(m, t):
    """Yayındaki saniye → maç dakikası."""
    ko, sh, period = m.get('ko'), m.get('sh'), int(m['period'])
    if sh is not None and t >= sh:
        return period + int((t - sh) // 60) + 1
    if ko is None:
        return None
    return max(1, int((t - ko) // 60) + 1)


# --- tarama ----------------------------------------------------------------------

def _type_lines(types):
    return '\n'.join(f"- {t['key']}: {t.get('label') or t['key']}" for t in types)


def _cand_prompt(m, audio):
    src = ('Bu, bir amatör futbol maçı yayınının yalnız SES kaydıdır (spiker anlatımı).'
           if audio else 'Bu, bir amatör futbol maçı videosunun bir parçasıdır.')
    return '\n'.join([
        src, f'Ev sahibi: {m["home"]}', f'Deplasman: {m["away"]}', '',
        'Görevin GOL OLMAYAN önemli anları bulmak: kalecinin net kurtarışı, direk / üst direk,',
        'az farkla auta giden şut, kaçan penaltı, kırmızı kart, çizgiden çıkarma gibi.',
        ('Spikerin sesinin yükseldiği, "ah", "inanılmaz", "direk", "kurtardı" gibi tepki verdiği'
         ' anları ara.' if audio else 'Görüntüye ve sese bak.'),
        'GOLLERİ YAZMA. Sıradan şutları, pasları, faulleri yazma. Emin olmadığın anı yazma.',
        'Her an için: an = anın zamanı (bu kaydın başından DD:ss), tur = aşağıdaki anahtarlardan',
        'en uygunu, neden = kısa Türkçe gerekçe.', '', 'Türler:', _type_lines(_types_cache), '',
        'Bir maçta genelde 0-8 önemli an olur.'])


def _verify_prompt(m, roster, hint):
    names = '\n'.join(f"- {('#' + str(p['no']) + ' ') if p.get('no') else ''}{p['name']} "
                      f"({m['home'] if p['team_id'] == m['home_team_id'] else m['away']})"
                      for p in roster)
    return '\n'.join([
        'Bu, bir amatör futbol maçı videosunun ~50 sn\'lik parçasıdır. Ortasında olası bir',
        f'önemli an var (ipucu: {hint}).', f'Ev sahibi: {m["home"]}', f'Deplasman: {m["away"]}', '',
        'Bu parçada GOL OLMAYAN önemli bir an var mı? (kurtarış, direk, kıl payı aut, kaçan',
        'penaltı, kırmızı kart …). Top ağlara gittiyse gol_oldu = true ve onemli_an = false.',
        'Sıradan bir şut / pozisyon ise onemli_an = false.', '',
        'Varsa:', '- tur: aşağıdaki anahtarlardan biri', _type_lines(_types_cache),
        '- an: anın zamanı (bu parçanın başından DD:ss; şut / kurtarış anı)',
        '- takim: anı yaratan (şutu atan / kırmızıyı gören / penaltıyı kaçıran) takım;',
        '  kurtarışta KALECİNİN takımı', '- oyuncu, forma_no: aşağıdaki kadrodan, emin değilsen boş',
        '- aciklama: kısa Türkçe (ör. "Köşeye giden şutu uzanarak çeliyor")',
        '- guven: yuksek | orta | dusuk', '', 'Kadro:', names or '(yok)'])


_types_cache: list = []


def scan(match_id, low=None, dry=False):
    """Maçı tarar; key_moments'a yazar. Dönen (an sayısı, maliyet $)."""
    global _types_cache
    if not fs._key():
        raise RuntimeError('Gemini anahtarı yok')
    m = _match(match_id)
    if not m or not m.get('video_id'):
        raise RuntimeError('maç ya da yayın işi bulunamadı')
    vid = m['video_id']
    # Kaynak: indirilmiş tam yayın (parçalar 480p'ye çevrilerek kesilir).
    low = low or fs.scan_source(vid)
    if not low or not os.path.exists(low):
        raise RuntimeError('tam yayın dosyası yok')
    _types_cache = _types()
    keys = {t['key'] for t in _types_cache}
    per_match, monthly, spent = _settings()
    model, _ = fs._settings()
    duration = float(fs._sh([f'{g.BREW}/ffprobe', '-v', 'error', '-show_entries',
                             'format=duration', '-of', 'csv=p=0', low]).strip() or 0)
    usages = []
    work = os.path.join(os.path.dirname(low), 'moments')
    os.makedirs(work, exist_ok=True)

    def budget(extra=0.0):
        used = sum(u['cost'] for u in usages)
        if used + extra > per_match:
            raise RuntimeError(f'maç başı önemli an bütçesi ({per_match:.2f} $) aşılıyor')
        if spent + used + extra > monthly:
            raise RuntimeError(f'aylık önemli an bütçesi doldu ({monthly:.2f} $)')

    # 1. adaylar
    cands = []   # (saniye, ipucu, olay)
    yolo_cands_file = os.path.join(os.path.dirname(low), '..', '..', 'live_stats', f"{m['id']}_yolo_cands.json")
    if os.path.exists(yolo_cands_file):
        try:
            for item in json.load(open(yolo_cands_file)):
                t = item.get('sec')
                if t is not None and 0 <= float(t) <= duration:
                    cands.append((float(t), str(item.get('hint') or 'yolo aday'), None))
        except Exception:
            pass
    if os.environ.get('LOCAL_MOMENTS_AUDIO') == '1' and m.get('has_commentary'):
        # Yerel ses RMS tepe noktaları + yalnızca 8 sn'lik spiker sesi (Gemini).
        import local_vision as lv
        rms = lv.audio_rms_series(low)
        peaks = lv.audio_peaks(rms, min_gap=25, top_n=10)
        goals_t = _goal_times(m['id'], vid)
        for pt, _ in peaks:
            if any(gt + GOAL_GUARD[0] <= pt <= gt + GOAL_GUARD[1] for gt in goals_t):
                continue
            snip = os.path.join(work, f'snip_{int(pt)}.m4a')
            st_s = max(0, pt - 4)
            fs._sh([f'{g.BREW}/ffmpeg', '-v', 'error', '-y', '-ss', str(st_s), '-i', low,
                    '-t', '8', '-vn', '-ac', '1', '-ar', '16000', '-c:a', 'aac', '-b:a', '32k', snip])
            f = _upload(snip, 'audio/mp4')
            try:
                data, u = _ask(model, f, 'audio/mp4', _cand_prompt(m, True), CAND_SCHEMA)
            finally:
                _drop(f)
                if os.path.exists(snip):
                    os.remove(snip)
            usages.append(u)
            for a in data.get('anlar') or []:
                cands.append((pt, f"{a.get('tur') or ''} {a.get('neden') or ''}".strip(), None))
    elif m.get('has_commentary'):
        budget(duration * fs.AUDIO_TOKENS_PER_SEC * fs.PRICE['audio'] / 1e6 + 0.01)
        audio = os.path.join(work, 'audio.m4a')
        fs._sh([f'{g.BREW}/ffmpeg', '-v', 'error', '-y', '-i', low, '-vn', '-ac', '1',
                '-ar', '16000', '-c:a', 'aac', '-b:a', '32k', audio])
        f = _upload(audio, 'audio/mp4')
        try:
            data, u = _ask(model, f, 'audio/mp4', _cand_prompt(m, True), CAND_SCHEMA)
        finally:
            _drop(f)
            os.remove(audio)
        usages.append(u)
        for a in data.get('anlar') or []:
            t = fs.to_sec(a.get('an'))
            if t is not None and 0 <= t <= duration:
                cands.append((t, f"{a.get('tur') or ''} {a.get('neden') or ''}".strip(), None))
    else:
        chunks = [(s, min(duration, s + CHUNK_SEC)) for s in range(0, int(duration), CHUNK_SEC)]
        budget(sum(fs._estimate(e - s) for s, e in chunks))

        def one(se):
            s, e = se
            part = os.path.join(work, f'c{s}.mp4')
            fs._cut(low, s, e, part)
            f = _upload(part, 'video/mp4')
            try:
                return s, _ask(model, f, 'video/mp4', _cand_prompt(m, False), CAND_SCHEMA)
            finally:
                _drop(f)
                os.remove(part)
        with cf.ThreadPoolExecutor(4) as ex:
            for s, (data, u) in ex.map(one, chunks):
                usages.append(u)
                for a in data.get('anlar') or []:
                    t = fs.to_sec(a.get('an'))
                    if t is not None:
                        cands.append((s + t, f"{a.get('tur') or ''} {a.get('neden') or ''}".strip(), None))
    for ev in _events(m):
        c = _clock(m, int(ev['minute'] or 0))
        if c is not None and 0 <= c <= duration:
            hint = 'kırmızı kart' if ev['event_type'] == 'red_card' else 'kaçan penaltı'
            cands.append((c, f"{hint} ({ev['player'] or ''})", ev))

    # Aynı ana düşen adaylar birleşir; gol anına yakın olanlar elenir.
    goals = _goal_secs(m)
    merged = []
    for t, hint, ev in sorted(cands, key=lambda x: x[0]):
        if ev is None and any(GOAL_GUARD[0] <= gs - t <= GOAL_GUARD[1] + 15 for gs in goals):
            continue
        if merged and t - merged[-1][0] < 20 and ev is None:
            continue
        merged.append((t, hint, ev))

    # 2. doğrulama
    roster = _roster(m)
    budget(len(merged) * fs._estimate(2 * VERIFY_PAD))

    def check(c):
        t, hint, ev = c
        pad = EVENT_PAD if ev else VERIFY_PAD
        s, e = max(0, t - pad), min(duration, t + pad)
        part = os.path.join(work, f'v{int(t)}.mp4')
        fs._cut(low, s, e, part)
        f = _upload(part, 'video/mp4')
        try:
            data, u = _ask(model, f, 'video/mp4', _verify_prompt(m, roster, hint), VERIFY_SCHEMA,
                           thinking='medium')
        finally:
            _drop(f)
            os.remove(part)
        return c, s, data, u
    rows = []
    with cf.ThreadPoolExecutor(6) as ex:
        for (t, hint, ev), s, data, u in ex.map(check, merged):
            usages.append(u)
            if not data.get('onemli_an') or data.get('gol_oldu'):
                continue
            rel = fs.to_sec(data.get('an'))
            at = s + rel if rel is not None else t
            if any(GOAL_GUARD[0] <= gs - at <= GOAL_GUARD[1] for gs in goals):
                continue
            tur = (data.get('tur') or '').strip()
            if ev is not None:
                tur = 'red' if ev['event_type'] == 'red_card' else 'penalty'
            if tur not in keys:
                # Bilinmeyen tür: genel "kıl payı" (kullanıcıya hepsi "Önemli An").
                tur = 'miss' if 'miss' in keys else next(iter(keys), None)
                if tur is None:
                    continue
            team = player = None
            tn = (data.get('takim') or '').lower()
            if tn:
                team = (m['home_team_id'] if tn in m['home'].lower() or m['home'].lower() in tn
                        else m['away_team_id'] if tn in m['away'].lower() or m['away'].lower() in tn
                        else None)
            if ev is not None:
                team, player = ev['team_id'], ev['player_id']
            else:
                no = data.get('forma_no')
                nm = (data.get('oyuncu') or '').strip().lower()
                for p in roster:
                    if team and p['team_id'] != team:
                        continue
                    if (no and p.get('no') == no) or (nm and nm in p['name'].lower()):
                        player, team = p['player_id'], p['team_id']
                        break
            st = max(0, at - LEAD)
            rows.append({
                '_ev': ev['id'] if ev is not None else None,
                'match_id': m['id'], 'moment_type': tur, 'team_id': team, 'player_id': player,
                'minute': _minute(m, at), 'video_id': vid, 'start_sec': int(st),
                'end_sec': int(st) + CLIP_SEC, 'description': (data.get('aciklama') or '').strip() or None,
                'confidence': fs.CONFIDENCE.get(data.get('guven') or ''),
                'status': 'pending', 'source': 'ai'})
    # Aynı anda iki oyuncuya kırmızı kart (ya da aynı türden yakın iki olay):
    # 90 sn içindeki aynı türden olay anları tek pozisyondur, hepsi aynı
    # kesiti kullanır (oyuncu başına bir satır, video aynı).
    rows.sort(key=lambda r: r['start_sec'])
    for i, r in enumerate(rows):
        if r['_ev'] is None:
            continue
        for p in rows[:i]:
            if (p['_ev'] is not None and p['moment_type'] == r['moment_type']
                    and r['start_sec'] - p['start_sec'] < SAME_EVENT_GAP):
                r['start_sec'], r['end_sec'] = p['start_sec'], p['end_sec']
                r['minute'] = p['minute']
                r['description'] = r['description'] or p['description']
                break
    # Aynı anı iki kez yazma (farklı olayın satırı kalır: iki ayrı oyuncu).
    uniq = []
    for r in rows:
        if uniq and r['start_sec'] - uniq[-1]['start_sec'] < 15 and not (
                r['_ev'] is not None and uniq[-1]['_ev'] is not None and r['_ev'] != uniq[-1]['_ev']):
            continue
        uniq.append(r)
    for r in uniq:
        r.pop('_ev', None)
    cost = sum(u['cost'] for u in usages)
    if dry:
        return uniq, cost
    for u in usages:
        g.psql("insert into public.ai_usage_log (match_id, model, purpose, text_tokens, video_tokens, "
               f"audio_tokens, output_tokens, cost_usd) values ({g.q(m['id'])}, {g.q(model)}, 'moments', "
               f"{u['text']}, {u['video']}, {u['audio']}, {u['output']}, {u['cost']:.5f})")
    g.psql(f"""
begin;
delete from public.key_moments where match_id = {g.q(m['id'])} and source = 'ai' and status = 'pending';
insert into public.key_moments (match_id, moment_type, team_id, player_id, minute, video_id,
  start_sec, end_sec, description, confidence, status, source)
select match_id, moment_type, team_id, player_id, minute, video_id, start_sec, end_sec,
       description, confidence, status, source
  from json_to_recordset({g.q(json.dumps(uniq))}::json) as x(match_id uuid, moment_type text,
       team_id uuid, player_id uuid, minute int, video_id text, start_sec int, end_sec int,
       description text, confidence text, status text, source text);
commit;""")
    if uniq:
        text = (f"⭐ Önemli anlar onay bekliyor\n{m['home']} - {m['away']}\n"
                f"{len(uniq)} an bulundu ({cost:.2f} $). Maç › Medya › Anlar › Önemli Anlar.")
        try:
            g.psql("select public.telegram_notify(array(select user_id from public.admins "
                   f"where user_id is not null), {g.q(text)})")
        except Exception as e:
            g.log('önemli an uyarısı gönderilemedi:', str(e)[-200:])
    return uniq, cost


if __name__ == '__main__':
    mid = sys.argv[1]
    path = sys.argv[2] if len(sys.argv) > 2 else None
    dry = '--dry' in sys.argv
    found, usd = scan(mid, path if path and not path.startswith('--') else None, dry=dry)
    print(json.dumps(found, ensure_ascii=False, indent=1))
    print(f'{len(found)} an, {usd:.3f} $')
