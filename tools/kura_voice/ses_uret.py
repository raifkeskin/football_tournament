#!/usr/bin/env python3
"""Canlı kura spiker sesleri (Gemini TTS) — ağaç başına bir kez üretilir.

Seçilen torbalar için kısa sesler üretir, Supabase'e (kura/<ağaç>/)
yükler ve ekranın okuduğu manifest.json'u yazar:
  fill:<torba>   "Birinci torba küreye giriyor: ligin 7. ile 10. sırası…"
  pool:<torba>   "Birinci torbadan çıkan takım…"
  team:<id>      "Babalar Ef Si!"
  card:<kart>    "Pe bire gidiyor!"
  pair:<ev>:<dep> "Babalar Ef Si ile Piksan Ef Si karşılaşacak!"
Ses sonuca göre değil takıma/karta göre üretildiği için aynı ağacın bütün
provalarında ve gerçek kurada yeniden kullanılır (ücret bir kez).

Kullanım:
  python3 tools/kura_voice/ses_uret.py --bracket <id> --pools P1A,P1B [--alias <demo ağaç id>] [--dry]
Ücretli (Gemini): çalıştırmadan önce kullanıcı onayı alınır. --out klasöründe
dosyası olan ses yeniden üretilmez (yalnız yüklenir; ücret yok).

Dikkat (2026-12-30): Türkçe üslup talimatı ("… spiker gibi söyle:") sese
karıştı; sesler elle kesildi. Talimat artık İngilizce; ilk üretimde süre
uyarısına bak, sesi dinle (gerekirse kes, --out'tan yeniden yükle).
Spiker ekranda kapatmak için: depodaki <ağaç>/manifest.json silinir.
"""
import argparse
import base64
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

CFG = os.path.expanduser('~/.config/football_tournament')
SB = 'https://qxdjebzszikeslobrozf.supabase.co'
ANON = ('eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InF4ZGpl'
        'YnpzemlrZXNsb2Jyb3pmIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzY3NDk4NDMsImV4cCI6MjA5MjMy'
        'NTg0M30.5BHWMrohdL0x4I3ZgiJadkv1koJngGS4eYnB6RLvzaQ')
BUCKET = 'kura'
# Gemini 3.8 Flash TTS: ses çıkışı 1M token 9 $, metin girişi 0,5 $ (2026 sonu).
PRICE_OUT, PRICE_IN = 9.0, 0.5

ORD = ['', 'birinci', 'ikinci', 'üçüncü', 'dördüncü', 'beşinci', 'altıncı',
       'yedinci', 'sekizinci', 'dokuzuncu', 'onuncu', 'on birinci', 'on ikinci',
       'on üçüncü', 'on dördüncü', 'on beşinci', 'on altıncı', 'on yedinci',
       'on sekizinci', 'on dokuzuncu', 'yirminci']
NUM = ['', 'bir', 'iki', 'üç', 'dört', 'beş', 'altı', 'yedi', 'sekiz']
# "P1'e" → "Pe bire" (yönelme eki)
DAT = {'bir': 'bire', 'iki': 'ikiye', 'üç': 'üçe', 'dört': 'dörde', 'beş': 'beşe',
       'altı': 'altıya', 'yedi': 'yediye', 'sekiz': 'sekize'}
LETTER = {'P': 'Pe', 'Ç': 'Çe', 'Y': 'Ye'}
# İngilizce kelimeleri Türkçe okunuşuyla yaz (Türkçe seste doğru çıksın).
SAY = [('F.C.', 'Ef Si'), ('F.C', 'Ef Si'), (' FC', ' Ef Si'), ('Eagles', 'İgıls'),
       ('Lions', 'Layıns'), ('Union', 'Yunyın'), ('Rangers', 'Reyncırs'),
       ("Eymen's", 'Eymen\'s'), ('Real Zaragoza', 'Real Zaragoza')]


def env(path):
    out = {}
    for line in open(path):
        line = line.strip()
        if line and not line.startswith('#') and '=' in line:
            k, v = line.split('=', 1)
            out[k.strip()] = v.strip()
    return out


def psql_json(sql):
    db = open(os.path.join(CFG, 'db.env')).read().strip()
    r = subprocess.run(['psql', db, '-X', '-A', '-t', '-q', '-c', sql],
                       capture_output=True, text=True, check=True)
    return json.loads(r.stdout.strip())


def spoken(name):
    s = name
    for a, b in SAY:
        s = s.replace(a, b)
    return s.strip()


def cap_tr(s):
    # Türkçe büyük harf: "ikinci" → "İkinci"
    if not s:
        return s
    first = {'i': 'İ', 'ı': 'I'}.get(s[0], s[0].upper())
    return first + s[1:]


