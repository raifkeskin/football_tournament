"""Hızlı yol: maç bitince yayını bilgisayara indirip golleri bulur (2026-11-23).

Neden: YouTube canlı yayın kaydını bitişten sonra ~12-14 saat "post_live"
(işleniyor) durumunda tutuyor; bu sürede Gemini YouTube linkini okuyamıyor
(403) ve yt-dlp aralık indiremiyor. Yayın parça parça (--live-from-start)
tamamen inebiliyor.

Akış (goal_clips.py her çalışmada çağırır):
  1. Uygun maç: highlights_auto_eligible + uygulamada başlama (ve gerekiyorsa
     2. yarı) saati kayıtlı + henüz analiz yok / hata. YouTube yayını sürüyorsa
     beklenir.
  2. YouTube'dan tam yayın bir kez iner (2026-12-07); FULL_HEIGHT (2026-12-25: 1080p;
     12-07..12-25 arası indirme süresi için 720p).
     2026-12-25 (Faz D): maç canlı kaydedildiyse (canli_gol.tam_yayin) tam yayın canlı kayıttan
     hazırdır, YouTube'a hiç gidilmez; kayıt sürerken beklenir (canli_kayit_suruyor). Kayıt eksikse
     eski yol. Videolar harici SSD takılıysa orada (goal_clips.VIDEO_DIR).
  3. Gol aralıkları (uygulamadaki saatlerden, ±150 sn) bu dosyadan 480p'ye
     çevrilerek kesilip Gemini Files API ile analiz edilir; sunucu
     fonksiyonunun (video-highlights) kayıtları birebir yazılır:
     match_highlight_jobs, match_highlights, ai_usage_log,
     highlight_attempt_log. Bütçe sınırları aynı. Sonra önemli anlar
     (sezonda açıksa) aynı dosyadan taranır.
  4. MP4'ler goal_clips.make() ile bu yerel dosyadan (beklemesiz) hazırlanır.
  5. Tam yayın, goller ve önemli anlar bitmeden silinmez; bitince maçın
     başladığı günden sonraki gün 18:00'de (stream_keep) silinir. Kesiti
     olmayan gol varsa 2 güne kadar kalır (elle eklenen kesit için).
Bir şey ters giderse iş 'error' olur; sunucunun otomatik (YouTube) yolu
yedek olarak devralır. Maç başına en çok 3 deneme; denemeler yerel dosyadan
yapılır ve başarısız maçın yayını silinmez.

Gemini anahtarı: ~/.config/football_tournament/gemini.key (yazdırılmaz).
"""
from __future__ import annotations

import concurrent.futures as cf
import datetime
import glob
import json
import math
import os
import re
import shutil
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request

import goal_clips as g

# Tam yayınlar videoların diskinde (harici SSD takılıysa orada, bkz. goal_clips.VIDEO_DIR).
CACHE = os.path.join(g.VIDEO_DIR, 'streams')
# Canlı kaydedici (canli_gol.py) durum dosyaları: hep bilgisayarda.
CANLI_DURUM = os.path.join(g.IC_DIR, 'canli')
KEY_FILE = os.path.join(g.CFG, 'gemini.key')
API = 'https://generativelanguage.googleapis.com'
# Tam yayın çözünürlüğü. 2026-12-07 indirme süresi için 720; 2026-12-25 kullanıcı kararı 1080
# (kesit kalitesi; Faz D'de tam yayın canlı kayıttan, indirme yalnız yedek yol). SSD gelince 2K.
# Analiz modelleri her durumda 1280x720'ye küçültür.
FULL_HEIGHT = 1080
FMT_FULL = f'bv*[height<={FULL_HEIGHT}]+ba/b'
FULL_TIMEOUT = 3 * 3600   # tam yayın indirme süresi sınırı
SCAN_FILTER = 'fps=30,scale=-2:480'   # Gemini'ye giden parçalar (düşük çözünürlük okunur)
ASK_TRIES = 3         # aynı parça için Gemini denemesi; sonuncusu şemasız
ASK_WAIT = (10, 30)   # denemeler arası bekleme (sn)
NARROW = 150          # uygulamadaki saat gerçek düdükten ~1 dk geç basılıyor
RETRY_WINDOW = 300    # bulunamayan gol: ±5 dk
AMBIGUOUS_MIN = 7     # 'devre + n' dakikası 1. yarı uzatması da olabilir
REPLAY_GAP = 90       # aynı takımın 90 sn içindeki ikinci "golü" tekrar sayılır
GAP_AFTER = 45        # sıraya göre arama, önceki golün tekrarlarını atlar
GAP_MAX = 1200        # sıraya göre arama parçası en çok 20 dk
RANK = {'high': 0, 'medium': 1, 'low': 2}
CLIP_SEC = 20
MAX_TRIES = 3          # analiz denemesi (Gemini hatası); dosyalar yerelde kalır
KEEP_DRIVE_SEC = 2 * 24 * 3600
VIDEO_TOKENS_PER_SEC = 66   # düşük çözünürlük, 1 kare/sn
AUDIO_TOKENS_PER_SEC = 32
PRICE = {'input': 0.5, 'audio': 1.0, 'output': 3.0}   # $ / 1M (sunucuyla aynı)
CONFIDENCE = {'yuksek': 'high', 'orta': 'medium', 'dusuk': 'low'}
MODELS = {'flash': 'gemini-flash-latest', 'pro': 'gemini-pro-latest'}

GOALS_SCHEMA = {
    'type': 'OBJECT',
    'properties': {
        'goller': {
            'type': 'ARRAY',
            'items': {
                'type': 'OBJECT',
                'properties': {
                    'olay_no': {'type': 'INTEGER', 'nullable': True},
                    'atan_takim': {'type': 'STRING', 'nullable': True},
                    'mac_dakikasi': {'type': 'STRING', 'nullable': True},
                    'gol_ani': {'type': 'STRING'},
                    'baslangic': {'type': 'STRING', 'nullable': True},
                    'bitis': {'type': 'STRING', 'nullable': True},
                    'aciklama': {'type': 'STRING', 'nullable': True},
                    'guven': {'type': 'STRING', 'enum': ['yuksek', 'orta', 'dusuk']},
                    'tekrar': {'type': 'BOOLEAN', 'nullable': True},
                },
                'required': ['gol_ani', 'guven'],
            },
        },
    },
    'required': ['goller'],
}


# --- yardımcılar ---------------------------------------------------------------

def _key():
    try:
        return open(KEY_FILE).read().strip()
    except OSError:
        return ''


def _sh(cmd, timeout=None):
    env = dict(os.environ, PATH=f"{g.BREW}:{os.environ.get('PATH', '')}")
    r = subprocess.run(cmd, capture_output=True, text=True, env=env, timeout=timeout)
    if r.returncode != 0:
        raise RuntimeError((r.stderr or r.stdout).strip()[-400:])
    return r.stdout


def youtube_id(url):
    u = (url or '').strip()
    if re.fullmatch(r'[\w-]{11}', u):
        return u
    try:
        p = urllib.parse.urlparse(u if '://' in u else f'https://{u}')
    except ValueError:
        return None
    host = (p.hostname or '').lower()
    vid = None
    if host.endswith('youtu.be'):
        vid = p.path.strip('/').split('/')[0]
    elif 'youtube.com' in host or 'youtube-nocookie.com' in host:
        vid = urllib.parse.parse_qs(p.query).get('v', [None])[0]
        seg = [s for s in p.path.split('/') if s]
        if not vid and len(seg) >= 2 and seg[0] in ('live', 'embed', 'shorts', 'v'):
            vid = seg[1]
    return vid if vid and re.fullmatch(r'[\w-]{11}', vid) else None


def to_sec(v):
    if isinstance(v, (int, float)):
        return int(round(v))
    if not isinstance(v, str) or not v.strip():
        return None
    try:
        parts = [float(x) for x in v.strip().split(':')]
    except ValueError:
        return None
    s = 0.0
    for x in parts:
        s = s * 60 + x
    return int(round(s))


def fmt(sec):
    sec = int(sec)
    return f'{sec // 60:02d}:{sec % 60:02d}'


def _dir(video_id):
    return os.path.join(CACHE, video_id)


def _meta(video_id):
    try:
        return json.load(open(os.path.join(_dir(video_id), 'meta.json')))
    except (OSError, ValueError):
        return {}


def _save_meta(video_id, meta):
    os.makedirs(_dir(video_id), exist_ok=True)
    with open(os.path.join(_dir(video_id), 'meta.json'), 'w') as f:
        json.dump(meta, f)


# --- YouTube'a tek gidiş + engel beklemesi ---------------------------------------
# Maç başına YouTube'a bir kez gidilir (tam yayın). Dosya sonra silinse de
# bir daha gidilmez (kayıt ayrı dosyada, yayın klasörüyle silinmez). YouTube
# bot / istek sınırı hatası verirse 2 saat hiç gidilmez.

STATE_DIR = g.IC_DIR   # indirme kaydı + YouTube engeli: SSD takılsa da bilgisayarda kalır
LEDGER = os.path.join(STATE_DIR, 'indirilen_yayinlar.json')
BLOCK_FILE = os.path.join(STATE_DIR, 'youtube_engel.json')
BLOCK_SEC = 2 * 3600
_BLOCK_MARKS = ('confirm you', 'not a bot', 'cookies', 'http error 429', 'too many requests')


def _read_json(path, default):
    try:
        return json.load(open(path))
    except (OSError, ValueError):
        return default