def card_dative(label):
    # "P1" → "Pe bire"; tanınmazsa "P1 kartına"
    if len(label) >= 2 and label[0] in LETTER and label[1:].isdigit():
        n = int(label[1:])
        if 0 < n < len(NUM):
            return f'{LETTER[label[0]]} {DAT[NUM[n]]}'
    return f'{label} kartına'


def tts(key, model, voice, text, style):
    # Talimat İngilizce: Türkçe talimat sesin başında okunuyordu.
    prompt = (f'{style}. Speak only the Turkish words inside the quotes, '
              f'nothing else: "{text}"')
    body = {
        'contents': [{'parts': [{'text': prompt}]}],
        'generationConfig': {
            'responseModalities': ['AUDIO'],
            'speechConfig': {'voiceConfig': {'prebuiltVoiceConfig': {'voiceName': voice}}},
        },
    }
    req = urllib.request.Request(
        f'https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent',
        data=json.dumps(body).encode(),
        headers={'Content-Type': 'application/json', 'x-goog-api-key': key})
    for attempt in range(5):
        try:
            with urllib.request.urlopen(req, timeout=90) as r:
                d = json.load(r)
            part = d['candidates'][0]['content']['parts'][0]['inlineData']
            u = d.get('usageMetadata', {})
            return base64.b64decode(part['data']), part.get('mimeType', ''), u
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 503) and attempt < 4:
                time.sleep(6 * (attempt + 1))
                continue
            raise SystemExit(f'Gemini hata {e.code}: {e.read()[:300]!r}')


def to_mp3(pcm, mime, out):
    rate = 24000
    if 'rate=' in mime:
        rate = int(mime.split('rate=')[1].split(';')[0])
    with tempfile.NamedTemporaryFile(suffix='.pcm', delete=False) as f:
        f.write(pcm)
        src = f.name
    af = ('silenceremove=start_periods=1:start_threshold=-45dB:start_silence=0.03,'
          'areverse,silenceremove=start_periods=1:start_threshold=-45dB:start_silence=0.08,'
          'areverse,loudnorm=I=-15:TP=-1.5:LRA=9')
    subprocess.run(['ffmpeg', '-loglevel', 'error', '-y', '-f', 's16le', '-ar', str(rate),
                    '-ac', '1', '-i', src, '-af', af, '-ar', '44100', '-ac', '1',
                    '-c:a', 'libmp3lame', '-b:a', '64k', out], check=True)
    os.unlink(src)


def login():
    a = env(os.path.join(CFG, 'admin.env'))
    req = urllib.request.Request(
        f'{SB}/auth/v1/token?grant_type=password',
        data=json.dumps({'email': a['ADMIN_EMAIL'], 'password': a['ADMIN_PASSWORD']}).encode(),
        headers={'apikey': ANON, 'Content-Type': 'application/json'})
    with urllib.request.urlopen(req) as r:
        return json.load(r)['access_token']


def upload(token, path, data, ctype, cache):
    url = f'{SB}/storage/v1/object/{BUCKET}/{path}'
    h = {'Authorization': f'Bearer {token}', 'apikey': ANON, 'Content-Type': ctype,
         'cache-control': f'max-age={cache}', 'x-upsert': 'true'}
    try:
        urllib.request.urlopen(urllib.request.Request(url, data=data, headers=h, method='POST'))
    except urllib.error.HTTPError as e:
        if e.code in (400, 409):  # var: sil, yeniden yükle
            urllib.request.urlopen(urllib.request.Request(
                f'{SB}/storage/v1/object/{BUCKET}', method='DELETE',
                data=json.dumps({'prefixes': [path]}).encode(),
                headers={'Authorization': f'Bearer {token}', 'apikey': ANON,
                         'Content-Type': 'application/json'}))
            urllib.request.urlopen(urllib.request.Request(url, data=data, headers=h, method='POST'))
        else:
            raise SystemExit(f'yükleme hata {e.code} {path}: {e.read()[:200]!r}')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--bracket', required=True)
    ap.add_argument('--pools', required=True, help='P1A,P1B')
    ap.add_argument('--alias', action='append', default=[], help='aynı sesleri kullanacak başka ağaç')
    ap.add_argument('--model', default='gemini-3.8-flash-tts')
    ap.add_argument('--voice', default='Fenrir')
    ap.add_argument('--out', default=os.path.join(tempfile.gettempdir(), 'kura_voice'))
    ap.add_argument('--dry', action='store_true', help='yalnız metinleri yaz, ücretli çağrı yok')
    a = ap.parse_args()
    pools = a.pools.split(',')

    cfg = psql_json(f"""
      select d.config from public.playoff_live_draws d
       where d.bracket_id = '{a.bracket}' order by d.created_at desc limit 1""")
    ids = sorted({m['team_id'] for p in cfg['pools'] if p['code'] in pools for m in p['members']})
    names = psql_json(f"""
      select coalesce(jsonb_object_agg(id, coalesce(nullif(trim(short_name), ''), name)), '{{}}')
        from public.teams where id in ({','.join("'" + i + "'" for i in ids)})""")
    order = [p['code'] for p in cfg['pools']]

    clips = []  # (key, file, text, style)
    S_FILL = 'Say it like an excited Turkish football draw presenter, lively and clear'
    S_POOL = 'Say it like a Turkish football draw presenter building suspense'
    S_TEAM = 'Announce it like a thrilled Turkish football presenter, with big excitement'
    S_CARD = 'Say it like an energetic Turkish football presenter, short and crisp'
    S_PAIR = 'Announce this matchup like an excited Turkish football presenter'
    for p in cfg['pools']:
        if p['code'] not in pools:
            continue
        no = ORD[order.index(p['code']) + 1]
        seeds = sorted(m['seed'] for m in p['members'])
        rng = f'ligin {ORD[seeds[0]]} ile {ORD[seeds[-1]]} sırasındaki takımlar'
        clips.append((f"fill:{p['code']}", f"fill_{p['code']}.mp3",
                      f'{cap_tr(no)} torba küreye giriyor: {rng}!', S_FILL))
        clips.append((f"pool:{p['code']}", f"pool_{p['code']}.mp3",
                      f'{cap_tr(no)} torbadan çıkan takım...', S_POOL))
    for i in ids:
        clips.append((f'team:{i}', f'team_{i[:8]}.mp3', f'{spoken(names[i])}!', S_TEAM))
    pairs = set()
    for t in cfg['ties']:
        sides = [t['h'], t['a']]
        if any(s.get('t') == 'pool' and s.get('pool') in pools for s in sides):
            clips.append((f"card:{t['code']}", f"card_{t['code']}.mp3",
                          f"{card_dative(t['label'])} gidiyor!", S_CARD))
        if all(s.get('t') == 'pool' and s.get('pool') in pools for s in sides):
            hp = next(p for p in cfg['pools'] if p['code'] == t['h']['pool'])
            ap_ = next(p for p in cfg['pools'] if p['code'] == t['a']['pool'])
            for x in hp['members']:
                for y in ap_['members']:
                    pairs.add((x['team_id'], y['team_id']))
    for h, w in sorted(pairs):
        clips.append((f'pair:{h}:{w}', f'pair_{h[:8]}_{w[:8]}.mp3',
                      f'{spoken(names[h])} ile {spoken(names[w])} karşılaşacak!', S_PAIR))

    print(f'{len(clips)} ses:')
    for k, f, t, _ in clips:
        print(f'  {f:28s} {t}')
    if a.dry:
        return

    os.makedirs(a.out, exist_ok=True)
    todo = [c for c in clips if not os.path.exists(os.path.join(a.out, c[1]))]
    key = open(os.path.join(CFG, 'gemini.key')).read().strip() if todo else ''
    tin = tout = 0
    for k, f, t, st in todo:  # dosyası olan yeniden üretilmez (ücret yok)
        pcm, mime, u = tts(key, a.model, a.voice, t, st)
        tin += u.get('promptTokenCount', 0)
        tout += u.get('candidatesTokenCount', 0)
        out = os.path.join(a.out, f)
        to_mp3(pcm, mime, out)
        # Türkçe coşkulu okuma ~15 harf/sn: çok uzunsa talimat da okunmuş olabilir.
        dur = float(subprocess.run(
            ['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', out],
            capture_output=True, text=True).stdout.strip() or 0)
        warn = '  ⚠ uzun: talimat okunmuş olabilir, dinle' if dur > len(t) / 15 + 1.5 else ''
        print(f'  ✓ {f} {dur:.2f} sn{warn}', flush=True)
        time.sleep(0.6)
    cost = tin / 1e6 * PRICE_IN + tout / 1e6 * PRICE_OUT
    print(f'Gemini: giriş {tin} + ses {tout} token ≈ {cost:.4f} $')

    token = login()
    base = f'{SB}/storage/v1/object/public/{BUCKET}/{a.bracket}/'
    for _, f, _, _ in clips:
        upload(token, f'{a.bracket}/{f}', open(os.path.join(a.out, f), 'rb').read(),
               'audio/mpeg', 86400)
    # v: ses dosyası adları aynı kalsa da önbellek yenilensin (ekran ?v= ekler).
    manifest = json.dumps({'v': int(time.time()), 'voice': a.voice, 'model': a.model, 'base': base,
                           'clips': {k: f for k, f, _, _ in clips}}, ensure_ascii=False)
    for b in [a.bracket] + a.alias:
        upload(token, f'{b}/manifest.json', manifest.encode(), 'application/json', 60)
    print('yüklendi:', base + 'manifest.json')


if __name__ == '__main__':
    main()