def _write_json(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + '.tmp'
    with open(tmp, 'w') as f:
        json.dump(data, f)
    os.replace(tmp, path)


def downloaded_before(video_id):
    """Bu yayın için YouTube'a gidildi mi (indi ya da 2 kez denendi)."""
    e = _read_json(LEDGER, {}).get(video_id or '')
    return bool(e) and (e.get('ok') or e.get('tries', 0) >= 2)


def _ledger_mark(video_id, ok):
    d = _read_json(LEDGER, {})
    e = d.get(video_id) or {}
    e['at'] = int(time.time())
    if ok:
        e['ok'] = True
    else:
        e['tries'] = e.get('tries', 0) + 1
    d[video_id] = e
    cutoff = time.time() - 60 * 86400   # 60 günden eski kayıtlar atılır
    _write_json(LEDGER, {k: v for k, v in d.items() if v.get('at', 0) > cutoff})


def canli_kayit_suruyor(match_id):
    """Canlı kaydedici (canli_gol.py) bu maçı hâlâ kaydediyor ya da kaydı tam yayına çeviriyor mu.
    Sürerken maç sonu YouTube'a gitmez, bekler: kayıt bitince tam yayın streams/<video>/full.mp4
    olarak hazır olur (eksikse kaydedici yazmaz, o zaman eski yol: YouTube'dan iner)."""
    d = _read_json(os.path.join(CANLI_DURUM, str(match_id), 'durum.json'), {})
    if d.get('bitti') or not d.get('pid'):
        return False
    # 2026-12-26: tam yayın maç bitince hazırlandı (canli_gol.ERKEN_TAM); kayıt röportaj için sürse de
    # maç sonu işi beklemez.
    if (d.get('erken_tam') or {}).get('son') and not d['erken_tam'].get('eksik'):
        return False
    try:
        os.kill(int(d['pid']), 0)
        return True
    except (OSError, TypeError, ValueError):
        return False


def youtube_blocked():
    return time.time() < _read_json(BLOCK_FILE, {}).get('until', 0)


def note_youtube_error(text):
    """YouTube bot / istek sınırı hatasıysa 2 saat YouTube'a gidilmez; adminlere
    bir kez haber verilir. Dönen: engel hatası mı."""
    t = (text or '').lower()
    if not any(k in t for k in _BLOCK_MARKS):
        return False
    if youtube_blocked():
        return True
    _write_json(BLOCK_FILE, {'until': time.time() + BLOCK_SEC, 'at': int(time.time())})
    g.log('YouTube engeli: 2 saat YouTube\'a gidilmeyecek')
    g.notify_admins('⛔ YouTube indirmeyi geçici olarak engelledi.\n'
                    '2 saat beklenecek, sonra kendiliğinden yeniden denenecek.')
    return True


def _live_warn(m, meta):
    """Maç bitiminden 2 saat sonra yayın YouTube'da hâlâ açıksa adminlere bir kez."""
    if meta.get('live_warned'):
        return
    try:
        end = int(m['ko']) + 2 * int(m['period']) * 60 + 15 * 60
    except (KeyError, TypeError, ValueError):
        return
    if time.time() < end + 2 * 3600:
        return
    meta['live_warned'] = True
    g.notify_admins(f"📡 {m['home']} - {m['away']}\nYouTube yayını maç bittiği halde hâlâ açık. "
                    "Yayıncı yayını kapatınca gol ve önemli an videoları kendiliğinden hazırlanır.")


def download_full_once(video_id, match_id):
    """Hızlı yoldan geçmemiş (sunucunun bulduğu) maç: tam yayın bir kez
    iner; kesitler buradan hazırlanır. Hata: RuntimeError."""
    if g.disk_dolu():
        raise RuntimeError('disk dolu: tam yayın indirilmedi')
    _ledger_mark(video_id, ok=False)
    try:
        _wait(_ytdlp(video_id, 'full.mp4', FMT_FULL), video_id, 'full.mp4', FMT_FULL, retry=False)
    except Exception as e:
        note_youtube_error(str(e))
        raise
    _ledger_mark(video_id, ok=True)
    meta = _meta(video_id)
    # Önemli anlar bu yolda taranmaz (gol taraması sunucuda yapıldı).
    meta.update(match_id=match_id, ko=_kickoff(match_id), done=True, moments_done=True,
                finished=time.time(), full_only=True)
    _save_meta(video_id, meta)


def _kickoff(match_id):
    """Maçın başlama saati (unix sn) ya da None: tam yayının silinme günü buna
    göre hesaplanır."""
    try:
        v = g.psql("select extract(epoch from kickoff_at)::bigint from public.matches "
                   f"where id = {g.q(match_id)}")
        return int(v) if v else None
    except Exception:
        return None


def local_source(video_id):
    """MP4 kesitleri için indirilmiş tam yayın (yoksa None)."""
    p = os.path.join(_dir(video_id or ''), 'full.mp4')
    return p if video_id and os.path.exists(p) else None


def scan_source(video_id):
    """Gemini taraması için kaynak: eski indirmelerde 480p (low.mp4), yoksa
    tam yayın (parçalar kesilirken 480p'ye çevrilir). Yoksa None."""
    low = os.path.join(_dir(video_id or ''), 'low.mp4')
    return low if video_id and os.path.exists(low) else local_source(video_id)


def _attempt(match_id, stage, status, error):
    g.psql("insert into public.highlight_attempt_log (match_id, auto, stage, status, error) values "
           f"({g.q(match_id)}, true, {g.q(stage)}, {status if status is not None else 'null'}, "
           f"{g.q(error) if error is not None else 'null'})")


# --- Gemini --------------------------------------------------------------------

def _req(url, data=None, headers=None, method=None, timeout=600):
    h = {'x-goog-api-key': _key(), **(headers or {})}
    r = urllib.request.Request(url, data=data, headers=h, method=method)
    try:
        with urllib.request.urlopen(r, timeout=timeout) as resp:
            return resp.headers, resp.read()
    except urllib.error.HTTPError as e:
        body = e.read().decode(errors='replace')
        try:
            msg = json.loads(body)['error']['message']
        except Exception:
            msg = body[:200]
        raise RuntimeError(f'Gemini: {msg}') from None


def _upload(path):
    data = open(path, 'rb').read()
    hd, _ = _req(f'{API}/upload/v1beta/files',
                 json.dumps({'file': {'display_name': os.path.basename(path)}}).encode(),
                 {'X-Goog-Upload-Protocol': 'resumable', 'X-Goog-Upload-Command': 'start',
                  'X-Goog-Upload-Header-Content-Length': str(len(data)),
                  'X-Goog-Upload-Header-Content-Type': 'video/mp4',
                  'Content-Type': 'application/json'})
    _, body = _req(hd['x-goog-upload-url'], data,
                   {'X-Goog-Upload-Command': 'upload, finalize', 'X-Goog-Upload-Offset': '0'})
    f = json.loads(body)['file']
    t = time.time()
    while f.get('state') != 'ACTIVE':
        if f.get('state') == 'FAILED' or time.time() - t > 600:
            raise RuntimeError('Gemini: dosya işlenemedi')
        time.sleep(2)
        f = json.loads(_req(f"{API}/v1beta/{f['name']}")[1])
    return f


def generate(model, body):
    """generateContent; geçici hatada (ör. "Failed to convert server response
    to JSON", aşırı yük) aynı istek ASK_TRIES kez sorulur. Son denemede cevap
    şeması kaldırılır (yalnız JSON istenir): şemalı cevabı çözemeyen sunucu
    hatası böylece aşılır. Dönen: cevap (dict)."""
    url = f'{API}/v1beta/models/{model}:generateContent'
    for attempt in range(ASK_TRIES):
        cfg = body['generationConfig']
        if attempt == ASK_TRIES - 1:
            cfg = {k: v for k, v in cfg.items() if k != 'responseSchema'}
        try:
            _, out = _req(url, json.dumps({**body, 'generationConfig': cfg}).encode(),
                          {'Content-Type': 'application/json'})
            out = json.loads(out)
            text = ''.join(p.get('text', '') for p in out['candidates'][0]['content']['parts'])
            out['_data'] = json.loads(text or '{}')
            return out
        except Exception as e:
            if attempt == ASK_TRIES - 1:
                raise
            g.log(f'Gemini yeniden deneniyor ({attempt + 1}/{ASK_TRIES - 1}):', str(e)[-120:])
            time.sleep(ASK_WAIT[min(attempt, len(ASK_WAIT) - 1)])


def _ask(model, file, prompt, seconds):
    body = {
        'contents': [{'role': 'user', 'parts': [
            {'fileData': {'fileUri': file['uri'], 'mimeType': 'video/mp4'}},
            {'text': prompt}]}],
        'generationConfig': {
            'temperature': 0.2, 'mediaResolution': 'MEDIA_RESOLUTION_LOW',
            'responseMimeType': 'application/json', 'responseSchema': GOALS_SCHEMA,
            'thinkingConfig': {'thinkingLevel': 'medium'}},
    }
    out = generate(model, body)
    meta = out.get('usageMetadata', {})
    if int(meta.get('promptTokenCount', 0)) < min(1500, seconds * 20):
        raise RuntimeError(f"Gemini: video okunmadı ({model}, {meta.get('promptTokenCount', 0)} birim)")
    det = {}
    for d in meta.get('promptTokensDetails', []):
        det[d.get('modality')] = det.get(d.get('modality'), 0) + d.get('tokenCount', 0)
    text_t = det.get('TEXT', 0) + det.get('IMAGE', 0)
    video_t = det.get('VIDEO', 0) if det else int(meta.get('promptTokenCount', 0))
    audio_t = det.get('AUDIO', 0)
    out_t = int(meta.get('candidatesTokenCount', 0)) + int(meta.get('thoughtsTokenCount', 0))
    cost = ((text_t + video_t) * PRICE['input'] + audio_t * PRICE['audio'] + out_t * PRICE['output']) / 1e6
    usage = {'text': text_t, 'video': video_t, 'audio': audio_t, 'output': out_t, 'cost': cost}
    return out['_data'], usage


def _estimate(seconds):
    return (seconds * (VIDEO_TOKENS_PER_SEC * PRICE['input'] + AUDIO_TOKENS_PER_SEC * PRICE['audio'])
            + 4000 * PRICE['output']) / 1e6


def _prompt(home, away, goals):
    lines = [
        'Bu bir amatör futbol maçı videosunun kısa bir parçasıdır. Görevin bu parçadaki GOLLERİ bulmak.',
        '', f'Ev sahibi: {home}', f'Deplasman: {away}', '',
        'GOLÜ NASIL TESPİT EDECEKSİN',
        '1. Ekranda skor tabelası varsa, skorun değiştiği an bir goldür; golün',
        '   atıldığı asıl ana geri git (tabela genelde birkaç saniye sonra güncellenir).',
        '2. Golü görüntüden doğrula: topun ağlara gitmesi, sevinç, oyunun orta',
        '   sahadan yeniden başlaması. Spiker varsa anlatımı da kullan.',
        "3. Görmediğin bir golü uydurma; emin değilsen guven 'dusuk' olsun.", '',
        'TEKRARLAR GOL DEĞİLDİR',
        'Yayında goller çoğu zaman yeniden gösterilir: ağır çekim, farklı açı, tekrar',
        "geçiş grafiği ya da spikerin 'tekrar', 'bir daha izleyelim', 'tekrarda görüyoruz'",
        'demesi. Her golü yalnız bir kez, canlı (ilk) anıyla yaz; tekrarını ayrı gol',
        'olarak yazma. Gerçek golden sonra oyun orta sahadan yeniden başlar; başlamıyorsa',
        "o an büyük ihtimalle tekrardır. Tekrar olabilecek bir anı yazarsan tekrar: true",
        "ve guven 'dusuk' olsun.", '',
        'TÜM ZAMANLARI BU PARÇANIN BAŞINDAN İTİBAREN (DD:ss) yaz.', '',
        'Maç raporuna göre bu parçada şu goller var (dakika maç dakikasıdır, video zamanı değil):',
    ]
    for gl in goals:
        extra = ' (kendi kalesine)' if gl['own'] else ' (penaltı)' if gl['pen'] else ''
        added = f"+{gl['added']}" if gl['added'] else ''
        lines.append(f"- olay_no {gl['no']}: {gl['minute']}{added}' {gl['team_name']}"
                     f"{' – ' + gl['player'] if gl['player'] else ''}{extra}")
    lines += [
        "Bu golleri videoda bul ve her biri için olay_no'yu yaz. Eşleştirmeyi",
        'zamana ve takıma göre yap: spikerin söylediği oyuncu rapordakinden',
        "farklı olsa da o gol aynı goldür, olay_no'yu yine yaz (raporu esas al).",
        "Raporda olmayan bir gol görürsen olay_no'yu boş bırakarak ekle.", '',
        'Her gol için:',
        '- gol_ani: topun çizgiyi geçtiği an',
        '- baslangic: golle sonuçlanan atağın başı (~10 sn önce)',
        '- bitis: sevinç başladıktan ~5 sn sonra',
        '- atan_takim: golü atan takımın adı (yukarıdaki adlardan biri)',
        '- mac_dakikasi: tabelada okunuyorsa maç süresi, yoksa boş',
        "- aciklama: kısa Türkçe açıklama; olay_no verdiysen oyuncu adı yazma",
        '- guven: yuksek | orta | dusuk',
        '- tekrar: bu an bir tekrar görüntüsüyse true',
    ]
    return '\n'.join(lines)


# --- adaylar -------------------------------------------------------------------

CANDIDATES = """
select coalesce(json_agg(x order by x.updated_at), '[]') from (
  select m.id, m.season_id, m.home_team_id, m.away_team_id, m.updated_at,
         extract(epoch from m.kickoff_at)::bigint as ko,
         extract(epoch from m.second_half_at)::bigint as sh,
         coalesce(nullif(s.match_period_duration, 0), 45) as period,
         s.ai_clips_auto_publish is not false as auto_publish,
         s.ai_moments_enabled as moments,
         th.name as home, ta.name as away,
         (select mm.url from public.match_media mm
           where mm.match_id = m.id and mm.media_type = 'Maç Yayın Linki'
           order by mm.created_at desc limit 1) as url
    from public.matches m
    join public.seasons s on s.id = m.season_id
    join public.leagues l on l.id = m.league_id
    join public.teams th on th.id = m.home_team_id
    join public.teams ta on ta.id = m.away_team_id
    left join public.match_highlight_jobs j on j.match_id = m.id
   where public.highlights_auto_eligible(m.id)
     and l.status is distinct from 'passive' and coalesce(l.is_active, true)
     and m.kickoff_at is not null
     and (j.match_id is null or j.status = 'error')
   limit 6
) x
"""


def _goals(match_id, home_id, home, away):
    raw = g.psql(f"""
select coalesce(json_agg(x order by x.minute, coalesce(x.added, 0), x.created_at), '[]') from (
  select e.id, e.minute, nullif(e.added_minute, 0) as added, e.team_id, e.player_id,
         e.is_own_goal as own, e.is_penalty as pen, e.created_at,
         extract(epoch from e.created_at) as ca_ep, extract(epoch from e.updated_at) as ua_ep,
         trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')) as player,
         nullif(trim(coalesce(pa.name, '') || ' ' || coalesce(pa.surname, '')), '') as assist
    from public.match_events e left join public.players p on p.id = e.player_id
    left join public.players pa on pa.id = e.assist_player_id
   where e.match_id = {g.q(match_id)} and e.event_type = 'goal') x""")
    goals = json.loads(raw or '[]')
    for i, gl in enumerate(goals):
        gl['no'] = i + 1
        gl['team_name'] = home if gl['team_id'] == home_id else away
    return goals


def _windows(goals, period, ko, sh, narrow):
    raw = []
    for gl in goals:
        extra = (gl['added'] or 0) * 60
        if gl['minute'] > period:
            centres = [sh + (gl['minute'] - period) * 60 + extra]
            # 1. yarı uzatmasındaki gol çoğu zaman "35+3" yerine "37" diye
            # giriliyor: devre süresinden en çok 7 dk sonrası iki yarıda da aranır.
            if not gl['added'] and gl['minute'] <= period + AMBIGUOUS_MIN:
                centres.append(ko + gl['minute'] * 60)
        else:
            centres = [ko + gl['minute'] * 60 + extra]
        for centre in centres:
            raw.append({'start': max(0, centre - narrow), 'end': centre + narrow, 'goals': [gl]})
    raw.sort(key=lambda w: w['start'])
    merged = []
    for w in raw:
        if merged and w['start'] <= merged[-1]['end']:
            merged[-1]['end'] = max(merged[-1]['end'], w['end'])
            merged[-1]['goals'] += w['goals']
        else:
            merged.append(dict(w, goals=list(w['goals'])))
    return merged


def _gap_windows(missing, rows, goals, centre, duration):
    """Sıraya göre arama: ±5 dk'da bulunamayan gol, önceki ve sonraki bulunan
    golün arasında aranır (maç detayına dakika yanlış girilmiş olabilir)."""
    no_of = {gl['id']: gl['no'] for gl in goals}
    at = [(no_of[r['match_event_id']], r['_goal']) for r in rows
          if r['match_event_id'] in no_of and not r.get('_held')]
    ws = {}
    for gl in missing:
        before = [t for n, t in at if n < gl['no']]
        after = [t for n, t in at if n > gl['no']]
        start = max(before) + GAP_AFTER if before else 0
        end = min(after) - 5 if after else (duration or start + GAP_MAX)
        if end - start > GAP_MAX:
            start = int(max(start, min(centre(gl) - GAP_MAX // 2, end - GAP_MAX)))
            end = start + GAP_MAX
        start, end = int(start), int(end)
        if end - start < 30:
            continue
        ws.setdefault((start, end), {'start': start, 'end': end, 'goals': []})['goals'].append(gl)
    return sorted(ws.values(), key=lambda w: w['start'])


def _hold_replays(rows, used):
    """Aynı takımın REPLAY_GAP içindeki ikinci kesiti tekrar sayılır: onay
    bekler. Gol bağlantısı varsa önceki (canlı) kesite geçer ya da serbest kalır."""
    rows.sort(key=lambda r: r['_goal'])
    for i, r in enumerate(rows):
        if r.get('_held') or not r['team_id']:
            continue
        prev = next((p for p in reversed(rows[:i]) if not p.get('_held')
                     and p['team_id'] == r['team_id'] and r['_goal'] - p['_goal'] < REPLAY_GAP), None)
        if prev is None:
            continue
        r['_held'] = True
        if r['match_event_id']:
            if prev['match_event_id'] is None:
                for k in ('match_event_id', 'player_id', 'minute', 'added_minute'):
                    prev[k] = r[k]
            else:
                used.discard(r['match_event_id'])
            r['match_event_id'] = r['player_id'] = None


def _cap_by_team(rows, goals, side_of):
    """Her takımın kesiti attığı gol sayısını geçmez: önce gole bağlı olanlar,
    sonra güveni yüksek olanlar tutulur; fazlası onay bekler."""
    count = {}
    for gl in goals:
        count[side_of(gl)] = count.get(side_of(gl), 0) + 1
    for team in {r['team_id'] for r in rows if r['team_id']}:
        live = sorted((r for r in rows if r['team_id'] == team and not r.get('_held')),
                      key=lambda r: (r['match_event_id'] is None, RANK.get(r['confidence'], 3), r['_goal']))
        for r in live[count.get(team, 0):]:
            r['_held'] = True
    kept = sum(1 for r in rows if r['team_id'] and not r.get('_held'))
    for r in rows:
        if not r['team_id'] and not r.get('_held'):
            if kept >= len(goals):
                r['_held'] = True
            else:
                kept += 1


# --- bir maç ---------------------------------------------------------------------

def _ytdlp(video_id, name, f):
    """Bir biçimi arka planda indirir (Popen). Aynı yayından iki indirme aynı
    anda yapılınca YouTube 403 verebiliyor: sırayla çağrılır."""
    d = _dir(video_id)
    os.makedirs(d, exist_ok=True)
    return subprocess.Popen(
        [f'{g.BREW}/yt-dlp', '-q', '--no-warnings', '--no-playlist', '--live-from-start',
         '-f', f, '--merge-output-format', 'mp4', '-o', os.path.join(d, name),
         f'https://www.youtube.com/watch?v={video_id}'],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        env=dict(os.environ, PATH=f"{g.BREW}:{os.environ.get('PATH', '')}"))


def _wait(proc, video_id, name, f, retry=True):
    try:
        out, err = proc.communicate(timeout=FULL_TIMEOUT)
    except subprocess.TimeoutExpired:
        proc.kill()
        out, err = proc.communicate()
        err = f'{FULL_TIMEOUT // 3600} saatte inmedi. {err or ""}'
    if proc.returncode == 0 and os.path.exists(os.path.join(_dir(video_id), name)):
        return
    if retry:
        # Yarım kalan dosya (.part) kaldığı yerden devam eder.
        time.sleep(20)
        return _wait(_ytdlp(video_id, name, f), video_id, name, f, retry=False)
    raise RuntimeError(f'indirme ({name}): ' + (err or out).strip()[-300:])


def _download_full(video_id):
    """Maçın YouTube'a tek gidişi: tam yayın (varsa yeniden inmez)."""
    if not local_source(video_id):
        _wait(_ytdlp(video_id, 'full.mp4', FMT_FULL), video_id, 'full.mp4', FMT_FULL)


def _cut(src, start, end, out):
    # Gemini parçası: 480p / 30 kare (tam yayından küçültülür),
    # donanımla yeniden kodlanır ki kesim saniyesi tam olsun.
    _sh([f'{g.BREW}/ffmpeg', '-v', 'error', '-y', '-ss', str(start), '-i', src,
         '-t', str(end - start), '-vf', SCAN_FILTER, '-c:v', 'h264_videotoolbox', '-b:v', '700k',
         '-c:a', 'aac', '-b:a', '64k', '-movflags', '+faststart', out])


def _onayli_haric(mid, rows, duzenlenen=None):
    """Sorumlunun uygulamada onayladığı / elle eklediği gol kesiti (reviewed_by dolu, reddedilmemiş)
    silinmez; o gole yeni satır da eklenmez (yoksa aynı gol iki kez görünür: canlıda gizli hazırlanıp
    onaylanan video, 2026-12-25). duzenlenen (gol düzenlemesiyle yeniden tarama, 2026-12-31): kesiti
    reddedilmiş gole de yeni satır açılmaz; yalnız sonradan düzenlenen gollere açılır."""
    try:
        red = '' if duzenlenen is None else (
            " or (status = 'rejected' and not (match_event_id::text = any("
            f"{g.q('{' + ','.join(sorted(str(x) for x in duzenlenen)) + '}')}::text[])))")
        var = set(json.loads(g.psql(
            "select coalesce(json_agg(distinct match_event_id), '[]') from public.match_highlights "
            # elle eklenen (source 'manual') kesit onay beklerken de korunur (12-31: Boğaziçi/GOP elle kesitleri)
            f"where match_id = {g.q(mid)} and kind = 'goal' and (reviewed_by is not null or source = 'manual') "
            f"and (status <> 'rejected'{red}) and match_event_id is not null") or '[]'))
    except Exception as e:
        g.log('onaylı kesitler okunamadı:', str(e)[-150:])
        return rows
    return [r for r in rows if str(r.get('match_event_id')) not in var]


def _canli_tasi(mid, rows):
    """Canlıda hazırlanan gol videosu (canli_gol.py) yeni satıra taşınır: video yayında kalır ve
    tam yayından yenilenir ('yeniden' işareti: goal_clips yenisi hazır olunca doğrudan yazar;
    gol videosu bildirimi tekrar gitmez). Dönen: rows (yerinde güncellenir)."""
    try:
        eski = json.loads(g.psql(
            "select coalesce(json_object_agg(match_event_id, json_build_object('c', clip_url, 's', story_url, "
            "'r', clip_released_at, 'n', clip_notified_at)), '{}') from public.match_highlights "
            f"where match_id = {g.q(mid)} and source = 'ai' and reviewed_by is null "
            # Reddedilen canlı kesit (yanlış gol anı) taşınmaz: yoksa yeni satırda yeniden görünür.
            "and status <> 'rejected' "
            "and story_url is not null and match_event_id is not null") or '{}')
    except Exception as e:
        g.log('canlı gol videoları okunamadı:', str(e)[-150:])
        return rows
    for r in rows:
        e = eski.get(str(r.get('match_event_id')))
        if e:
            r.update(clip_url=e['c'], story_url=e['s'], clip_released_at=e['r'], clip_notified_at=e['n'],
                     clip_error='yeniden: canlı kesit tam yayından yenileniyor')
    return rows


class ModelKullanilamaz(Exception):
    """GOL BULMA MODELİ bu yayında çalışamadı: Gemini yoluna düşülür."""


def _giris_bilgisi(gl, m, period):
    """(girişin tam yayın sn'si, oto) ya da (None, False). 2026-12-31 Boğaziçi-Kuzeyin Aslanları: uygulamada 2. yarı 25 dk
    geç başlatıldı, 2. yarı golleri 30+17'..30+29' / 31' diye kaydedildi; dakika yanlış, giriş saati doğruydu.
    created_at uygulamada cihazın yerel saatiyle yazılıyor (Türkiye: +3 sa), updated_at sunucu saati: düzenlenmemiş
    satırda fark tam saattir ve gerçek giriş = updated_at. Sonradan düzenlenmiş satır (dakika/oyuncu değişti) None:
    insanın yazdığı dakikaya güvenilir. oto: dakika, uygulamanın giriş anında önerdiği dakikanın aynısı
    (MatchClock.liveMinuteParts; giriş penceresi açıkken geçen ≤3 dk + cihaz saati payı) -> dakika yalnız giriş
    saatinin hesabıdır, model çelişkide girişe bağlar."""
    ca, ua, ko = gl.get('ca_ep'), gl.get('ua_ep'), m.get('ko')
    if ca is None or ua is None or ko is None or m.get('ko_sec') is None:
        return None, False
    fark = float(ca) - float(ua)
    if abs(fark) > 14 * 3600 or abs(fark - round(fark / 3600) * 3600) > 90:
        return None, False                              # sonradan düzenlenmiş
    giris, ko = float(ua), int(ko)
    if not (ko - 600 <= giris <= ko + 3 * 3600):
        return None, False
    sh = int(m['sh']) if m.get('sh') is not None else None
    oneriler = set()
    for d in range(-180, 61, 15):
        t = giris + d
        bas, taban = (sh, period) if sh is not None and sh <= t else (ko, 0)
        dk = taban + max(0, int((t - bas) // 60)) + 1
        oneriler.add((min(dk, taban + period), max(0, dk - taban - period)))
    oto = bool(period) and (int(gl['minute']), int(gl['added'] or 0)) in oneriler
    return giris - (ko - int(m['ko_sec'])), oto


def _pencere_yaz(mid, pencere):
    """Gol bulma modeli kesit penceresi dosyası. 2026-12-31: yeniden taramada onaylı / elle eklenmiş kesitlerin
    pencereleri (satırları korunur) dosyada kalır; yalnız diğerleri yenilenir."""
    import gol_bulma_modeli as gbm
    yol = gbm.kayit_yolu(mid)
    try:
        eski = json.load(open(yol))
        kor = set(json.loads(g.psql(
            "select coalesce(json_agg(distinct start_sec), '[]') from public.match_highlights "
            f"where match_id = {g.q(mid)} and kind = 'goal' and (reviewed_by is not null or source = 'manual') "
            "and status <> 'rejected' and start_sec is not null") or '[]'))
        kalan = {k: v for k, v in eski.items() if k.lstrip('-').isdigit() and int(k) in kor}
    except (OSError, ValueError):
        kalan = {}
    yeni = dict(pencere)
    yeni.update(kalan)                                  # aynı başlangıçta korunan kesitin penceresi geçerli
    with open(yol, 'w') as f:
        json.dump(yeni, f)


def scan_match_local(m, duzenlenen=None):
    """0 TL yerel gol taraması: GOL BULMA MODELİ (gol_bulma_modeli/).

    Girilen her golün (dakika + takım) tam yayındaki saniyesi skorbord saati,
    skor değişimi, gol tekrarı ↔ canlı görüntü eşleşmesi ve spiker sesiyle
    bulunur; Gemini'ye gidilmez. Kesit penceresi (peş peşe gol kuralı dahil)
    gol_bulma_modeli kayıt dosyasına yazılır, goal_clips.cut_source okur.
    Skorbord okunamayan yayında ya da bulunamayan gol olursa
    ModelKullanilamaz (çağıran Gemini yoluna geçer).
    LOCAL_GOAL_SCAN=1 ile etkinleşir.
    """
    import gol_bulma_modeli as gbm

    mid, vid = m['id'], m['video_id']
    t0 = time.time()
    goals = _goals(mid, m['home_team_id'], m['home'], m['away'])
    src = scan_source(vid)
    if not src:
        raise RuntimeError('tam yayın dosyası yok')
    if not goals:
        raise ModelKullanilamaz('gol yok')

    def side_home(gl):
        return (gl['team_id'] == m['home_team_id']) != bool(gl['own'])

    # 2026-12-27: 2. yarı golü skorbordun 2. yarı başlangıcına göre aranır (yari/devre); işaret puanlaması
    # için golle gelen skor (beklenen), golü atanın ve diğer golleri atanların adları.
    period = int(m.get('period') or 0)
    ev = dep = 0
    girdi = []
    for gl in goals:
        if side_home(gl):
            ev += 1
        else:
            dep += 1
        giris, oto = _giris_bilgisi(gl, m, period)
        girdi.append({'dk': int(gl['minute']) + int(gl['added'] or 0),
                      'taraf': 'ev' if side_home(gl) else 'dep',
                      'yari': 2 if period and int(gl['minute']) > period else 1, 'devre': period or None,
                      'giris': giris, 'oto': oto,
                      'beklenen': (ev, dep), 'ad': gl.get('player'),
                      'digerleri': [x.get('player') for x in goals
                                    if x['id'] != gl['id'] and x.get('player_id') != gl.get('player_id')]})
    sonuc = gbm.golleri_bul(src, girdi, os.path.join(_dir(vid), 'gol_bulma_modeli'), log=g.log)
    if sonuc is None:
        raise ModelKullanilamaz('skorbord okunamadı ya da gol bulunamadı')

    g.psql(f"""
insert into public.match_highlight_jobs (match_id, status, video_id, mode, model, found, error,
  cost_usd, kickoff_sec, second_half_sec, requested_by, started_at, finished_at, scan_count)
values ({g.q(mid)}, 'running', {g.q(vid)}, 'local_ensemble', 'gol_bulma_modeli', null, null, 0,
  {m['ko_sec']}, {m['sh_sec'] if m.get('sh_sec') is not None else 'null'}, null, now(), null, 0)
on conflict (match_id) do update set status = 'running', video_id = excluded.video_id,
  mode = 'local_ensemble', model = 'gol_bulma_modeli', found = null, error = null, cost_usd = 0,
  kickoff_sec = excluded.kickoff_sec, second_half_sec = excluded.second_half_sec,
  requested_by = null, started_at = now(), finished_at = null, stream_deleted_at = null""")
    _attempt(mid, 'start', None, 'bilgisayar: gol bulma modeli (0 TL)')

    rows, used, pencere = [], set(), {}
    for gl, r in zip(goals, sonuc):
        if r.get('t') is None:
            gl['neden'] = r.get('neden')
            g.log(f"gol bulunamadı: {gl['minute']}' {gl.get('player') or ''} — {r.get('neden') or '?'}")
            continue                                   # kesit yok; eksik uyarısı aşağıda
        g.log(f"gol: {gl['minute']}' {gl.get('player') or ''} → {round(r['t'])} sn · {r.get('isaret') or r.get('kanit')}"
              + (' · giriş saatine göre (dakika yayın saatine oturmadı)' if r.get('giris_bagli') else ''))
        st, en = int(r['s']), int(math.ceil(r['e']))
        pencere[str(st)] = [r['s'], r['e']]
        used.add(gl['id'])
        rows.append({
            'match_id': mid, 'kind': 'goal', 'match_event_id': gl['id'],
            'team_id': m['home_team_id'] if side_home(gl) else m['away_team_id'],
            'player_id': gl['player_id'],
            'minute': gl['minute'], 'added_minute': gl['added'], 'video_id': vid,
            'start_sec': st, 'end_sec': en,
            'description': None,
            # işaret puanı: kesin = yüksek, 3+ = orta, altı = düşük (puan yoksa eski kural)
            'confidence': ('high' if r.get('kesin') else 'medium' if r['puan'] >= 3 else 'low')
                          if r.get('puan') is not None else ('high' if r['kanit'] == 'tekrar' else 'medium'),
            'status': 'approved' if m['auto_publish'] else 'pending',
            'source': 'ai',
        })
    _pencere_yaz(mid, pencere)
    missing = [x for x in goals if x['id'] not in used]
    needs_review = bool(goals) and (len(goals) - len(missing)) * 2 < len(goals)
    if missing:
        _missing_alert(m, missing, len(goals))
    g.psql(f"""
begin;
delete from public.match_highlights where match_id = {g.q(mid)} and source = 'ai' and reviewed_by is null;
insert into public.match_highlights (match_id, kind, match_event_id, team_id, player_id, minute,
  added_minute, video_id, start_sec, end_sec, description, confidence, status, source,
  clip_url, story_url, clip_released_at, clip_notified_at, clip_error)
select match_id, kind, match_event_id, team_id, player_id, minute, added_minute, video_id,
       start_sec, end_sec, description, confidence, status, source,
       clip_url, story_url, clip_released_at, clip_notified_at, clip_error
  from json_to_recordset({g.q(json.dumps(_canli_tasi(mid, _onayli_haric(mid, rows, duzenlenen))))}::json) as x(match_id uuid, kind text,
       match_event_id uuid, team_id uuid, player_id uuid, minute int, added_minute int,
       video_id text, start_sec int, end_sec int, description text, confidence text,
       status text, source text, clip_url text, story_url text, clip_released_at timestamptz,
       clip_notified_at timestamptz, clip_error text);
update public.match_highlight_jobs set status = 'done', found = {len(rows)}, missing = {len(missing)},
  needs_review = {'true' if needs_review else 'false'}, cost_usd = 0, finished_at = now()
 where match_id = {g.q(mid)};
commit;""")
    _attempt(mid, 'done', 200, f'{len(rows)} kesit, {len(missing)} eksik (yerel 0 TL, {round(time.time() - t0)} sn)')
    return 0.0, len(rows), len(missing), 0


def scan_match(m, model, limits, spent):
    """Bir maçı analiz eder; highlights satırlarını yazar. Dönen: maliyet."""
    mid, vid = m['id'], m['video_id']
    t0 = time.time()
    goals = _goals(mid, m['home_team_id'], m['home'], m['away'])
    period, ko, sh = int(m['period']), m['ko_sec'], m['sh_sec']
    duration = m.get('duration') or 0
    covered = []
    for gl in goals:
        c = (sh + (gl['minute'] - period) * 60) if gl['minute'] > period else ko + gl['minute'] * 60
        if c >= 15 and (not duration or c <= duration - 5):
            covered.append(gl)
    windows = _windows(covered, period, ko, sh, NARROW) if covered else []
    planned = sum(_estimate(w['end'] - w['start']) for w in windows)
    if planned > limits['perMatch']:
        raise RuntimeError(f"Tahmini maliyet ({planned:.2f} $) maç başı sınırı aşıyor.")
    if spent + planned > limits['monthly']:
        raise RuntimeError(f"Aylık YZ bütçesi doldu ({spent:.2f} / {limits['monthly']:.2f} $).")

    g.psql(f"""
insert into public.match_highlight_jobs (match_id, status, video_id, mode, model, found, error,
  cost_usd, kickoff_sec, second_half_sec, requested_by, started_at, finished_at, scan_count)
values ({g.q(mid)}, 'running', {g.q(vid)}, 'events', {g.q(model)}, null, null, 0, {ko},
  {sh if sh is not None else 'null'}, null, now(), null, 0)
on conflict (match_id) do update set status = 'running', video_id = excluded.video_id,
  mode = 'events', model = excluded.model, found = null, error = null, cost_usd = 0,
  kickoff_sec = excluded.kickoff_sec, second_half_sec = excluded.second_half_sec,
  requested_by = null, started_at = now(), finished_at = null, stream_deleted_at = null""")
    _attempt(mid, 'start', None, 'bilgisayar: tam yayın indirildi')

    src = scan_source(vid)
    if not src:
        raise RuntimeError('tam yayın dosyası yok')
    usages = []

    def scan(ws):
        """Parçaları aynı anda tarar. Bir parça hata verirse yalnız onun
        golleri bulunamamış sayılır (eksik gol uyarısı gider); hepsi hata
        verirse maç hata olur ve yeniden denenir."""
        def one(w):
            part = os.path.join(_dir(vid), f"w{w['start']}_{w['end']}.mp4")
            try:
                _cut(src, w['start'], w['end'], part)
                f = _upload(part)
                try:
                    data, usage = _ask(model, f, _prompt(m['home'], m['away'], w['goals']),
                                       w['end'] - w['start'])
                finally:
                    try:
                        _req(f"{API}/v1beta/{f['name']}", method='DELETE')
                    except Exception:
                        pass
            except Exception as e:
                return w, None, e
            finally:
                if os.path.exists(part):
                    os.remove(part)
            usages.append(usage)
            return w, (data.get('goller') or []), None
        with cf.ThreadPoolExecutor(6) as ex:
            results = list(ex.map(one, ws))
        errors = [e for _, _, e in results if e is not None]
        if errors and len(errors) == len(results):
            raise errors[0]
        for w, _, e in results:
            if e is not None:
                g.log(f"gol parçası taranamadı ({fmt(w['start'])}-{fmt(w['end'])}):", str(e)[-150:])
        return [(w, found) for w, found, e in results if e is None]

    rows, used, seen = [], set(), []

    def side_of(gl):
        if gl['own']:
            return m['away_team_id'] if gl['team_id'] == m['home_team_id'] else m['home_team_id']
        return gl['team_id']

    def collect(results):
        for w, found in results:
            # Zamana göre: canlı gol tekrarından önce gelir, gol bağlantısını o alır.
            for f in sorted(found, key=lambda f: to_sec(f.get('gol_ani')) or 0):
                rel = to_sec(f.get('gol_ani'))
                if rel is None or f.get('tekrar') is True:
                    continue
                goal = w['start'] + rel
                if goal < w['start'] - 30 or goal > w['end'] + 30:
                    continue
                if any(abs(s - goal) < 20 for s in seen):
                    continue
                seen.append(goal)
                st = to_sec(f.get('baslangic'))
                st = None if st is None else w['start'] + st
                if st is None or st > goal - 3 or st < goal - 30:
                    st = goal - 12
                st = max(0, max(st, goal - 12))
                tn = (f.get('atan_takim') or '').lower()
                found_team = (m['home_team_id'] if tn and tn in m['home'].lower() else
                              m['away_team_id'] if tn and tn in m['away'].lower() else None)
                ev = None
                if f.get('olay_no') is not None:
                    ev = next((x for x in covered if x['no'] == f['olay_no'] and x['id'] not in used), None)
                    # Diğer takımın golüne bağlanmaz (kendi kalesine gol hariç).
                    if ev and found_team and not ev['own'] and side_of(ev) != found_team:
                        ev = None
                if ev is None:
                    free = [x for x in w['goals'] if x['id'] not in used]
                    same = [x for x in free if found_team and side_of(x) == found_team]
                    ev = same[0] if same else (free[0] if len(free) == 1 and not found_team else None)
                if ev:
                    used.add(ev['id'])
                team = side_of(ev) if ev else found_team
                minute = ev['minute'] if ev else None
                if minute is None:
                    try:
                        minute = int(str(f.get('mac_dakikasi') or '').split(':')[0])
                    except ValueError:
                        minute = None
                rows.append({
                    'match_id': mid, 'kind': 'goal', 'match_event_id': ev['id'] if ev else None,
                    'team_id': team, 'player_id': ev['player_id'] if ev else None,
                    'minute': minute, 'added_minute': ev['added'] if ev else None,
                    'video_id': vid, 'start_sec': st, 'end_sec': st + CLIP_SEC,
                    'description': (f.get('aciklama') or '').strip() or None,
                    'confidence': CONFIDENCE.get(f.get('guven') or ''),
                    'status': 'approved' if m['auto_publish'] else 'pending', 'source': 'ai',
                    '_goal': goal})

    def centre(gl):
        return (sh + (gl['minute'] - period) * 60) if gl['minute'] > period else ko + gl['minute'] * 60

    try:
        if windows:
            collect(scan(windows))
        _hold_replays(rows, used)
        missing = [x for x in covered if x['id'] not in used]
        if missing:
            retry = _windows(missing, period, ko, sh, RETRY_WINDOW)
            extra = sum(_estimate(w['end'] - w['start']) for w in retry)
            if sum(u['cost'] for u in usages) + extra <= limits['perMatch']:
                collect(scan(retry))
                _hold_replays(rows, used)
            missing = [x for x in covered if x['id'] not in used]
        if missing:
            # Dakika yanlış girilmiş olabilir: önceki ve sonraki golün arası.
            gaps = _gap_windows(missing, rows, goals, centre, duration)
            extra = sum(_estimate(w['end'] - w['start']) for w in gaps)
            if gaps and sum(u['cost'] for u in usages) + extra <= limits['perMatch']:
                try:
                    collect(scan(gaps))
                    _hold_replays(rows, used)
                except Exception as e:
                    g.log('sıraya göre gol araması yapılamadı:', str(e)[-150:])
            missing = [x for x in covered if x['id'] not in used]
    except Exception:
        _log_usage(mid, model, usages)
        raise
    # Takım bazında sayı; tekrar şüphelileri ve fazlası düşük güvenle onay bekler.
    _cap_by_team(rows, goals, side_of)
    held = 0
    for r in rows:
        if r.pop('_held', False):
            r['confidence'], r['status'] = 'low', 'pending'
            held += 1
        r.pop('_goal', None)
    cost = sum(u['cost'] for u in usages)
    needs_review = bool(covered) and (len(covered) - len(missing)) * 2 < len(covered)
    _log_usage(mid, model, usages)
    g.psql(f"""
begin;
delete from public.match_highlights where match_id = {g.q(mid)} and source = 'ai' and reviewed_by is null;
insert into public.match_highlights (match_id, kind, match_event_id, team_id, player_id, minute,
  added_minute, video_id, start_sec, end_sec, description, confidence, status, source,
  clip_url, story_url, clip_released_at, clip_notified_at, clip_error)
select match_id, kind, match_event_id, team_id, player_id, minute, added_minute, video_id,
       start_sec, end_sec, description, confidence, status, source,
       clip_url, story_url, clip_released_at, clip_notified_at, clip_error
  from json_to_recordset({g.q(json.dumps(_canli_tasi(mid, _onayli_haric(mid, rows))))}::json) as x(match_id uuid, kind text,
       match_event_id uuid, team_id uuid, player_id uuid, minute int, added_minute int,
       video_id text, start_sec int, end_sec int, description text, confidence text,
       status text, source text, clip_url text, story_url text, clip_released_at timestamptz,
       clip_notified_at timestamptz, clip_error text);
update public.match_highlight_jobs set status = 'done', found = {len(rows)}, missing = {len(missing)},
  needs_review = {'true' if needs_review else 'false'}, cost_usd = {cost:.5f}, finished_at = now()
 where match_id = {g.q(mid)};
commit;""")
    _attempt(mid, 'done', 200, f'{len(rows)} kesit ({held} onay bekliyor), {len(missing)} eksik '
                               f'(bilgisayar, {round(time.time() - t0)} sn)')
    if missing:
        _missing_alert(m, missing, len(covered))
    if needs_review:
        g.psql(f"select public.highlights_review_notify({g.q(mid)}, "
               f"{g.q(f'{len(covered)} golden {len(covered) - len(missing)} tanesi yayında bulundu; kesitleri kontrol edin.')})")
    return cost, len(rows) - held, len(missing), held


def _missing_alert(m, missing, total):
    """Bulunamayan her gol için adminlere Telegram uyarısı (tek gol bile)."""
    lines = []
    for x in missing:
        mn = f"{x['minute']}+{x['added']}" if x['added'] else f"{x['minute']}"
        lines.append(f"{mn}' {x.get('player') or '?'} ({x.get('team_name') or '?'})"
                     + (f" — {x['neden']}" if x.get('neden') else ''))
    text = (f"⚠️ Gol kesiti bulunamadı\n{m['home']} - {m['away']}\n"
            f"{total} golden {total - len(missing)} tanesi bulundu. Eksik:\n"
            + '\n'.join(lines)
            + "\nGol Kesitleri › Gol Ekle ile videodaki dakikayı girebilirsin.")
    try:
        g.psql("select public.telegram_notify(array(select user_id from public.admins "
               f"where user_id is not null), {g.q(text)})")
    except Exception as e:
        g.log('eksik gol uyarısı gönderilemedi:', str(e)[-200:])


def _log_usage(mid, model, usages):
    for u in usages:
        g.psql("insert into public.ai_usage_log (match_id, model, purpose, text_tokens, video_tokens, "
               f"audio_tokens, output_tokens, cost_usd) values ({g.q(mid)}, {g.q(model)}, 'goals', "
               f"{u['text']}, {u['video']}, {u['audio']}, {u['output']}, {u['cost']:.5f})")
    del usages[:]


def _settings():
    raw = g.psql("select coalesce(json_object_agg(key, value), '{}') from public.app_private_settings "
                 "where key in ('ai_model_id_clips', 'ai_model_clips', 'ai_clip_max_usd_per_match', "
                 "'ai_clip_monthly_usd')")
    s = json.loads(raw or '{}')

    def num(k, d):
        try:
            v = float(s.get(k))
            return v if v > 0 else d
        except (TypeError, ValueError):
            return d
    model = str(s.get('ai_model_id_clips') or '').strip() or \
        MODELS.get(str(s.get('ai_model_clips') or '').strip(), MODELS['flash'])
    return model, {'perMatch': num('ai_clip_max_usd_per_match', 0.5),
                   'monthly': num('ai_clip_monthly_usd', 5)}


ONAY_BEKLET = os.path.expanduser('~/Library/Application Support/LigMasasi/gol_onay_beklet.txt')


def _onay_beklet():
    """Golleri otomatik yayınlanmayacak maçlar (satır başına bir maç kimliği; '#' açıklama).
    Turnuva otomatik yayında olsa da bu maçların gol kesitleri 'pending' yazılır."""
    try:
        return {s.split('#', 1)[0].strip() for s in open(ONAY_BEKLET)} - {''}
    except OSError:
        return set()


def run_all():
    """Uygun maçları indirir ve analiz eder (goal_clips.py çağırır). Dönen:
    işlenmeyi bekleyen maç sayısı (bilgisayar uyumasın diye)."""
    if not _key():
        return 0
    _recover_stale()
    try:
        cands = json.loads(g.psql(CANDIDATES) or '[]')
    except Exception as e:
        g.log('hızlı yol: adaylar okunamadı:', str(e)[-200:])
        return 0
    waiting = 0
    beklet = _onay_beklet()
    for m in cands:
        if m['id'] in beklet:          # 2026-12-27 (kullanıcı): bu maçın golleri onayına kadar beklesin
            m['auto_publish'] = False
        vid = youtube_id(m.get('url'))
        if not vid:
            continue
        meta = _meta(vid)
        if meta.get('tries', 0) >= MAX_TRIES or meta.get('done'):
            continue
        # Canlı kayıt sürüyor / tam yayına çevriliyor: YouTube'a gidilmez, beklenir (2026-12-25).
        if canli_kayit_suruyor(m['id']):
            waiting += 1
            continue
        # Yayın bir kez indiyse (sonra silinmiş olsa bile) YouTube'a gidilmez.
        have = scan_source(vid)
        if not have and downloaded_before(vid):
            continue
        waiting += 1
        info = meta.get('info')
        if not (info and have):
            # Yeniden denemede (Gemini hatası) indirilmiş dosya ve bilgi
            # kullanılır; YouTube'a yalnız ilk seferde sorulur.
            if youtube_blocked() or time.time() < meta.get('next_probe', 0) or g.disk_dolu():
                continue
            try:
                info = json.loads(_sh([f'{g.BREW}/yt-dlp', '-j', '--skip-download', '--no-warnings',
                                       '--no-playlist', f'https://www.youtube.com/watch?v={vid}'],
                                      timeout=120))
            except Exception as e:
                note_youtube_error(str(e))
                g.log('hızlı yol: yayın bilgisi alınamadı', m['id'][:8], str(e)[-150:])
                continue
            if info.get('live_status') in ('is_live', 'is_upcoming'):
                # Yayın sürüyor: 20 dk sonra yeniden sorulur.
                meta['next_probe'] = time.time() + 20 * 60
                _live_warn(m, meta)
                _save_meta(vid, meta)
                continue
            info = {k: info.get(k) for k in ('release_timestamp', 'timestamp', 'duration')}
        start = info.get('release_timestamp') or info.get('timestamp')
        if not start:
            continue
        goals_after_half = int(g.psql(
            f"select count(*) from public.match_events where match_id = {g.q(m['id'])} "
            f"and event_type = 'goal' and minute > {int(m['period'])}") or 0)
        if goals_after_half and m.get('sh') is None:
            continue   # 2. yarı saati yok: sunucunun yolu (başlangıç tespiti) halleder
        m.update(video_id=vid, ko_sec=int(m['ko']) - int(start),
                 sh_sec=(int(m['sh']) - int(start)) if m.get('sh') else None,
                 duration=info.get('duration'))
        meta.update(match_id=m['id'], ko=int(m['ko']), tries=meta.get('tries', 0) + 1,
                    started=time.time(), info=info)
        _save_meta(vid, meta)
        name = f"{g.short(m['home'])}-{g.short(m['away'])}"
        try:
            t0 = time.time()
            _download_full(vid)
            _ledger_mark(vid, ok=True)
            t_dl = round(time.time() - t0)
            model, limits = _settings()
            spent = float(g.psql("select coalesce(sum(cost_usd), 0) from public.ai_usage_log "
                                 "where created_at >= date_trunc('month', now() at time zone 'UTC') "
                                 "at time zone 'UTC'") or 0)
            t1 = time.time()
            res = None
            if os.environ.get('LOCAL_GOAL_SCAN') == '1':
                try:
                    res = scan_match_local(m)
                except ModelKullanilamaz as e:
                    g.log('gol bulma modeli kullanılamadı, Gemini yolu:', name, str(e))
            cost, found, missing, held = res or scan_match(m, model, limits, spent)
            t_an = round(time.time() - t1)
            # Önemli anlar sezonda kapalıysa tamam sayılır.
            meta.update(done=True, finished=time.time(), moments=bool(m.get('moments')),
                        moments_done=not m.get('moments'))
            _save_meta(vid, meta)
            canli = meta.get('canli_kayit')
            g.log(f'hızlı yol: {name} ' + ('canlı kayıttan (YouTube yok)' if canli else f'{FULL_HEIGHT}p indirme {t_dl} sn')
                  + f', analiz {t_an} sn, {found} gol ({missing} eksik, {held} onay bekliyor), {cost:.3f} $')
            g.notify_admins(
                f"📥 {m['home']} - {m['away']}\n"
                + ("Tam yayın maçın canlı kaydından hazır (YouTube'a gidilmedi). " if canli else
                   f"Yayın bilgisayara indi ({FULL_HEIGHT}p, {max(1, round(t_dl / 60))} dk). ")
                + f"Gol taraması: {found} gol bulundu" + (f", {missing} eksik" if missing else ", eksik yok")
                + (f"; {held} kesit tekrar/fazla olabilir, onay bekliyor" if held else "")
                + f" ({cost:.2f} $). Gol videoları hazırlanıyor.\n" + kesit_ozeti(m['id']))
            # Önemli anlar: gollerden sonra, aynı yerel dosyadan.
            if m.get('moments'):
                _scan_moments(vid, meta, name)
        except Exception as e:
            note_youtube_error(str(e))
            msg = f'bilgisayar: {str(e)[-300:]}'
            g.log('hızlı yol HATA:', name, msg)
            try:
                g.psql(f"update public.match_highlight_jobs set status = 'error', error = {g.q(msg)}, "
                       f"finished_at = now() where match_id = {g.q(m['id'])} and status = 'running'")
                _attempt(m['id'], 'run', None, msg)
            except Exception:
                pass
            # Yayın silinmez: goller ve önemli anlar bitmeden tam yayın
            # bilgisayarda kalır (yeniden deneme buradan yapılır).
            if meta.get('tries', 0) >= MAX_TRIES:
                g.notify_admins(f"⚠️ {m['home']} - {m['away']}\nGol taraması {MAX_TRIES} denemede "
                                f"başarısız; videolar hazırlanamadı. Yayın bilgisayarda saklanıyor.\n"
                                f"Son hata: {msg[-150:]}")
    _yeniden_tara()
    return waiting + _retry_moments()


YENIDEN_EN_COK = 3   # maç başına gol düzenlemesiyle yeniden tarama sınırı
DUZENLENEN = """
select coalesce(json_agg(x), '[]') from (
  select m.id, m.home_team_id, m.away_team_id, j.video_id,
         extract(epoch from m.kickoff_at)::bigint as ko,
         extract(epoch from m.second_half_at)::bigint as sh,
         coalesce(nullif(s.match_period_duration, 0), 45) as period,
         s.ai_clips_auto_publish is not false as auto_publish,
         th.name as home, ta.name as away,
         (select json_agg(e.id) from public.match_events e
           where e.match_id = m.id and e.event_type = 'goal'
             and e.updated_at > j.finished_at + interval '1 minute') as duzenlenen
    from public.match_highlight_jobs j
    join public.matches m on m.id = j.match_id
    join public.seasons s on s.id = m.season_id
    join public.teams th on th.id = m.home_team_id
    join public.teams ta on ta.id = m.away_team_id
   where j.status = 'done' and j.mode = 'local_ensemble' and j.video_id is not null
     and j.finished_at > now() - interval '3 days' and m.kickoff_at is not null
     and exists (select 1 from public.match_events e
                  where e.match_id = m.id and e.event_type = 'goal'
                    and e.updated_at > j.finished_at + interval '1 minute')
   order by j.finished_at limit 3
) x
"""


def _yeniden_tara():
    """2026-12-31 (Boğaziçi-Kuzeyin Aslanları: dakikalar maç sonu taramasından sonra düzeltildi, kesitler yanlış
    kaldı): taramadan SONRA gol girildi ya da dakikası/oyuncusu düzenlendiyse maç yerel tam yayından bir kez daha
    taranır. Yalnız gol bulma modeli (Gemini'ye gidilmez), önemli anlara dokunulmaz; onaylı / elle eklenmiş kesitler
    korunur, reddedilen kesit yalnız o gol düzenlendiyse yeniden açılır. Tam yayın silindiyse, canlı kayıt sürüyorsa
    ya da maçta YENIDEN_EN_COK kez yapıldıysa atlanır."""
    if os.environ.get('LOCAL_GOAL_SCAN') != '1':
        return
    try:
        rows = json.loads(g.psql(DUZENLENEN) or '[]')
    except Exception as e:
        g.log('yeniden tarama: liste okunamadı:', str(e)[-200:])
        return
    beklet = _onay_beklet() if rows else set()
    for m in rows:
        vid = m['video_id']
        meta = _meta(vid)
        info = meta.get('info') or {}
        start = info.get('release_timestamp') or info.get('timestamp')
        n = int(meta.get('yeniden', 0))
        if not start or n >= YENIDEN_EN_COK or not scan_source(vid) or canli_kayit_suruyor(m['id']):
            continue
        meta['yeniden'] = n + 1                         # sayaç önce: hata döngüye girmesin
        _save_meta(vid, meta)
        if m['id'] in beklet:
            m['auto_publish'] = False
        m.update(ko_sec=int(m['ko']) - int(start),
                 sh_sec=(int(m['sh']) - int(start)) if m.get('sh') else None)
        name = f"{g.short(m['home'])}-{g.short(m['away'])}"
        duz = set(m.get('duzenlenen') or [])
        g.log(f'yeniden tarama: {name} — taramadan sonra {len(duz)} gol düzenlendi/girildi')
        try:
            t0 = time.time()
            _, found, missing, _ = scan_match_local(m, duzenlenen=duz)
            g.log(f'yeniden tarama: {name} {found} gol ({missing} eksik), {round(time.time() - t0)} sn')
            g.notify_admins(f"🔁 {m['home']} - {m['away']}\nGoller maç sonu taramasından sonra düzenlendiği için "
                            f"kesitler yeniden arandı: {found} gol bulundu" + (f", {missing} eksik" if missing else "")
                            + ". Onaylı ve elle eklenen kesitlere dokunulmadı.\n" + kesit_ozeti(m['id']))
        except ModelKullanilamaz as e:
            g.log('yeniden tarama: gol bulma modeli kullanılamadı', name, str(e))
            g.psql(f"update public.match_highlight_jobs set finished_at = now() where match_id = {g.q(m['id'])} "
                   "and status = 'done'")
        except Exception as e:
            g.log('yeniden tarama HATA:', name, str(e)[-300:])
            # Eski kesitler duruyor: iş 'done'a döner (uygulamada "başarısız" görünmesin), tekrar tetiklenmez.
            try:
                g.psql(f"update public.match_highlight_jobs set status = 'done', finished_at = now() "
                       f"where match_id = {g.q(m['id'])} and status in ('running', 'done')")
            except Exception:
                pass


def kesit_ozeti(mid):
    """Telegram için gol videolarının gerçek durumu: '4 onaylı · 1 onay bekliyor · 1 videosuz'.
    2026-12-31 GOP-Sivas: "5 gol bulundu" mesajı onay bekleyen 13' golünü yayında sanıldırmıştı."""
    try:
        r = json.loads(g.psql(f"""
select json_build_object(
  'onayli', (select count(*) from public.match_clips c where c.match_id = {g.q(mid)} and c.kind = 'goal'
              and c.status = 'approved'),
  'bekleyen', (select count(*) from public.match_clips c where c.match_id = {g.q(mid)} and c.kind = 'goal'
                and c.status = 'pending'),
  'videosuz', (select count(*) from public.match_events e where e.match_id = {g.q(mid)} and e.event_type = 'goal'
                and not exists (select 1 from public.match_clips c where c.match_event_id = e.id
                                 and c.kind = 'goal' and c.status <> 'rejected')))""") or '{}')
    except Exception as e:
        g.log('kesit durumu okunamadı:', str(e)[-150:])
        return ''
    parca = [f"{r.get('onayli', 0)} onaylı"]
    if r.get('bekleyen'):
        parca.append(f"{r['bekleyen']} onay bekliyor")
    if r.get('videosuz'):
        parca.append(f"{r['videosuz']} videosuz")
    return 'Gol videoları: ' + ' · '.join(parca) + '.'


# --- Eksik Golü Bul (2026-12-31, Yönetim Paneli / Maç Masası › Maç Özeti) -----------------------
# Yetkili "Eksik Golü Bul"a basar (match_summary_find_missing) → mac_ozeti.isle (2 dk'da bir) buradan
# çağırır. Videosu olmayan her gol, önceki ve sonraki golün kesitleri arasındaki bölümde aranır
# (gol_bulma_modeli.eksik_bul; tüm yayın taranmaz). Bulunan gol ONAYA düşer: satır 'pending', inceleme
# MP4'ü review_clip_url'de (yayına açılmaz, bildirim gitmez) + adminlere Telegram videosu. Sonuç
# match_summary_requests.find_result'a yazılır (uygulamadaki özet penceresi gösterir).
EKSIK_ISTEK_SQL = """
select coalesce(json_agg(x), '[]') from (
  select r.match_id from public.match_summary_requests r
   where r.find_requested_at is not null and r.find_started_at is null and r.find_finished_at is null
   order by r.find_requested_at limit 1) x
"""
EKSIK_YARIM_SQL = """
update public.match_summary_requests
   set find_finished_at = now(), updated_at = now(),
       find_result = '[{"ok": false, "neden": "arama yarıda kaldı (bilgisayar kapandı ya da yeniden başladı); yeniden deneyin"}]'::jsonb
 where find_started_at < now() - interval '45 minutes' and find_finished_at is null
"""
EKSIK_MAC_SQL = """
select row_to_json(x) from (
  select m.id, m.home_team_id, m.away_team_id, j.video_id, j.kickoff_sec,
         coalesce(nullif(s.match_period_duration, 0), 45) as period,
         th.name as home, ta.name as away,
         coalesce(j.status = 'done' and j.stream_deleted_at is null, false) as stream,
         (select coalesce(json_agg(json_build_object('ev', c.match_event_id, 's', c.start_sec, 'e', c.end_sec)), '[]')
            from public.match_clips c
           where c.match_id = m.id and c.kind = 'goal' and c.status <> 'rejected'
             and c.match_event_id is not null) as kesitler
    from public.matches m
    join public.seasons s on s.id = m.season_id
    join public.teams th on th.id = m.home_team_id
    join public.teams ta on ta.id = m.away_team_id
    left join public.match_highlight_jobs j on j.match_id = m.id
   where m.id = {mid}) x
"""


def eksik_istekleri():
    """Sıradaki tek 'Eksik Golü Bul' isteği (mac_ozeti.isle her turda çağırır). Yarıda kalan istek
    45 dk sonra hata sonucuyla kapanır (yetkili yeniden basabilir)."""
    if os.environ.get('LOCAL_GOAL_SCAN') == '0':
        return
    try:
        g.psql(EKSIK_YARIM_SQL)
        rows = json.loads(g.psql(EKSIK_ISTEK_SQL) or '[]')
    except Exception as e:
        g.log('eksik gol istekleri okunamadı:', str(e)[-200:])
        return
    for r in rows:
        eksik_gol_bul(r['match_id'])


def eksik_gol_bul(mid):
    g.psql(f"update public.match_summary_requests set find_started_at = now(), updated_at = now() "
           f"where match_id = {g.q(mid)}")
    t0 = time.time()
    try:
        sonuc = _eksik_bul(mid)
    except Exception as e:
        g.log('eksik gol arama HATA:', str(e)[-300:])
        sonuc = [{'ok': False, 'neden': 'arama hata verdi: ' + str(e)[-120:]}]
    g.psql(f"update public.match_summary_requests set find_finished_at = now(), updated_at = now(), "
           f"find_result = {g.q(json.dumps(sonuc, ensure_ascii=False))}::jsonb where match_id = {g.q(mid)}")
    g.log(f'eksik gol arama: maç {mid[:8]} {sum(1 for x in sonuc if x.get("ok"))}/{len(sonuc)} bulundu, '
          f'{round(time.time() - t0)} sn')
    return sonuc


def _eksik_bul(mid):
    import gol_bulma_modeli as gbm
    m = json.loads(g.psql(EKSIK_MAC_SQL.format(mid=g.q(mid))) or 'null')
    if not m:
        return [{'ok': False, 'neden': 'maç bulunamadı'}]
    vid = m.get('video_id')
    src = scan_source(vid) if vid else None
    if not m.get('stream') or not src or not os.path.exists(src):
        return [{'ok': False, 'neden': 'maçın yayın kaydı bilgisayarda yok'}]
    if canli_kayit_suruyor(mid):
        return [{'ok': False, 'neden': 'maçın canlı kaydı sürüyor; maç bitince yeniden deneyin'}]
    goals = _goals(mid, m['home_team_id'], m['home'], m['away'])
    kes = {}
    for c in m.get('kesitler') or []:
        kes.setdefault(c['ev'], c)
    try:
        pen = json.load(open(gbm.kayit_yolu(mid)))
    except (OSError, ValueError):
        pen = {}

    def an(c):
        # gol anı ≈ kesit başı + 12 sn (smart_cut kuralı); model penceresi varsa ondan
        s, e = pen.get(str(c['s'])) or (c['s'], c['e'])
        return min(float(s) + 12, float(e) - 3)

    zaman = {gl['id']: an(kes[gl['id']]) for gl in goals if gl['id'] in kes}
    if all(gl['id'] in kes for gl in goals):
        return []

    def ev_mi(gl):
        return (gl['team_id'] == m['home_team_id']) != bool(gl['own'])

    period = int(m.get('period') or 0)
    ev = dep = 0
    beklenen = {}
    for gl in goals:
        ev, dep = (ev + 1, dep) if ev_mi(gl) else (ev, dep + 1)
        beklenen[gl['id']] = (ev, dep)
    ko = m.get('kickoff_sec')
    klasor = os.path.join(_dir(vid), 'gol_bulma_modeli')
    sonuc = []
    for i, gl in enumerate(goals):
        if gl['id'] in kes:
            continue
        once = [zaman[x['id']] for x in goals[:i] if x['id'] in zaman]
        sonra = [zaman[x['id']] for x in goals[i + 1:] if x['id'] in zaman]
        lo = max(once) + 20 if once else max(0.0, float(ko or 0) - 60)
        hi = min(sonra) - 20 if sonra else 10 ** 7
        girdi = {'dk': int(gl['minute']) + int(gl['added'] or 0), 'taraf': 'ev' if ev_mi(gl) else 'dep',
                 'yari': 2 if period and int(gl['minute']) > period else 1, 'devre': period or None,
                 'beklenen': beklenen[gl['id']], 'ad': gl.get('player'),
                 'digerleri': [x.get('player') for x in goals
                               if x['id'] != gl['id'] and x.get('player_id') != gl.get('player_id')]}
        dk = f"{gl['minute']}+{gl['added']}" if gl['added'] else f"{gl['minute']}"
        item = {'event_id': gl['id'], 'dk': dk, 'ad': gl.get('player') or '', 'ok': False}
        r = gbm.eksik_bul(src, klasor, girdi, lo, hi, baska=list(zaman.values()),
                          skorlar=list(beklenen.values()), log=g.log)
        if r is None:
            item['neden'] = 'yayın tanınmadı (görüntü işaretleri hazırlanamadı)'
        elif r.get('t') is None:
            item['neden'] = r.get('neden') or 'bulunamadı'
        else:
            hid = _eksik_satir(m, gl, ev_mi(gl), vid, r)
            if not hid:
                item['neden'] = 'bu sırada gole başka bir kesit eklendi'
            else:
                zaman[gl['id']] = float(r['t'])
                item.update(ok=True, clip_id=hid, sn=round(r['t']), isaret=r.get('isaret'))
                _inceleme_videosu(m, hid, item)
        if r is not None and r.get('aralik'):
            item['aralik'] = [round(x) for x in r['aralik']]
        sonuc.append(item)
    _eksik_bildir(m, sonuc)
    return sonuc


def _eksik_satir(m, gl, ev_mi, vid, r):
    """Bulunan eksik gol: onay bekleyen gol kesiti (bu sırada gole kesit eklendiyse açılmaz). -> kimlik."""
    import gol_bulma_modeli as gbm
    st, en = int(r['s']), int(math.ceil(r['e']))
    guven = 'high' if r.get('kesin') else 'medium' if (r.get('puan') or 0) >= 3 else 'low'
    hid = g.psql(f"""
insert into public.match_clips (match_id, kind, match_event_id, team_id, player_id, minute, added_minute,
  video_id, start_sec, end_sec, confidence, status, source)
select {g.q(m['id'])}, 'goal', {g.q(gl['id'])}, {g.q(m['home_team_id'] if ev_mi else m['away_team_id'])},
       {g.q(gl['player_id']) if gl.get('player_id') else 'null'}, {int(gl['minute'])},
       {int(gl['added']) if gl.get('added') else 'null'}, {g.q(vid)}, {st}, {en}, {g.q(guven)}, 'pending', 'ai'
 where not exists (select 1 from public.match_clips c where c.match_event_id = {g.q(gl['id'])}
                    and c.kind = 'goal' and c.status <> 'rejected')
returning id""")
    # psql -At "returning" satırından sonra "INSERT 0 1" de yazar; eklenmediyse yalnız "INSERT 0 0"
    hid = next((x for x in (hid or '').split() if re.fullmatch(r'[0-9a-f-]{36}', x)), None)
    if not hid:
        return None
    # kesit penceresi (ondalıklı): goal_clips.cut_source / mac_ozeti okur; diğer pencerelere dokunulmaz
    yol = gbm.kayit_yolu(m['id'])
    try:
        pen = json.load(open(yol))
    except (OSError, ValueError):
        pen = {}
    pen[str(st)] = [r['s'], r['e']]
    with open(yol, 'w') as f:
        json.dump(pen, f)
    return hid


def _inceleme_videosu(m, hid, item):
    """Onay için MP4 (bantlı yatay): depoya yüklenir, review_clip_url'e yazılır (yayına açılmaz, bildirim
    gitmez); adminlere Telegram videosu. Hata aramayı bozmaz (onay ekranı yayını başlangıç saniyesinden açar)."""
    import tempfile
    import clip_b
    import preview_b
    try:
        c = clip_b.enrich(g.psql, g.q, hid)
        if not c:
            raise RuntimeError('kesit bilgisi okunamadı')
        c['style'] = 'b'
        with tempfile.TemporaryDirectory() as tmp:
            wide, _ = g.make(c, tmp)
            url = g.upload(wide, f"goals/{m['id']}/{hid}_inceleme.mp4")
        g.psql(f"update public.match_clips set review_clip_url = {g.q(url)} where id = {g.q(hid)}")
        item['video'] = True
        preview_b.send_admin_video(url, f"🔎 Eksik gol bulundu (onay bekliyor) · {item['dk']}' {item['ad']} · "
                                        f"{m['home']} - {m['away']}")
    except Exception as e:
        g.log('eksik gol inceleme videosu hazırlanamadı:', str(e)[-200:])


def _eksik_bildir(m, sonuc):
    if not sonuc:
        return
    satir = []
    for x in sonuc:
        if x.get('ok'):
            satir.append(f"✅ {x['dk']}' {x['ad']}: bulundu ({x.get('isaret') or ''}) → onay bekliyor")
        else:
            satir.append(f"❌ {x.get('dk', '?')}' {x.get('ad', '')}: {x.get('neden') or 'bulunamadı'}")
    g.notify_admins(f"🔎 Eksik gol arandı\n{m['home']} - {m['away']}\n" + '\n'.join(satir)
                    + ("\nBulunanlar: Yönetim Paneli › Gol onayı." if any(x.get('ok') for x in sonuc) else
                       "\nBulunamayan gol için: dakikayı düzeltin ya da özeti 'Yine De Hazırla' ile hazırlayın."))


def _scan_moments(vid, meta, name):
    """Önemli an taraması (yerel tam yayından). Başarıda meta'ya tamam yazılır;
    hata verirse sonraki çalışmalarda MAX_TRIES'a kadar yeniden denenir."""
    meta['moments_tries'] = meta.get('moments_tries', 0) + 1
    _save_meta(vid, meta)
    try:
        if os.environ.get('LOCAL_MOMENTS_SCAN') == '1':
            # ÖNEMLİ ANLAR BUL MODELİ: Gemini'ye gidilmez (0 TL).
            import onemli_anlar_bul_model as oabm
            found, cost = oabm.tara(meta['match_id'], log=g.log)
        else:
            import moments_scan
            found, cost = moments_scan.scan(meta['match_id'])
    except Exception as e:
        g.log('önemli anlar HATA:', name, str(e)[-300:])
        meta['moments_next'] = time.time() + 30 * 60
        # 3. denemede de olmadı: maç özeti anlarsız hazırlanır (mac_ozeti.isle bunu bekler).
        meta['moments_failed'] = meta['moments_tries'] >= MAX_TRIES
        _save_meta(vid, meta)
        # 2026-12-26 (kullanıcı): her başarısız denemede Telegram.
        hata = str(e)[-160:]
        if meta['moments_tries'] >= MAX_TRIES:
            g.notify_admins(f"⚠️ {name}\nÖnemli an taraması {MAX_TRIES}. denemede de hata verdi: {hata}\n"
                            "Yayın bilgisayarda saklanıyor; maç özeti önemli anlar olmadan hazırlanacak.")
        else:
            g.notify_admins(f"⚠️ {name}\nÖnemli an taraması hata verdi (deneme {meta['moments_tries']}/{MAX_TRIES}): "
                            f"{hata}\n30 dk sonra yeniden denenecek.")
        return False
    meta['moments_done'] = True
    _save_meta(vid, meta)
    g.log(f'önemli anlar: {name} {len(found)} an, {cost:.3f} $')
    # 2026-12-26: maç özeti işi hemen (bekleyen an yoksa özet hazırlanır; 10 dk'lık turu beklemez).
    try:
        subprocess.run(['launchctl', 'kickstart', f'gui/{os.getuid()}/com.ligmasasi.mac-ozeti'],
                       capture_output=True, timeout=20)
    except Exception as e:
        g.log('maç özeti işi başlatılamadı:', str(e)[-120:])
    return True


def _retry_moments():
    """Goller bitmiş ama önemli an taraması hata vermiş maçlar yeniden taranır
    (YouTube'a gidilmez). Dönen: bekleyen maç sayısı."""
    waiting = 0
    for meta_file in glob.glob(os.path.join(CACHE, '*', 'meta.json')):
        vid = os.path.basename(os.path.dirname(meta_file))
        meta = _meta(vid)
        if not (meta.get('done') and meta.get('moments')) or meta.get('moments_done'):
            continue
        if meta.get('moments_tries', 0) >= MAX_TRIES or not scan_source(vid):
            continue
        if time.time() < meta.get('moments_next', 0):
            waiting += 1
            continue
        waiting += 1
        _scan_moments(vid, meta, f"maç {str(meta.get('match_id'))[:8]}")
    return waiting


def _recover_stale():
    """Yarım kalan (bilgisayar kapandı) işleri hataya çevirir: sunucu devralır."""
    for meta_file in glob.glob(os.path.join(CACHE, '*', 'meta.json')):
        try:
            meta = json.load(open(meta_file))
        except (OSError, ValueError):
            continue
        if meta.get('done') or not meta.get('started') or time.time() - meta['started'] < 3600:
            continue
        try:
            g.psql("update public.match_highlight_jobs set status = 'error', "
                   "error = 'bilgisayar: iş yarım kaldı', finished_at = now() "
                   f"where match_id = {g.q(meta['match_id'])} and status = 'running' "
                   "and started_at < now() - interval '1 hour'")
        except Exception:
            pass


# --- bitirme: Drive'a taşı, temizle ------------------------------------------------

def _keep_until(meta):
    """Tam yayının en az saklanacağı an (unix sn): maçın başladığı günden N
    gün sonra saat H (İstanbul). Ayar app_settings.stream_keep = {"days": 1, "hour": 18};
    yoksa varsayılan bu. {"days": 0, "hour": 0} → eski davranış (beklemez).
    Bu sürede onaylanan önemli an / düzeltilen kesit YouTube'u beklemeden
    buradan hazırlanır."""
    try:
        raw = g.psql("select value from public.app_settings where key = 'stream_keep'")
        cfg = json.loads(raw) if raw else {}
    except Exception:
        cfg = {}
    days, hour = int(cfg.get('days', 1)), int(cfg.get('hour', 18))
    if days <= 0 and hour <= 0:
        return 0
    ist = datetime.timezone(datetime.timedelta(hours=3))
    info = meta.get('info') or {}
    base = (meta.get('ko') or info.get('release_timestamp') or info.get('timestamp')
            or meta.get('finished') or meta.get('started') or time.time())
    day = datetime.datetime.fromtimestamp(base, ist).date() + datetime.timedelta(days=days)
    return datetime.datetime(day.year, day.month, day.day, hour, tzinfo=ist).timestamp()


def finish():
    """Tam yayının silinmesi. Goller ve önemli anlar (tarama + MP4) bitmeden
    silinmez; bitince maçın başladığı günden sonraki gün 18:00'den (ayar
    stream_keep) sonra silinir. Kesiti olmayan gol varsa 2 güne kadar kalır
    (elle eklenen kesit buradan kesilir). Tamamlanamayan maçın yayını
    silinmez; 3 gün sonra adminlere bir kez hatırlatılır. Drive'daki eski tam
    yayınlar silinir."""
    for d in glob.glob(os.path.join(CACHE, '*')):
        vid = os.path.basename(d)
        meta = _meta(vid)
        if not (meta.get('done') and meta.get('moments_done', True)):
            if scan_source(vid):
                _remind_unfinished(vid, meta)
                continue
            # Yalnız durum dosyası kaldı (yayın inmedi): 3 gün sonra atılır.
            try:
                age = time.time() - (meta.get('started') or os.path.getmtime(d))
            except OSError:
                continue
            if age > 3 * 24 * 3600:
                shutil.rmtree(d, ignore_errors=True)
            continue
        # Maçtan Kesit Al: kesit alma süresi (maç sonu + 2 gün) dolmadan ve
        # sıradaki / süren kullanıcı kesiti varken silinmez ("Kontrol Ettim"
        # dahil). Süre dolunca uygulamada satır zaten kapanmıştır.
        if _user_clip_hold(meta.get('match_id')):
            continue
        # Maç özeti (mac_ozeti.py) bu dosyadan hazırlanır: özet satırı yoksa ya da
        # yeniden oluşturma bekliyorsa ("Kontrol Ettim" dahil) maç sonu 3 güne
        # kadar silinmez. Özet hata verirse satır hata metniyle yazılır → silinir.
        try:
            if g.psql(
                "select exists (select 1 from public.match_highlight_jobs j "
                "join public.matches m on m.id = j.match_id "
                "left join public.match_summaries s on s.match_id = j.match_id "
                f"where j.match_id = {g.q(meta.get('match_id'))} and j.status = 'done' "
                "and j.finished_at > now() - interval '3 days' and m.status = 'finished' "
                "and not public.is_demo_league(m.league_id) "
                "and (s.match_id is null or s.status = 'regenerate'))") == 't':
                continue
        except Exception:
            continue
        # Sorumlu Yönetim Paneli'nde "Kontrol Ettim" dediyse (match_highlight_jobs.
        # checked_at) bekleme yok: hazırlanacak MP4 kalmadıysa hemen silinir.
        try:
            checked = g.psql(
                "select exists (select 1 from public.match_highlight_jobs "
                f"where match_id = {g.q(meta.get('match_id'))} and checked_at is not null)") == 't'
        except Exception:
            checked = False
        if not checked and time.time() < _keep_until(meta):
            continue  # maçtan sonraki gün (ayar) 18:00'e kadar yerelde kalır
        try:
            left = int(g.psql(
                "select count(*) from public.match_highlights where kind = 'goal' "
                f"and video_id = {g.q(vid)} and status = 'approved' "
                "and story_url is null and staged_story_url is null "
                f"and clip_tries < {g.MAX_TRIES}") or 0)
        except Exception:
            continue
        # Onay bekleyen (otomatik yayın kapalı) kesitler için dosya en çok
        # 2 gün bekler; onaylananlar bu sürede yerelden hazırlanır.
        pending = int(g.psql("select count(*) from public.match_highlights where kind = 'goal' "
                             f"and video_id = {g.q(vid)} and status = 'pending'") or 0)
        if left or (not checked and pending
                    and time.time() - meta.get('finished', 0) < KEEP_DRIVE_SEC):
            continue
        # Önemli an MP4'ü hazırlanmayı bekliyorsa (onaylı ya da 24 saatlik
        # onay süresindeki an) yayın kalır.
        try:
            # Kontrol edildiyse onay bekleyen an beklenmez (yalnız onaylılar).
            states = "('approved')" if checked else "('approved', 'pending')"
            moments_left = int(g.psql(
                "select count(*) from public.key_moments "
                f"where video_id = {g.q(vid)} and status in {states} "
                f"and clip_url is null and clip_tries < {g.MAX_TRIES}") or 0)
        except Exception:
            continue
        if moments_left:
            continue
        # Tam yayın yalnız kesiti olmayan (bulunamayan) gol varken saklanır:
        # elle eklenen kesit YouTube'u beklemeden buradan hazırlanır. Eksik
        # yoksa (ya da 2 gün geçtiyse) silinir; Drive'a taşınmaz.
        try:
            missing = int(g.psql(
                "select count(*) from public.match_events e where e.event_type = 'goal' "
                f"and e.match_id = {g.q(meta.get('match_id'))} and not exists ("
                "select 1 from public.match_highlights h where h.match_event_id = e.id "
                "and h.status <> 'rejected')") or 0)
        except Exception:
            continue
        keep = not checked and missing > 0 and time.time() - meta.get('finished', 0) < KEEP_DRIVE_SEC
        if keep:
            # Yerelde kalır (Drive'a taşınmaz): elle eklenen kesit buradan kesilir.
            continue
        shutil.rmtree(d, ignore_errors=True)
        # Uygulama düzenlemeyi kapatır (video yeniden hazırlanamaz).
        try:
            g.psql("update public.match_highlight_jobs set stream_deleted_at = now() "
                   f"where match_id = {g.q(meta.get('match_id'))} and stream_deleted_at is null")
        except Exception:
            pass
        if checked:
            g.log(f'tam yayın silindi (kesitler kontrol edildi) {vid}')
    _clean_drive()


def _user_clip_hold(match_id):
    try:
        import user_clips
    except Exception as e:
        g.log('kullanıcı kesiti modülü yüklenemedi:', str(e)[-150:])
        return False
    return user_clips.user_clip_hold(match_id)


def _remind_unfinished(vid, meta):
    """Tamamlanamayan maçın yayını 3 gündür bilgisayardaysa adminlere bir kez."""
    if meta.get('reminded') or time.time() - meta.get('started', time.time()) < 3 * 24 * 3600:
        return
    meta['reminded'] = True
    _save_meta(vid, meta)
    try:
        size = sum(os.path.getsize(os.path.join(_dir(vid), n)) for n in ('full.mp4', 'low.mp4')
                   if os.path.exists(os.path.join(_dir(vid), n)))
    except OSError:
        size = 0
    g.notify_admins(f"⏳ Maç {str(meta.get('match_id'))[:8]}: gol / önemli an işi tamamlanmadı; "
                    f"yayın 3 gündür bilgisayarda ({size / 1e9:.1f} GB). Silinmedi.")


def _clean_drive():
    now = time.time()
    for root in g.DRIVE_ROOTS:
        base = os.path.join(root, 'Tam Yayınlar')
        for path in glob.glob(os.path.join(base, '*', '*.mp4')):
            try:
                if now - os.path.getmtime(path) > KEEP_DRIVE_SEC:
                    os.remove(path)
                    g.log('Drive\'dan silindi (2 gün):', os.path.basename(path))
            except OSError:
                pass
