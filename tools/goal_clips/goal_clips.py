#!/usr/bin/env python3
"""Gol kesitlerini MP4'e çevirir (Mac'te, launchd ile birkaç dakikada bir).

Onaylı gol kesitleri (match_highlights, YouTube aralığı) için:
  1. YouTube yayınından yalnız gol aralığı indirilir (tam yayın inmez).
  2. İki MP4 üretilir: yatay (16:9, köşede Lig Masası) ve Instagram hikâyesi
     (9:16: turnuva logosu, maç sonucu, GOL!, golcü, golle gelen skor).
  3. clips deposuna yüklenir; match_highlights.clip_url / story_url yazılır.
  4. Bir kopyası Drive'daki maç klasörüne (adında #LMxxxxxx kodu olan,
     "Gol Kesitleri" alt klasörü) bırakılır; klasör yoksa ARCHIVE_DIR altına
     (Lig / N. Hafta / Maç).
Pasif turnuvaların maçları taranmaz.

Hızlı yol (fast_scan.py): maç biten yayın bilgisayara iner, goller oradan
bulunur ve kesitler yerel dosyadan (beklemesiz) hazırlanır; YouTube'un
~13 saatlik işleme beklemesi yaşanmaz. Tam yayın sonra Drive'a taşınır.

Kullanım: goal_clips.py [--match <id>] [--limit N]
Veritabanı: ~/.config/football_tournament/db.env (yazdırılmaz).
Yükleme: admin.env'deki admin hesabıyla (clips deposuna yalnız admin yazar).
"""
import argparse
import datetime
import glob
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.request

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CFG = os.path.expanduser('~/.config/football_tournament')
FONTS = os.path.join(ROOT, 'assets', 'fonts')
APP_LOGO = os.path.join(ROOT, 'assets', 'images', 'app_logo.png')
SUPABASE_URL = 'https://qxdjebzszikeslobrozf.supabase.co'
ARCHIVE_DIR = os.environ.get(
    'ARCHIVE_DIR', os.path.expanduser('~/Desktop/LigMasasi-Kesitler'))
DRIVE_ROOTS = glob.glob(os.path.expanduser(
    '~/Library/CloudStorage/GoogleDrive-*/*/LigMasasi'))
BREW = '/opt/homebrew/bin'
# Büyük video dosyaları (canlı kayıt + maçın tam yayını): harici SSD takılıysa orada (2026-12-25).
# SSD Disk İzlencesi'nde APFS, adı SSD_ADI ile biçimlendirilir; takılı değilse / yazılamıyorsa
# (macOS izni) bilgisayarın diski. Durum dosyaları (karne, engel, indirme kaydı) hep bilgisayarda.
SSD_ADI = 'LigMasasi'
IC_DIR = os.path.expanduser('~/Library/Caches/LigMasasi')
VIDEO_UYARI = None            # SSD takılı ama yazılamıyor: nedeni (canli_gol adminlere bildirir)


def _video_dir():
    global VIDEO_UYARI
    kok = f'/Volumes/{SSD_ADI}'
    if os.path.ismount(kok):
        d = os.path.join(kok, 'LigMasasi')
        try:
            os.makedirs(d, exist_ok=True)
            p = os.path.join(d, f'.yazilabilir{os.getpid()}')
            with open(p, 'w') as f:
                f.write('1')
            os.remove(p)
            return d
        except OSError as e:
            VIDEO_UYARI = str(e)[-200:]
    return IC_DIR


VIDEO_DIR = _video_dir()
LEAD, LENGTH = 0, 20  # özetteki başlangıç (gol - 12 sn) → 20 sn: golden 12 sn önce, 8 sn sonra
MAX_TRIES = 3
PAUSE_SEC = 120  # kesitler arası bekleme (saniye)


_SECRET = re.compile(r'postgres(?:ql)?://[^\s\'"]+')


def log(*a):
    # Bağlantı adresi (şifre içerir) hiçbir hata metninde loga düşmesin.
    a = [_SECRET.sub('postgresql://***', str(x)) for x in a]
    print(datetime.datetime.now().strftime('%H:%M:%S'), *a, flush=True)


def psql(sql):
    with open(os.path.join(CFG, 'db.env')) as f:
        url = f.read().strip()
    out = subprocess.run(['psql', url, '-At', '-v', 'ON_ERROR_STOP=1', '-c', sql],
                         capture_output=True, text=True)
    if out.returncode != 0:
        # CalledProcessError komutu (adres + şifre) metnine koyar: yalnız psql hatası.
        raise RuntimeError('psql: ' + (out.stderr or '').strip()[-400:])
    return out.stdout.strip()


def q(v):
    return "'" + str(v).replace("'", "''") + "'"


def anon_key():
    src = open(os.path.join(ROOT, 'lib', 'core', 'config', 'app_config.dart')).read()
    i = src.index("'SUPABASE_ANON_KEY'")
    j = src.index('eyJ', i)
    k = j
    while k < len(src) and (src[k].isalnum() or src[k] in '._-'):
        k += 1
    return src[j:k]


_token = None
_token_bitis = 0.0


def admin_token():
    # Erişim anahtarı 1 saat geçerli. Uzun süren süreçte (canlı kaydedici maç boyunca açık,
    # maç sonu işi saatlerce sürebilir) süresi dolmadan 5 dk önce yenilenir; yoksa yükleme
    # HTTP 400 ile düşer (2026-12-24 Albatros–Kardeşler Matbaa 47').
    global _token, _token_bitis
    if _token and time.time() < _token_bitis - 300:
        return _token
    env = {}
    for line in open(os.path.join(CFG, 'admin.env')):
        if '=' in line:
            k, v = line.strip().split('=', 1)
            env[k] = v.strip().strip('"').strip("'")
    req = urllib.request.Request(
        f'{SUPABASE_URL}/auth/v1/token?grant_type=password',
        data=json.dumps({'email': env['ADMIN_EMAIL'], 'password': env['ADMIN_PASSWORD']}).encode(),
        headers={'apikey': anon_key(), 'Content-Type': 'application/json'})
    yanit = json.load(urllib.request.urlopen(req))
    _token = yanit['access_token']
    _token_bitis = time.time() + float(yanit.get('expires_in') or 3600)
    return _token


def upload(path, key):
    with open(path, 'rb') as f:
        data = f.read()
    req = urllib.request.Request(
        f'{SUPABASE_URL}/storage/v1/object/clips/{key}', data=data, method='POST',
        headers={'apikey': anon_key(), 'Authorization': f'Bearer {admin_token()}',
                 'Content-Type': 'video/mp4', 'x-upsert': 'true',
                 'Cache-Control': 'max-age=31536000'})
    urllib.request.urlopen(req).read()
    # R2 aynası (not 50): Supabase kopyası yedek olarak kalır; R2'ye
    # yüklendiyse adres Worker'ınki (yol aynı), yüklenemezse Supabase.
    return (r2.put(path, key, notify=notify_admins, log=log)
            or f'{SUPABASE_URL}/storage/v1/object/public/clips/{key}')


# Kesit bilgileri: maç, takımlar, logolar, maç sonucu, golle gelen skor.
QUERY = """
with h as (
  select h.*, m.home_team_id, m.away_team_id, m.home_score, m.away_score,
         m.match_date, m.week, m.league_id
    from public.match_highlights h
    join public.matches m on m.id = h.match_id
    join public.leagues lg on lg.id = m.league_id
   where h.kind = 'goal' and h.status = 'approved'
     and lg.status = 'active' and coalesce(lg.is_active, true)
     and h.video_id !~ '^http'
     -- Düzeltilen gol ('yeniden…'): eski video yenisi hazır olana kadar kalır.
     and ((h.story_url is null and h.staged_story_url is null)
          or coalesce(h.clip_error, '') like 'yeniden%')
     and h.clip_tries < {tries}
     and m.status = 'finished'
     {extra}
   order by h.created_at desc
   limit {limit}
), ev as (
  select e.match_id, e.id, e.team_id, e.is_own_goal,
         row_number() over (partition by e.match_id
                            order by e.minute, coalesce(e.added_minute, 0), e.created_at) as n,
         e.minute, e.added_minute, e.player_id, e.assist_player_id
    from public.match_events e
   where e.event_type = 'goal' and e.match_id in (select match_id from h)
)
select json_agg(json_build_object(
  'id', h.id, 'match_id', h.match_id, 'video_id', h.video_id, 'tries', h.clip_tries,
  'fresh', h.created_at > now() - interval '48 hours',
  'err', h.clip_error,
  'start', h.start_sec, 'minute', h.minute, 'added', h.added_minute,
  'week', h.week, 'date', h.match_date,
  'league', l.name, 'league_logo', l.logo_url, 'league_id', h.league_id,
  'home', ht.name, 'away', at.name,
  'home_logo', ht.logo_url, 'away_logo', at.logo_url,
  'home_color', ht.first_color, 'away_color', at.first_color,
  'fh', h.home_score, 'fa', h.away_score,
  'team', st.name, 'side', case when h.team_id = h.away_team_id then 'away' else 'home' end,
  'og', coalesce((select ev.is_own_goal from ev where ev.id = h.match_event_id), false),
  'scorer', coalesce(nullif(trim(p.name || ' ' || p.surname), ''),
                     (select trim(pp.name || ' ' || pp.surname)
                        from ev join public.players pp on pp.id = ev.player_id
                       where ev.id = h.match_event_id)),
  'assist', (select nullif(trim(pa.name || ' ' || pa.surname), '')
               from ev join public.players pa on pa.id = ev.assist_player_id
              where ev.id = h.match_event_id and not coalesce(ev.is_own_goal, false)),
  'rh', (select count(*) from ev where ev.match_id = h.match_id and r.upto >= ev.n
           and ((ev.team_id = h.home_team_id) <> coalesce(ev.is_own_goal, false))),
  'ra', (select count(*) from ev where ev.match_id = h.match_id and r.upto >= ev.n
           and ((ev.team_id = h.away_team_id) <> coalesce(ev.is_own_goal, false)))
))
from h
join public.leagues l on l.id = h.league_id
join public.teams ht on ht.id = h.home_team_id
join public.teams at on at.id = h.away_team_id
left join public.teams st on st.id = h.team_id
left join public.players p on p.id = h.player_id
cross join lateral (
  -- Bu gole kadar olan goller: bağlı olaya kadar; bağ yoksa dakikaya kadar.
  select coalesce(
    (select ev.n from ev where ev.id = h.match_event_id),
    (select max(ev.n) from ev where ev.match_id = h.match_id
        and ev.minute <= coalesce(h.minute, 0)),
    0) as upto
) r
"""


def short(n):
    return (n or '').replace(' Masterler', '').replace(' Masterlar', '').strip()


def font(name, size):
    return ImageFont.truetype(os.path.join(FONTS, name), size)


def fetch(url, path):
    if not url:
        return None
    try:
        urllib.request.urlretrieve(url, path)
        Image.open(path).convert('RGBA')
        return path
    except Exception:
        return None


def story_overlay(c, out, logos, zoom=1.0):
    """9:16 katman: üstte turnuva + maç sonucu, altta GOL!, golcü, golle skor."""
    W, H = 1080, 1920
    im = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    GOLD = (226, 184, 69, 255)
    WHITE = (255, 255, 255, 255)
    MUTED = (203, 213, 225, 255)

    def ctext(y, t, fo, fill, cx=W / 2):
        w = d.textlength(t, font=fo)
        d.text((cx - w / 2, y), t, font=fo, fill=fill)

    def logo(path, cx, cy, size, alpha=1.0, shadow=False):
        if not path:
            return
        lg = Image.open(path).convert('RGBA')
        lg.thumbnail((size, size), Image.LANCZOS)
        if alpha < 1:
            lg.putalpha(lg.getchannel('A').point(lambda v: int(v * alpha)))
        if shadow:
            sh = Image.new('RGBA', lg.size, (0, 0, 0, 0))
            sh.putalpha(lg.getchannel('A').point(lambda v: int(v * 0.65)))
            sh = sh.filter(ImageFilter.GaussianBlur(size * 0.06))
            im.alpha_composite(sh, (int(cx - lg.width / 2), int(cy - lg.height / 2 + size * 0.05)))
        im.alpha_composite(lg, (int(cx - lg.width / 2), int(cy - lg.height / 2)))

    def rgba(h, a=255, default='#1F2937'):
        h = (h or default).strip().lstrip('#')
        try:
            return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)) + (a,)
        except ValueError:
            return rgba(default, a)

    # Üstte okunurluk için yumuşak koyu geçiş.
    shade = Image.linear_gradient('L').resize((W, 548)).transpose(Image.FLIP_TOP_BOTTOM)
    dark = Image.new('RGBA', (W, 548), (0, 0, 0, 255))
    dark.putalpha(shade.point(lambda v: int(v * 0.45)))
    im.alpha_composite(dark, (0, 0))

    # Turnuva logosu + adı
    logo(logos['league'], W / 2, 90, 110, shadow=True)
    ctext(152, tr_upper(c['league']), font('BarlowCondensed-ExtraBold.ttf', 34), GOLD)

    # Maç sonucu bandı: iki takımın renginde, çapraz bölünmüş; skor beyaz kartta.
    y0, y1 = 210, 520
    bh = y1 - y0
    band = Image.new('RGBA', (W, bh), (0, 0, 0, 0))
    bd = ImageDraw.Draw(band)
    bd.polygon([(0, 0), (W / 2 + 60, 0), (W / 2 - 60, bh), (0, bh)],
               fill=rgba(c.get('home_color'), 235))
    bd.polygon([(W / 2 + 60, 0), (W, 0), (W, bh), (W / 2 - 60, bh)],
               fill=rgba(c.get('away_color'), 235, '#334155'))
    shade = Image.new('RGBA', (W, bh), (0, 0, 0, 255))
    shade.putalpha(Image.linear_gradient('L').resize((W, bh)).point(lambda v: int(v * 0.55)))
    band.alpha_composite(shade)
    im.alpha_composite(band, (0, y0))
    d.line([(W / 2 + 60, y0), (W / 2 - 60, y1)], fill=(255, 255, 255, 120), width=4)
    logo(logos['home'], 200, y0 + 125, 170, shadow=True)
    logo(logos['away'], W - 200, y0 + 125, 170, shadow=True)
    for name, cx in ((tr_upper(short(c['home'])), 200), (tr_upper(short(c['away'])), W - 200)):
        size = 36
        while size > 22 and d.textlength(name, font=font('BarlowCondensed-ExtraBold.ttf', size)) > 330:
            size -= 2
        fo = font('BarlowCondensed-ExtraBold.ttf', size)
        w = d.textlength(name, font=fo)
        d.text((cx - w / 2 + 2, y0 + 227), name, font=fo, fill=(0, 0, 0, 150))
        d.text((cx - w / 2, y0 + 225), name, font=fo, fill=WHITE)
    INK = (12, 18, 32, 255)
    bx0, bx1, by0, by1 = W / 2 - 125, W / 2 + 125, y0 + 70, y0 + 230
    d.rounded_rectangle((bx0, by0, bx1, by1), 26, fill=(255, 255, 255, 250))
    d.rounded_rectangle((bx0, by0 - 34, bx1, by0 + 6), 14, fill=GOLD)
    lab, lf = 'MAÇ SONUCU', font('BarlowCondensed-ExtraBold.ttf', 28)
    lw = sum(d.textlength(ch, font=lf) for ch in lab) + 2 * (len(lab) - 1)
    x = W / 2 - lw / 2
    for ch in lab:
        d.text((x, by0 - 30), ch, font=lf, fill=INK)
        x += d.textlength(ch, font=lf) + 2
    ctext(by0 + 14, f"{c['fh']}-{c['fa']}", font('BarlowCondensed-ExtraBold.ttf', 120), INK)

    # GOL! + dakika + golcü; asist varsa altında küçük satır (herkes aynı
    # hikâyeyi paylaşır, asist yapanın adı da görünür).
    assist = tr_upper(c.get('assist')) if c.get('scorer') and not c.get('og') else ''
    og = bool(c.get('og'))
    minute = f"{c['minute']}+{c['added']}'" if c.get('added') else f"{c['minute']}'"
    ctext(1282, 'GOL!', font('BarlowCondensed-ExtraBoldItalic.ttf', 128), GOLD)
    who = f"{minute}  {c['scorer']}" if c.get('scorer') else f"{minute}  {short(c['team'])}"
    fo = font('BarlowCondensed-ExtraBold.ttf', 56 if assist or og else 60)
    if d.textlength(who, font=fo) > W - 80:
        fo = font('BarlowCondensed-ExtraBold.ttf', 48)
    ctext(1412 if assist or og else 1424, who, fo, WHITE)
    if assist:
        GREEN = (52, 211, 153, 255)
        tag, tf = 'ASİST', font('BarlowCondensed-ExtraBold.ttf', 28)
        nf = font('BarlowCondensed-ExtraBold.ttf', 36)
        tw, nw = d.textlength(tag, font=tf), d.textlength(assist, font=nf)
        x = (W - (tw + 28 + 16 + nw)) / 2
        y = 1486
        d.rounded_rectangle((x, y + 3, x + tw + 28, y + 41), 9, outline=GREEN, width=3)
        d.text((x + 14, y + 5), tag, font=tf, fill=GREEN)
        d.text((x + tw + 28 + 16, y), assist, font=nf, fill=MUTED)
    elif og:
        # Kendi kalesine gol: golcü adının altında kırmızı etiket.
        RED = (239, 68, 68, 255)
        tag, tf = 'KENDİ KALESİNE', font('BarlowCondensed-ExtraBold.ttf', 30)
        tw = d.textlength(tag, font=tf)
        x, y = (W - (tw + 32)) / 2, 1486
        d.rounded_rectangle((x, y + 3, x + tw + 32, y + 45), 10, fill=RED)
        d.text((x + 16, y + 6), tag, font=tf, fill=WHITE)

    # Golle gelen skor: iki takımın logosu arasında; golü atan tarafın
    # sayısı altın rengi.
    sf = font('BarlowCondensed-ExtraBold.ttf', 74)
    hs, as_ = str(c['rh']), str(c['ra'])
    dash = ' - '
    w_h, w_d, w_a = (d.textlength(t, font=sf) for t in (hs, dash, as_))
    total = w_h + w_d + w_a
    x = (W - total) / 2
    y = 1548 if assist or og else 1530
    pad = 22
    d.rounded_rectangle((x - 92 - pad, y - 4, x + total + 92 + pad, y + 92),
                        radius=48, fill=(11, 18, 32, 190), outline=(226, 184, 69, 140), width=2)
    logo(logos['home'], x - 50, y + 44, 62)
    logo(logos['away'], x + total + 50, y + 44, 62)
    d.text((x, y), hs, font=sf, fill=GOLD if c['side'] == 'home' else WHITE)
    d.text((x + w_h, y), dash, font=sf, fill=MUTED)
    d.text((x + w_h + w_d, y), as_, font=sf, fill=GOLD if c['side'] == 'away' else WHITE)

    # B: alt imza yok; filigran videonun köşesinde (logo + yazı)
    # Sponsor bandı: beyaz şerit, her golde TEK sponsor (büyük logo + ad).
    # Sıra: ana sponsorlar, sonra alt sponsorlar, sonra yine ana sponsorlar (maçtaki gol sırasına göre).
    # Bant skor kutusunun (y 1548-1640) altında başlar.
    sp = c.get('sponsor_logos') or {}
    allsp = sp.get('main', []) + sp.get('sub', [])
    if allsp:
        pth, nm = allsp[int(c.get('sponsor_rank') or 0) % len(allsp)]
        x0, x1, y0, y1 = 40, W - 40, 1664, 1868
        d.rounded_rectangle((x0, y0, x1, y1), 28, fill=(255, 255, 255, 255))
        # Açık renkli (beyazda kaybolan) logo koyu rozette.
        lg = clip_b.sponsor_logo(pth, pth in (c.get('sponsor_dark') or ()))
        im.alpha_composite(lg, (int(W / 2 - lg.width / 2), y0 + 14 + (104 - lg.height) // 2))
        size = 50
        while size > 28 and d.textlength(nm, font=font('BarlowCondensed-ExtraBold.ttf', size)) > x1 - x0 - 60:
            size -= 2
        fo = font('BarlowCondensed-ExtraBold.ttf', size)
        d.text((W / 2 - d.textlength(nm, font=fo) / 2, y0 + 14 + 104 + 4), nm, font=fo, fill=(12, 18, 32, 255))

    # Video köşe filigranı: maç görüntüsünün sağ alt köşesi (make ile aynı yer).
    vh = 1080 * zoom * 9 / 16
    bottom = (H + vh) / 2 if zoom == 1 else 545 + (735 + vh) / 2
    # Ortada: logo + LİG MASASI, videonun alt kenarında
    fw = font('BarlowCondensed-ExtraBold.ttf', 46)
    tt = 'LİG MASASI'
    tw2 = d.textlength(tt, font=fw)
    gx = (W - (78 + 14 + tw2)) / 2
    cy = bottom - 20 - 39
    logo(APP_LOGO, gx + 39, cy, 78, alpha=0.92)
    d.text((gx + 92 + 2, cy - 26 + 2), tt, font=fw, fill=(0, 0, 0, 150))
    d.text((gx + 92, cy - 26), tt, font=fw, fill=(255, 255, 255, 235))
    im.save(out)


def wide_overlay(out):
    """16:9 katman: sağ altta Lig Masası logosu ve yazısı."""
    y = Image.new('RGBA', (1920, 1080), (0, 0, 0, 0))
    d = ImageDraw.Draw(y)
    fy = font('BarlowCondensed-ExtraBold.ttf', 44)
    tw = d.textlength('LİG MASASI', font=fy)
    bw = int(76 + 14 + tw + 28)
    x0, y0 = 1920 - bw - 30, 1080 - 130
    y.alpha_composite(Image.new('RGBA', (bw, 100), (11, 18, 32, 150)), (x0, y0))
    lg = Image.open(APP_LOGO).convert('RGBA')
    lg.thumbnail((76, 76), Image.LANCZOS)
    y.alpha_composite(lg, (x0 + 14, y0 + 12))
    d.text((x0 + 14 + 76 + 14, y0 + 22), 'LİG MASASI', font=fy, fill=(255, 255, 255, 255))
    y.save(out)


def run(cmd):
    env = dict(os.environ, PATH=f"{BREW}:{os.environ.get('PATH', '')}")
    r = subprocess.run(cmd, capture_output=True, text=True, env=env)
    if r.returncode != 0:
        raise RuntimeError((r.stderr or r.stdout).strip()[-400:])


def hms(s):
    return f'{s // 3600:02d}:{s % 3600 // 60:02d}:{s % 60:02d}'


# Kalite ayarları. Eski (FMT_STD): YouTube'un 1080p MP4'ü (çoğu zaman düşük
# bit hızlı AV1) + CRF 21. Varsayılan: 4K/1440p kaynak 1080p'ye küçültülür,
# CRF 17; hikâyede maç görüntüsü %18 büyütülür.
FMT_STD = 'bv*[height<=1080][ext=mp4]+ba[ext=m4a]/b[height<=1080]'
FMT_HQ = 'bv*[height<=2160]+ba/b'


# Mac'in video donanımı (VideoToolbox): libx264 'slow'dan kat kat hızlı.
# Bit hızı eski CRF 17 dosyalarından biraz düşük (görünür fark yok,
# 2026-11-15 karşılaştırması: SSIM 0,98).
HW_ENCODE = True
# 2026-12-01 (50+ turnuva planı, faz 2): yatay 720p 3 Mbps, hikâye 1080x1920
# 4 Mbps; 20 sn'lik dosyalar ~20 MB'tan ~7-10 MB'a iner (telefonda fark
# görünmez). Eski: story 8M, wide 10M, yatay 1080p.
# 2026-12-25 (kullanıcı: Instagram'da bulanık): kaynak 1080p, yatay 1080p 6 Mbps, hikâye 8 Mbps
# (dosyalar ~2 kat; trafik R2'ye geçişle ücretsizleşecek, not 50).
HW_RATE = {'story': '8M', 'wide': '6M'}
WIDE_OUT = ''


def venc(kind, crf, preset):
    if HW_ENCODE:
        r = HW_RATE[kind]
        return ['-c:v', 'h264_videotoolbox', '-profile:v', 'high',
                '-b:v', r, '-maxrate', r, '-bufsize', r]
    return ['-c:v', 'libx264', '-preset', preset, '-crf', crf]


def run_parallel(cmds):
    """Komutları aynı anda çalıştırır (hikâye + geniş video)."""
    env = dict(os.environ, PATH=f"{BREW}:{os.environ.get('PATH', '')}")
    procs = [subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              text=True, env=env) for cmd in cmds]
    errs = []
    for p in procs:
        out, err = p.communicate()
        if p.returncode != 0:
            errs.append((err or out).strip()[-400:])
    if errs:
        raise RuntimeError(' | '.join(errs))


def check_video(path, what, min_sec=LENGTH * 0.6, min_bytes=300_000):
    """Boş / görüntüsüz dosya yayına çıkmasın: süre ve boyut denetimi."""
    if not os.path.exists(path):
        raise RuntimeError(f'{what}: dosya oluşmadı')
    size = os.path.getsize(path)
    env = dict(os.environ, PATH=f"{BREW}:{os.environ.get('PATH', '')}")
    r = subprocess.run([f'{BREW}/ffprobe', '-v', 'error', '-select_streams', 'v:0',
                        '-show_entries', 'format=duration:stream=codec_type',
                        '-of', 'json', path], capture_output=True, text=True, env=env)
    try:
        info = json.loads(r.stdout or '{}')
        dur = float((info.get('format') or {}).get('duration') or 0)
        has_video = bool(info.get('streams'))
    except Exception:
        dur, has_video = 0, False
    if not has_video or dur < min_sec or size < min_bytes:
        raise RuntimeError(f'{what}: bozuk video (görüntü {"var" if has_video else "yok"}, '
                           f'{dur:.1f} sn, {size} bayt)')


class Bekle(Exception):
    """Tam yayın henüz yok; sonraki çalışmada denenir (deneme sayılmaz)."""


class KaynakYok(Exception):
    """Tam yayın bilgisayarda yok ve YouTube'a tekrar gidilmez."""


_FULL_THIS_RUN = []


def source_for(c):
    """Kesitin kaynağı: indirilmiş tam yayın. Maç başına YouTube'a tek
    gidiş: hiç inmemiş (sunucunun bulduğu) yeni maçın yayını bir kez bütün
    iner; inmiş ve silinmişse ya da maç eskiyse bir daha gidilmez."""
    vid = c.get('video_id')
    local = fast_scan.local_source(vid)
    if local:
        return local
    if fast_scan.downloaded_before(vid):
        raise KaynakYok("tam yayın silinmiş; YouTube'a tekrar gidilmez")
    if not c.get('fresh'):
        raise KaynakYok("tam yayın yok; YouTube'a gidilmez")
    if fast_scan.youtube_blocked() or (_FULL_THIS_RUN and vid not in _FULL_THIS_RUN):
        raise Bekle()   # çalışma başına en çok bir tam indirme
    if vid not in _FULL_THIS_RUN:
        _FULL_THIS_RUN.append(vid)
        log('tam yayın indiriliyor (tek seferlik):', vid)
        try:
            fast_scan.download_full_once(vid, c.get('match_id'))
        except Exception as e:
            log('tam yayın inmedi:', str(e)[-200:])
            raise Bekle()
    local = fast_scan.local_source(vid)
    if not local:
        raise Bekle()
    return local


# Yedek parça: kesit tam yayından hazırlanırken önü ve arkası RESERVE_PAD sn
# geniş bir parça da saklanır (RESERVE_KEEP). Tam yayın silindikten sonra
# ±RESERVE_PAD sn içindeki düzeltmede video bu parçadan yeniden hazırlanır;
# YouTube'a gidilmez.
RESERVE_DIR = os.path.expanduser('~/Library/Caches/LigMasasi/yedek')
RESERVE_PAD = 10
RESERVE_KEEP = 2 * 24 * 3600

# Temiz kopya: her kesitin bantsız ham görüntüsü küçük boyutta (720p) saklanır.
# Takım / oyuncu / dakika düzeltmesinde (kesit kaymadıysa) video bundan
# yeniden hazırlanır; tam yayın silinmiş olsa da yalnız bant değişir.
CLEAN_DIR = os.path.expanduser('~/Library/Caches/LigMasasi/temiz')
CLEAN_KEEP = 14 * 24 * 3600


def _clean_paths(clip_id):
    base = os.path.join(CLEAN_DIR, str(clip_id))
    return base + '.mp4', base + '.json'


def _clean_info(c, s):
    """Aynı yayın ve aynı başlangıçla saklanmış temiz kopya ({length}) ya da None."""
    mp4, info = _clean_paths(c['id'])
    try:
        r = json.load(open(info))
    except (OSError, ValueError):
        return None
    ok = r.get('video_id') == c.get('video_id') and r.get('start') == s and os.path.exists(mp4)
    return r if ok else None


def _save_clean(c, s, raw, length):
    mp4, info = _clean_paths(c['id'])
    try:
        os.makedirs(CLEAN_DIR, exist_ok=True)
        run([f'{BREW}/ffmpeg', '-v', 'error', '-y', '-i', raw, '-vf', 'scale=-2:720',
             '-c:v', 'h264_videotoolbox', '-b:v', '2500k', '-c:a', 'aac', '-b:a', '128k',
             '-movflags', '+faststart', mp4])
        with open(info, 'w') as f:
            json.dump({'video_id': c.get('video_id'), 'start': s, 'length': length,
                       'created': time.time()}, f)
    except Exception as e:
        log('temiz kopya kaydedilemedi:', str(e)[-150:])


def _reserve_paths(clip_id):
    base = os.path.join(RESERVE_DIR, str(clip_id))
    return base + '.mp4', base + '.json'


def _reserve_info(c):
    """Kesitin yedek parçası bilgisi ({start, end, ...} tam yayın saniyesi) ya da None."""
    mp4, info = _reserve_paths(c['id'])
    try:
        r = json.load(open(info))
    except (OSError, ValueError):
        return None
    return r if r.get('video_id') == c.get('video_id') and os.path.exists(mp4) else None


def _save_reserve(c, local, s):
    """Tam yayından [s - PAD, s + MAX_LEN + PAD] aralığını yedek parça yapar
    (aralık zaten varsa yeniden kesmez). Hata kesiti durdurmaz."""
    start, end = max(0, s - RESERVE_PAD), s + smart_cut.MAX_LEN + RESERVE_PAD
    r = _reserve_info(c)
    if r and r['start'] <= start and end <= r['end']:
        return
    mp4, info = _reserve_paths(c['id'])
    try:
        os.makedirs(RESERVE_DIR, exist_ok=True)
        run([f'{BREW}/ffmpeg', '-v', 'error', '-y', '-ss', str(start), '-i', local,
             '-t', str(end - start), '-c:v', 'h264_videotoolbox', '-b:v', '12M',
             '-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart', mp4])
        with open(info, 'w') as f:
            json.dump({'video_id': c.get('video_id'), 'match_id': c.get('match_id'),
                       'start': start, 'end': end, 'created': time.time()}, f)
    except Exception as e:
        log('yedek parça kaydedilemedi:', str(e)[-150:])


def _model_window(c):
    """GOL BULMA MODELİ'nin bu gol kesiti için hesapladığı pencere
    (tam yayın saniyesi [başlangıç, bitiş]) ya da None. Kesit elle
    kaydırıldıysa (başlangıç değiştiyse) kullanılmaz; önemli anlarda yok."""
    if c.get('start') is None:
        return None
    if c.get('moment_type') or c.get('kind') == 'moment':
        # ÖNEMLİ ANLAR BUL MODELİ'nin penceresi (tekrar kesite girmez); yoksa akıllı pencere.
        try:
            from onemli_anlar_bul_model import kayit_yolu as an_kayit
            w = json.load(open(an_kayit(c['match_id']))).get(str(int(c['start'])))
            return w if w and w[1] > w[0] else None
        except (ImportError, OSError, ValueError, KeyError, TypeError):
            return None
    try:
        from gol_bulma_modeli import kayit_yolu
        w = json.load(open(kayit_yolu(c['match_id']))).get(str(int(c['start'])))
        return w if w and w[1] > w[0] else None
    except (ImportError, OSError, ValueError, KeyError, TypeError):
        return None


def cut_source(c, s, out):
    """Kesitin ham görüntüsü (out); süresini döndürür. Tam yayın
    bilgisayardaysa oradan alınır ve yedek parçası saklanır; silindiyse
    yedek parçadan alınır. Hiçbiri yoksa source_for kuralı (Bekle /
    KaynakYok). Süre ve başlangıç smart_cut ile (tekrar / spiker sesi;
    20-30 sn); hesaplanamazsa sabit LENGTH."""
    s0 = s
    # Kesit kaymadıysa (yalnız bant düzeltmesi) temiz kopyadan.
    cl = _clean_info(c, s0)
    if cl:
        run([f'{BREW}/ffmpeg', '-v', 'error', '-y', '-i', _clean_paths(c['id'])[0],
             '-c', 'copy', out])
        return cl['length']
    src, offset = None, s
    if not fast_scan.local_source(c.get('video_id')):
        r = _reserve_info(c)
        if r and r['start'] <= s and s + LENGTH <= r['end']:
            src, offset = _reserve_paths(c['id'])[0], s - r['start']
        elif r:
            raise KaynakYok(f'düzeltme yedek parçanın dışında (±{RESERVE_PAD} sn); tam yayın silinmiş')
    if src is None:
        src = source_for(c)
        # Yalnız gerçek tam yayından (elle araçların geçici kaynağından değil).
        if os.path.dirname(src) == fast_scan._dir(c.get('video_id') or ''):
            if os.environ.get('CLIP_AVOID_REPLAY') == '1':
                try:
                    import local_vision as lv
                    t_gol = s + 12
                    rep = lv.find_replay_start(src, t_gol, max_after=10.0)
                    if rep is not None:
                        s_new, _ = lv.compute_clip_window(t_gol, rep, length=LENGTH, default_lead=12)
                        s = int(s_new)
                        offset = s
                except Exception as e:
                    log('tekrar kontrolü atlandı:', str(e)[-120:])
            _save_reserve(c, src, s)
    # Akıllı pencere: tekrar bitene / spiker duraklayana kadar (en çok 30 sn).
    # Yedek parçada parçanın sonunu aşmaz.
    length = LENGTH
    mw = _model_window(c)
    if mw:
        # GOL BULMA MODELİ penceresi (peş peşe gol kuralı dahil; kesit kaydırılmadıysa).
        base = s - offset            # tam yayın saniyesi - kaynak saniyesi
        offset, length = max(0.0, mw[0] - base), round(mw[1] - mw[0], 2)
        r = _reserve_info(c) if src == _reserve_paths(c['id'])[0] else None
        if r:
            length = min(length, r['end'] - r['start'] - offset)
        log('kesit penceresi: gol bulma modeli', f'→ {length} sn')
    else:
        try:
            lead = 10 if c.get('plain') or c.get('kind') == 'moment' else 12
            o, n = smart_cut.window(src, offset, lead, log=log)
            r = _reserve_info(c) if src == _reserve_paths(c['id'])[0] else None
            if r:
                n = min(n, r['end'] - r['start'] - o)
            if n >= LENGTH * 0.6:
                offset, length = o, n
        except Exception as e:
            log('akıllı pencere atlandı:', str(e)[-150:])
    # Kesim saniyesi tam olsun diye donanımla yeniden kodlanır; asıl
    # dönüştürme make() içinde.
    run([f'{BREW}/ffmpeg', '-v', 'error', '-y', '-ss', str(offset), '-i', src,
         '-t', str(length), '-c:v', 'h264_videotoolbox', '-b:v', '25M',
         '-c:a', 'aac', '-b:a', '192k', out])
    _save_clean(c, s0, out, length)
    return length


def clean_reserves():
    """Süresi (RESERVE_KEEP) dolan yedek parçalar silinir."""
    for path in glob.glob(os.path.join(CLEAN_DIR, '*.mp4')):
        if os.path.getmtime(path) < time.time() - CLEAN_KEEP:
            for p in (path, path[:-4] + '.json'):
                try:
                    os.remove(p)
                except OSError:
                    pass
    cutoff = time.time() - RESERVE_KEEP
    for path in glob.glob(os.path.join(RESERVE_DIR, '*.mp4')):
        info = path[:-4] + '.json'
        try:
            created = json.load(open(info)).get('created', 0)
        except (OSError, ValueError):
            created = os.path.getmtime(path)
        if created < cutoff:
            for p in (path, info):
                try:
                    os.remove(p)
                except OSError:
                    pass


def keep_awake(minutes=20):
    """İşlenmeyi bekleyen maç varken bilgisayar uykuya geçmesin (her çalışmada
    yenilenir; iş bitince kendiliğinden düşer)."""
    try:
        subprocess.Popen(['/usr/bin/caffeinate', '-ims', '-t', str(minutes * 60)],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
    except Exception as e:
        log('uyku engellenemedi:', e)


def make(c, tmp, fmt=FMT_HQ, crf='17', preset='slow', zoom=1.18):
    """zoom > 1: hikâyede maç görüntüsü yanlardan kırpılıp büyütülür.

    Süreler c['_t'] içine yazılır (indirme / dönüştürme, saniye)."""
    s = max(0, int(c['start']) - LEAD)
    src = os.path.join(tmp, 'src.mp4')
    t0 = time.time()
    # Kesit yalnız indirilmiş tam yayından ya da yedek parçasından
    # (YouTube'dan kesit indirilmez).
    dur = cut_source(c, s, src) or LENGTH
    check_video(src, 'kesit')
    t1 = time.time()
    logos = {k: fetch(c.get(f'{k}_logo') if k != 'league' else c.get('league_logo'),
                      os.path.join(tmp, f'{k}.png'))
             for k in ('league', 'home', 'away')}
    c['sponsor_logos'] = {'main': [], 'sub': []}
    # Uygulamada "Koyu Zemin" seçilmiş logolar (bantta koyu rozet).
    c['sponsor_dark'] = set()
    try:
        raw = psql("select coalesce(json_agg(json_build_object('t', tier, 'u', logo_url, 'n', name, "
                   "'d', coalesce(logo_dark_bg, false)) "
                   "order by (tier = 'main') desc, sort_order), '[]') from public.sponsors "
                   f"where league_id = {q(c['league_id'])} and is_active and coalesce(logo_url, '') <> ''")
        for i, sp in enumerate(json.loads(raw or '[]')):
            pth = fetch(sp['u'], os.path.join(tmp, f'sp{i}.png'))
            if pth:
                c['sponsor_logos']['main' if sp['t'] == 'main' else 'sub'].append((pth, (sp.get('n') or '')))
                if sp.get('d'):
                    c['sponsor_dark'].add(pth)
    except Exception as e:
        log('sponsor logoları alınamadı:', str(e)[-120:])
    try:  # bu golün maçtaki sırası (dakikaya göre) → hangi sponsor
        c['sponsor_rank'] = int(psql(
            "select count(*) from public.match_highlights h where h.kind = 'goal' and h.status = 'approved' "
            f"and h.match_id = {q(c['match_id'])} and (coalesce(h.minute, 0), h.id::text) < "
            f"({int(c.get('minute') or 0)}, {q(str(c['id']))})") or 0)
    except Exception as e:
        log('sponsor sırası alınamadı:', str(e)[-120:])
    ov, ovw = os.path.join(tmp, 'story.png'), os.path.join(tmp, 'wide.png')
    ovf = os.path.join(tmp, 'wide_full.png')
    style_b = c.get('style') == 'b'
    if style_b:
        # B (dikey) + Y2 (yatay); dekupe sezon ayarına göre (yoksa arma).
        zoom = float(c.get('zoom') or 1)
        # Takımı bilinmeyen anda arma yok (önceden ev sahibininki çıkıyordu).
        logos['team'] = None if not c.get('team') else \
            logos['away'] if c.get('side') == 'away' else logos['home']
        use_cut = c.get('cut_moments') if c.get('kind') == 'moment' else c.get('cut_goals')
        if c.get('og'):
            use_cut = False   # kendi kalesine golde dekupe yok (arma: golü kazanan takım)
        cut = fetch(c.get('cutout'), os.path.join(tmp, 'cutout.png')) \
            if use_cut and c.get('cutout') else None
        clip_b.story(c, ov, logos, cut, zoom)
        clip_b.wide(c, ovw, ovf, logos, cut)
    elif c.get('plain'):
        # Önemli an: bant tasarımı henüz yok; hikâyede yazısız (boş katman).
        Image.new('RGBA', (1080, 1920), (0, 0, 0, 0)).save(ov)
    else:
        story_overlay(c, ov, logos, zoom)
    if not style_b:
        wide_overlay(ovw)
    story_y = '530+(740-h)/2' if style_b else ('(H-h)/2' if zoom == 1 else '545+(735-h)/2')
    if style_b:
        # Tam katman ilk saniyelerde görünür, sonra yarım saniyede söner.
        fade = clip_b.WIDE_FULL_SEC - 0.5
        wide_in = ['-i', ovw, '-loop', '1', '-t', str(dur), '-i', ovf]
        wide_fc = ('[0:v]scale=1920:1080:flags=lanczos[v];[v][1:v]overlay=0:0[v1];'
                   f'[2:v]format=rgba,fade=t=out:st={fade}:d=0.5:alpha=1[f];'
                   f'[v1][f]overlay=0:0:shortest=1,{WIDE_OUT}format=yuv420p[out]')
    else:
        wide_in = ['-i', ovw]
        wide_fc = f'[0:v]scale=1920:1080:flags=lanczos[v];[v][1:v]overlay=0:0,{WIDE_OUT}format=yuv420p[out]'
    story, wide = os.path.join(tmp, 'story.mp4'), os.path.join(tmp, 'wide.mp4')
    # Ses sonda yumuşakça kısılır (spiker cümle ortasında kesilmesin).
    afade = ['-af', f'afade=t=out:st={max(0, dur - smart_cut.FADE_OUT):.2f}:d={smart_cut.FADE_OUT}']
    t2 = time.time()
    run_parallel([[f'{BREW}/ffmpeg', '-v', 'error', '-y', '-i', src, '-i', ov, '-filter_complex',
         # 2026-12-24 hız: önce 30 kare (kaynak 60), bulanık zemin küçük boyutta
         # (sigma 40 @1920 ≈ sigma 5 @240) bulanıklaştırılıp büyütülür; görüntü aynı,
         # hikâye dönüştürmesi ~4 kat hızlı (60 → 14 sn).
         '[0:v]fps=30,split[a][b];[a]scale=-2:240,crop=136:240,gblur=sigma=5,scale=1080:1920,'
         'eq=brightness=-0.18[bg];'
         f'[b]scale={round(1080 * zoom / 2) * 2}:-2:flags=bicubic,crop=1080:ih[fg];'
         # Büyütülen görüntü maç sonucu bandı (545) ile GOL! (1280) arasına.
         f"[bg][fg]overlay=0:{story_y}[v];"
         '[v][1:v]overlay=0:0,format=yuv420p[out]',
         '-map', '[out]', '-map', '0:a?', *venc('story', crf, preset),
         '-r', '30', *afade, '-c:a', 'aac', '-b:a', '128k', '-movflags', '+faststart', story],
        [f'{BREW}/ffmpeg', '-v', 'error', '-y', '-i', src, *wide_in, '-filter_complex',
         wide_fc,
         '-map', '[out]', '-map', '0:a?', *venc('wide', crf, preset),
         *afade, '-c:a', 'aac', '-b:a', '128k', '-movflags', '+faststart', wide]])
    check_video(wide, 'yatay video')
    check_video(story, 'hikâye videosu')
    # Instagram için yan çevrilmiş sürüm (1080p birleşik görüntüden; bkz.
    # yan_surum). Hazırlanamazsa kesit yine yayına çıkar.
    try:
        yan = os.path.join(tmp, 'yan.mp4')
        run(yan_surum.build_cmd(src, wide_in, wide_fc.replace(WIDE_OUT, ''), dur, yan,
                                smart_cut.FADE_OUT,
                                goal=not (c.get('plain') or c.get('kind') == 'moment')))
        check_video(yan, 'yan sürüm')
        c['_yan'] = yan
    except Exception as e:
        log('yan sürüm hazırlanamadı:', str(e)[-200:])
    c['_t'] = {'indirme': round(t1 - t0), 'hazirlik': round(t2 - t1),
               'donusturme': round(time.time() - t2)}
    return wide, story


_drive_folders = None


def drive_match_folder(match_id):
    """Drive'da adı '#LM' + maç kimliğinin ilk 6 hanesiyle biten klasör."""
    global _drive_folders
    if _drive_folders is None:
        _drive_folders = {}
        for root in DRIVE_ROOTS:
            for dirpath, dirnames, _ in os.walk(root):
                for d in dirnames:
                    i = d.rfind('#LM')
                    if i >= 0:
                        _drive_folders[d[i + 3:i + 9].upper()] = os.path.join(dirpath, d)
                # Maç klasörlerinin içine inme (fotoğraflar, kesitler).
                dirnames[:] = [d for d in dirnames if '#LM' not in d]
    return _drive_folders.get(match_id.replace('-', '')[:6].upper())


def archive(c, wide, story):
    folder = drive_match_folder(c['match_id'])
    if folder:
        folder = os.path.join(folder, 'Gol Kesitleri')
    else:
        date = datetime.date.fromisoformat(c['date']).strftime('%d.%m.%Y') if c.get('date') else ''
        week = f"{c['week']}. Hafta" if c.get('week') else 'Diğer'
        match = f"{short(c['home'])} {c['fh']}-{c['fa']} {short(c['away'])} ({date})"
        folder = os.path.join(ARCHIVE_DIR, c['league'] or 'Lig', week, match)
    os.makedirs(folder, exist_ok=True)
    base = f"{c['minute']}' {c.get('scorer') or short(c['team'])}".replace('/', '-')
    for src, kind in ((story, 'hikaye'), (wide, 'yatay')):
        dst = os.path.join(folder, f'{base} ({kind}).mp4')
        with open(src, 'rb') as a, open(dst, 'wb') as b:
            b.write(a.read())


def measure_drive():
    """Drive LigMasasi klasörünün boyutu (turnuva klasörü bazında); günde bir
    kez usage_drive'a yazılır (İstatistikler › Drive)."""
    if not DRIVE_ROOTS or psql("select count(*) from public.usage_drive "
                               "where day = (now() at time zone 'Europe/Istanbul')::date") != '0':
        return
    total, by = 0, {}
    for root in DRIVE_ROOTS:
        for top in os.listdir(root):
            path = os.path.join(root, top)
            size = 0
            if os.path.isdir(path):
                for dirpath, _, files in os.walk(path):
                    for f in files:
                        try:
                            size += os.path.getsize(os.path.join(dirpath, f))
                        except OSError:
                            pass
            else:
                size = os.path.getsize(path)
            by[top] = by.get(top, 0) + size
            total += size
    psql("insert into public.usage_drive (day, bytes, by_league) values "
         f"((now() at time zone 'Europe/Istanbul')::date, {total}, {q(json.dumps(by))}::jsonb) "
         "on conflict (day) do update set bytes = excluded.bytes, by_league = excluded.by_league")
    log('Drive ölçüldü:', round(total / 1e9, 2), 'GB')


# --- Haftanın Golü hikâye videosu: 2 sn kart + gol videosu -------------------
AWARD_QUERY = """
select coalesce(json_agg(t), '[]'::json) from (
  select n.id, n.week, n.auto_data->>'league_name' as league,
         n.auto_data->>'league_logo' as league_logo, a as goal
    from public.news n, jsonb_array_elements(n.auto_data->'awards') a
   where n.auto_kind = 'week_awards' and a->>'kind' = 'goal'
     and coalesce(a->'clip'->>'story_url', '') <> ''
     and coalesce(n.auto_data->>'goal_video_url', '') = ''
     and n.created_at > now() - interval '21 days'
   limit 4
) t
"""


def tr_upper(t):
    return (t or '').replace('i', 'İ').replace('ı', 'I').upper()


def award_intro(g, out, tmp):
    """9:16 tuvalde ortalanmış 4:5 'Haftanın Golü' kartı (uygulamadaki kartın aynısı)."""
    W, H = 1080, 1920
    CW, CH = 1080, 1350
    top = (H - CH) // 2
    bg = Image.linear_gradient('L').resize((W, H))
    im = Image.merge('RGB', [bg.point(lambda v, a=a: int(a[0] + (a[1] - a[0]) * v / 255))
                             for a in ((15, 10), (23, 16), (42, 30))]).convert('RGBA')
    card = Image.new('RGBA', (CW, CH), (11, 24, 28, 255))
    d = ImageDraw.Draw(card)
    CORAL = (248, 113, 113, 255)
    GOLD = (226, 184, 69, 255)
    WHITE = (241, 245, 249, 255)
    MUTED = (203, 213, 225, 255)
    goal, pl, team = g['goal'], g['goal'].get('player') or {}, g['goal'].get('team') or {}

    # Sol: oyuncu fotoğrafı, sağ kenarı eğik kesik.
    top_x, bot_x = int(CW * 0.53), int(CW * 0.43)
    photo = fetch(goal.get('photo') or pl.get('photo'), os.path.join(tmp, 'ph.img'))
    if photo:
        ph = Image.open(photo).convert('RGBA')
        pw = top_x + 20
        scale = max(pw / ph.width, CH / ph.height)
        ph = ph.resize((int(ph.width * scale), int(ph.height * scale)), Image.LANCZOS)
        ox, oy = (ph.width - pw) // 2, int((ph.height - CH) * 0.3)
        ph = ph.crop((ox, oy, ox + pw, oy + CH))
        mask = Image.new('L', (CW, CH), 0)
        ImageDraw.Draw(mask).polygon([(0, 0), (top_x, 0), (bot_x, CH), (0, CH)], fill=255)
        layer = Image.new('RGBA', (CW, CH), (0, 0, 0, 0))
        layer.paste(ph, (0, 0))
        card.paste(layer, (0, 0), mask)
    else:
        lg = fetch(team.get('logo'), os.path.join(tmp, 'tl.img'))
        if lg:
            t = Image.open(lg).convert('RGBA')
            t.thumbnail((420, 420), Image.LANCZOS)
            card.alpha_composite(t, (80, CH // 2 - t.height // 2))

    right = CW - 56
    def rtext(y, t, fo, fill, sp=0):
        if sp:
            w = sum(d.textlength(ch, font=fo) for ch in t) + sp * (len(t) - 1)
            x = right - w
            for ch in t:
                d.text((x, y), ch, font=fo, fill=fill)
                x += d.textlength(ch, font=fo) + sp
        else:
            d.text((right - d.textlength(t, font=fo), y), t, font=fo, fill=fill)

    def fit(t, name, size, maxw):
        while size > 30 and d.textlength(t, font=font(name, size)) > maxw:
            size -= 4
        return font(name, size)

    # Üst: turnuva + hafta, sağda turnuva logosu
    ll = fetch(g.get('league_logo'), os.path.join(tmp, 'll.img'))
    lx = right
    if ll:
        t = Image.open(ll).convert('RGBA')
        t.thumbnail((96, 96), Image.LANCZOS)
        card.alpha_composite(t, (right - t.width, 56))
        lx = right - t.width - 20
    league = tr_upper(g.get('league'))
    fl = fit(league, 'BarlowCondensed-ExtraBold.ttf', 36, 440)
    d.text((lx - d.textlength(league, font=fl), 60), league, font=fl, fill=GOLD)
    wk = f"{g['week']}. HAFTA"
    fw = font('BarlowCondensed-ExtraBold.ttf', 30)
    d.text((lx - d.textlength(wk, font=fw), 106), wk, font=fw, fill=WHITE)

    # Orta: HAFTANIN GOLÜ + oyuncu adı
    rtext(470, 'HAFTANIN', font('BarlowCondensed-ExtraBold.ttf', 34), CORAL, sp=10)
    rtext(505, 'GOLÜ', font('BarlowCondensed-ExtraBoldItalic.ttf', 150), CORAL)
    parts = (pl.get('name') or '').split()
    first, last = ' '.join(parts[:-1]), (parts[-1] if parts else '')
    if first:
        rtext(690, tr_upper(first), fit(tr_upper(first), 'BarlowCondensed-ExtraBold.ttf', 70, 480), WHITE)
    fl2 = fit(tr_upper(last), 'BarlowCondensed-ExtraBoldItalic.ttf', 150, 500)
    rtext(740, tr_upper(last), fl2, CORAL)
    d.line([(right - 220, 925), (right, 925)], fill=CORAL, width=5)

    # Takım adı + arması
    tn = (team.get('name') or '').replace(' Masterlar', '').replace(' Masterler', '')
    tn = tr_upper(tn)
    tl = fetch(team.get('logo'), os.path.join(tmp, 'tl2.img'))
    tx = right
    if tl:
        t = Image.open(tl).convert('RGBA')
        t.thumbnail((82, 82), Image.LANCZOS)
        card.alpha_composite(t, (right - t.width, 950))
        tx = right - t.width - 16
    ft = fit(tn, 'BarlowCondensed-ExtraBold.ttf', 40, 380)
    d.text((tx - d.textlength(tn, font=ft), 965), tn, font=ft, fill=MUTED)

    # Alt: Lig Masası imzası
    fb = font('BarlowCondensed-ExtraBold.ttf', 44)
    tw = d.textlength('LİG MASASI', font=fb)
    d.text((right - tw, CH - 100), 'LİG MASASI', font=fb, fill=WHITE)
    al = Image.open(APP_LOGO).convert('RGBA')
    al.thumbnail((68, 68), Image.LANCZOS)
    card.alpha_composite(al, (int(right - tw - 16 - al.width), CH - 108))

    im.alpha_composite(card, (0, top))
    im.convert('RGB').save(out)


def award_videos():
    raw = psql(AWARD_QUERY)
    rows = json.loads(raw) if raw else []
    for g in rows:
        try:
            with tempfile.TemporaryDirectory() as tmp:
                intro = os.path.join(tmp, 'intro.png')
                award_intro(g, intro, tmp)
                story = os.path.join(tmp, 'story.mp4')
                urllib.request.urlretrieve(g['goal']['clip']['story_url'], story)
                out = os.path.join(tmp, 'award.mp4')
                run([f'{BREW}/ffmpeg', '-v', 'error', '-y', '-loop', '1', '-t', '2', '-i', intro,
                     '-i', story, '-f', 'lavfi', '-t', '2', '-i', 'anullsrc=r=44100:cl=stereo',
                     '-filter_complex',
                     '[0:v]fps=30,scale=1080:1920,format=yuv420p,setsar=1[v0];'
                     '[1:v]fps=30,scale=1080:1920,format=yuv420p,setsar=1[v1];'
                     '[2:a]aresample=44100,aformat=channel_layouts=stereo[a0];'
                     '[1:a]aresample=44100,aformat=channel_layouts=stereo[a1];'
                     '[v0][a0][v1][a1]concat=n=2:v=1:a=1[v][a]',
                     '-map', '[v]', '-map', '[a]', '-c:v', 'libx264', '-crf', '18',
                     '-preset', 'medium', '-c:a', 'aac', '-b:a', '128k',
                     '-movflags', '+faststart', out])
                url = upload(out, f"weekly/{g['id']}_goal.mp4")
                psql("update public.news set auto_data = jsonb_set(auto_data, '{goal_video_url}', "
                     f"to_jsonb({q(url)}::text)) where id = {q(g['id'])}")
            log('Haftanın Golü videosu hazır:', g['week'], '. hafta')
        except Exception as e:
            log('Haftanın Golü videosu HATA:', str(e)[-300:])



def main():
    try:
        measure_drive()
    except Exception as e:
        log('Drive ölçülemedi:', e)
    try:
        award_videos()
    except Exception as e:
        log('Haftanın Golü videoları:', e)
    try:
        yan_surum.clean_old(psql, delete_keys, log)
    except Exception as e:
        log('yan sürüm temizliği:', str(e)[-150:])
    try:
        disk_bekcisi.temizle()  # %85'te eski yayınları siler (fren %90: disk_dolu)
    except Exception as e:
        log('disk bekçisi:', str(e)[-150:])
    ap = argparse.ArgumentParser()
    ap.add_argument('--match')
    ap.add_argument('--limit', type=int, default=8)
    args = ap.parse_args()
    # Hızlı yol: maç biten yayınları indirip golleri bulur (bkz. fast_scan).
    waiting = 0
    if not args.match:
        try:
            waiting = fast_scan.run_all() or 0
        except Exception as e:
            log('hızlı yol:', str(e)[-300:])
    extra = f'and h.match_id = {q(args.match)}' if args.match else \
        "and h.created_at > now() - interval '21 days'"
    # Kesitler yalnız indirilmiş tam yayından hazırlanır (YouTube'dan kesit
    # indirilmez; bkz. source_for).
    raw = psql(QUERY.format(tries=MAX_TRIES, extra=extra, limit=max(args.limit, 60)))
    clips = json.loads(raw) if raw else []
    if waiting or clips:
        keep_awake()
    clips.sort(key=lambda c: not fast_scan.local_source(c.get('video_id')))
    if not clips:
        release()
        moment_clips()
        finish_streams()
        return
    for c in clips:
        name = f"{c['minute']}' {c.get('scorer') or ''} · {short(c['home'])}-{short(c['away'])}"
        t_start = time.time()
        apply_style(c)
        # Düzeltme sonrası yeniden: doğrudan yayına yazılır (bekleme alanı yok).
        again = (c.get('err') or '').startswith('yeniden')
        try:
            with tempfile.TemporaryDirectory() as tmp:
                wide, story = make(c, tmp)
                key = f"goals/{c['match_id']}/{c['id']}"
                wide_url = upload(wide, f'{key}.mp4')
                story_url = upload(story, f'{key}_story.mp4')
                upload_yan(c, key)
                # Önce bekleme alanına; maçın bütün golleri hazır olunca
                # release_goal_clips() hepsini birlikte açar.
                if again:
                    v = int(time.time())
                    psql(f"update public.match_highlights set clip_url = {q(f'{wide_url}?v={v}')}, "
                         f"story_url = {q(f'{story_url}?v={v}')}, clip_error = null "
                         f"where id = {q(c['id'])}")
                else:
                    psql(f"update public.match_highlights set staged_clip_url = {q(wide_url)}, "
                         f"staged_story_url = {q(story_url)}, clip_error = null where id = {q(c['id'])}")
                try:
                    archive(c, wide, story)
                except Exception as e:
                    log('arşiv kopyası yazılamadı:', e)
            tt = c.get('_t') or {}
            log('hazır:', name, f"[maç {c['match_id'][:8]}] indirme {tt.get('indirme')} sn, "
                f"dönüştürme {tt.get('donusturme')} sn, toplam {round(time.time() - t_start)} sn")
        except Bekle:
            continue
        except KaynakYok as e:
            # Tam yayın yok: bir daha denenmez (YouTube'a gidilmez).
            msg = str(e)
            log('HATA:', name, msg)
            psql(f"update public.match_highlights set clip_tries = {MAX_TRIES}, "
                 f"clip_error = {q(('bant güncellenemedi: ' if again else '') + msg)} where id = {q(c['id'])}")
            # Düzeltmede eski video yayında kalır; uyarı gönderilmez.
            if not again:
                fail_alert(c, name, msg)
        except Exception as e:
            msg = str(e)[-300:]
            log('HATA:', name, msg)
            psql(f"update public.match_highlights set clip_tries = clip_tries + 1, "
                 f"clip_error = {q(('yeniden: ' if again else '') + msg)} where id = {q(c['id'])}")
            if int(c.get('tries') or 0) + 1 >= MAX_TRIES:
                fail_alert(c, name, msg)
        release()
    moment_clips()
    finish_streams()


def apply_style(c):
    """Sezon clip_style = 'b' ise B/Y2 için gereken bilgiler (dekupe, tür,
    sezon ayarları) eklenir; 'classic' ise kayıt olduğu gibi kalır."""
    try:
        e = clip_b.enrich(psql, q, c['id'])
    except Exception as ex:
        log('tasarım bilgisi okunamadı:', str(ex)[-200:])
        return
    if e and e.get('style') == 'b':
        c.update(e)


def fail_alert(c, name, msg):
    """Son deneme de başarısızsa adminlere hemen Telegram (gece de)."""
    text = (f"⚠️ Gol videosu (MP4) hazırlanamadı\n{name}\n"
            f"{MAX_TRIES} deneme de başarısız; video yayına açılmadı.\n"
            f"Son hata: {msg[-200:]}")
    try:
        psql("select public.telegram_notify(array(select user_id from public.admins "
             f"where user_id is not null), {q(text)})")
        psql(f"update public.match_highlights set clip_alerted_at = now() where id = {q(c['id'])}")
    except Exception as e:
        log('hata uyarısı gönderilemedi:', str(e)[-200:])


MOMENTS = """
select coalesce(json_agg(x), '[]') from (
  select k.id, k.match_id, k.video_id, k.start_sec as start, k.minute, k.clip_tries as tries,
         m.league_id, k.moment_type, k.clip_error as err
    from public.key_moments k
    join public.matches m on m.id = k.match_id
   where ((k.status = 'approved' and k.created_at > now() - interval '21 days')
          -- Onay bekleyen anın MP4'ü tam yayın yerelken hemen hazırlanır
          -- (onaylanınca hemen görünür); 24 saatte onaylanmazsa silinir ve
          -- bir daha işlenmez.
          or (k.status = 'pending' and k.created_at > now() - interval '24 hours'))
     -- Düzenlenen an (clip_error 'yeniden…'): eski video yenisi hazırlanana
     -- kadar yayında kalır.
     and (k.clip_url is null or k.clip_error like 'yeniden%')
     and k.clip_tries < {tries}
     and k.video_id !~ '^http'
   order by (k.status = 'approved') desc, k.created_at desc
   limit 20) x
"""


# Onaylanmamış önemli anların MP4'leri silinir (onaylılar kalır): reddedilen,
# 24 saatte onaylanmamış (demo hariç) ya da yayını maçtan kaldırılmış an.
CLEAN_MOMENTS = """
select coalesce(json_agg(x), '[]') from (
  select k.id, k.clip_url, k.story_url
    from public.key_moments k
    join public.matches m on m.id = k.match_id
   where k.status <> 'approved'
     and (k.clip_url is not null or k.story_url is not null)
     and (k.status = 'rejected'
          or (k.created_at < now() - interval '24 hours'
              and not public.is_demo_league(m.league_id))
          or not exists (select 1 from public.match_media mm
                          where mm.match_id = k.match_id
                            and mm.url like '%' || k.video_id || '%'))
   limit 50) x
"""


def delete_clips(urls):
    """Depodaki MP4'leri siler (clips kovası, genel adresten anahtar)."""
    mark = '/object/public/clips/'
    # Yalnız önemli an dosyaları: bir an gol videosunu gösterebilir
    # (goals/...); o dosya golde kullanılıyor, silinmez.
    keys = [k for k in (u.split(mark, 1)[1].split('?', 1)[0] for u in urls if u and mark in u)
            if k.startswith('moments/')]
    if not keys:
        return
    delete_keys(keys)


def delete_keys(keys):
    """Depodaki dosyaları anahtarla siler (clips kovası + R2 aynası)."""
    req = urllib.request.Request(
        f'{SUPABASE_URL}/storage/v1/object/clips', method='DELETE',
        data=json.dumps({'prefixes': keys}).encode(),
        headers={'apikey': anon_key(), 'Authorization': f'Bearer {admin_token()}',
                 'Content-Type': 'application/json'})
    urllib.request.urlopen(req).read()
    r2.delete(keys, log=log)


def upload_yan(c, key):
    """make()'in hazırladığı yan sürüm `<key>_yan.mp4` olarak yüklenir
    (uygulama adresi clip_url'den türetir); hata kesiti durdurmaz."""
    if not c.get('_yan'):
        return
    try:
        upload(c['_yan'], f'{key}_yan.mp4')
    except Exception as e:
        log('yan sürüm yüklenemedi:', str(e)[-150:])


def clean_moment_clips():
    try:
        items = json.loads(psql(CLEAN_MOMENTS) or '[]')
    except Exception as e:
        log('önemli an temizliği okunamadı:', str(e)[-200:])
        return
    for c in items:
        try:
            yk = yan_surum.yan_key(c.get('clip_url'))
            delete_clips([c.get('clip_url'), c.get('story_url'),
                          yk and f'{SUPABASE_URL}/storage/v1/object/public/clips/{yk}'])
            psql("update public.key_moments set clip_url = null, story_url = null "
                 f"where id = {q(c['id'])}")
        except Exception as e:
            log('önemli an MP4 silinemedi:', c['id'][:8], str(e)[-200:])
    if items:
        log('önemli an temizliği:', len(items), 'anın MP4\'ü silindi')
    # 24 saatte onaylanmayan an düşer (reddedildi sayılır); bir daha işlenmez.
    try:
        n = psql("""
with x as (
  update public.match_clips c set status = 'rejected'
    from public.matches m
   where m.id = c.match_id and c.kind <> 'goal' and c.status = 'pending'
     and c.created_at < now() - interval '24 hours'
     -- 2026-12-26: Belirsiz (review_label) düşmez: modelin eğitimi için kalır
     and c.review_label is distinct from 'unsure'
     and not public.is_demo_league(m.league_id)
  returning c.id)
select count(*) from x""")
        if n and n.strip() not in ('', '0'):
            log('önemli an: 24 saatte onaylanmayan', n.strip(), 'an düştü')
    except Exception as e:
        log('önemli an süresi işlenemedi:', str(e)[-200:])


def moment_clips(limit=4):
    """Onaylı ve yüksek güvenli bekleyen önemli anların MP4'leri (yatay +
    yazısız hikâye); doğrudan
    key_moments.clip_url / story_url'e yazılır (bekleme alanı yok)."""
    clean_moment_clips()
    try:
        items = json.loads(psql(MOMENTS.format(tries=MAX_TRIES)) or '[]')
    except Exception as e:
        log('önemli an listesi okunamadı:', str(e)[-200:])
        return
    # Yalnız yerel tam yayından (YouTube'a gidilmez; yoksa an atlanır).
    for c in items:
        c['plain'] = True
        apply_style(c)
        # Düzenleme sonrası yeniden: eski video yenisi hazır olana kadar kalır.
        again = (c.get('err') or '').startswith('yeniden')
        name = f"{c.get('minute') or '?'}' önemli an ({c.get('moment_type')})"
        try:
            with tempfile.TemporaryDirectory() as tmp:
                wide, story = make(c, tmp, zoom=1.0)
                key = f"moments/{c['match_id']}/{c['id']}"
                # Aynı adla üzerine yazılır; ?v= önbellekteki eski videoyu atlatır.
                ver = f'?v={int(time.time())}'
                wide_url = upload(wide, f'{key}.mp4') + ver
                story_url = upload(story, f'{key}_story.mp4') + ver
                upload_yan(c, key)
            psql(f"update public.key_moments set clip_url = {q(wide_url)}, story_url = {q(story_url)}, "
                 f"clip_error = null where id = {q(c['id'])}")
            log('önemli an hazır:', name, f"[maç {c['match_id'][:8]}]")
        except Bekle:
            continue
        except KaynakYok as e:
            log('önemli an atlandı:', name, str(e))
            # Düzenlenmiş anda eski video kalır (yalnız bant güncellenemedi).
            psql(f"update public.key_moments set clip_tries = {MAX_TRIES}, clip_error = "
                 f"{q(('bant güncellenemedi: ' if again else '') + str(e))} where id = {q(c['id'])}")
        except Exception as e:
            msg = str(e)[-300:]
            log('önemli an HATA:', name, msg)
            psql(f"update public.key_moments set clip_tries = clip_tries + 1, clip_error = "
                 f"{q(('yeniden: ' if again else '') + msg)} where id = {q(c['id'])}")


def finish_streams():
    try:
        fast_scan.finish()
    except Exception as e:
        log('tam yayın temizliği:', str(e)[-300:])
    try:
        clean_reserves()
    except Exception as e:
        log('yedek parça temizliği:', str(e)[-300:])


# Disk freni (2026-12-24: disk %100 doldu, kesitler durdu): kullanım DISK_SINIR'ı
# geçince tam yayın indirilmez; adminlere Telegram (en çok 6 saatte bir).
DISK_SINIR = 0.90
_DISK_UYARI = os.path.expanduser('~/Library/Application Support/LigMasasi/disk_uyari.json')


def disk_dolu():
    import shutil
    try:
        u = shutil.disk_usage(VIDEO_DIR)          # videoların diski (harici SSD ya da bilgisayar)
    except OSError:
        return False
    oran = u.used / u.total
    if oran < DISK_SINIR:
        return False
    try:
        son = json.load(open(_DISK_UYARI)).get('at', 0)
    except (OSError, ValueError):
        son = 0
    if time.time() - son > 6 * 3600:
        try:
            json.dump({'at': time.time()}, open(_DISK_UYARI, 'w'))
        except OSError:
            pass
        log(f'disk %{oran * 100:.0f} dolu: tam yayın indirilmiyor')
        notify_admins(f'💾 Bilgisayarın diski %{oran * 100:.0f} dolu ({u.free / 1e9:.1f} GB boş).\n'
                      'Maç yayınları indirilmiyor; gol ve önemli an videoları yer açılınca hazırlanacak.')
    return True


def notify_admins(text):
    """Adminlere Telegram (sessiz saatte sessiz, bekletilmeden)."""
    try:
        psql("select public.telegram_notify(array(select user_id from public.admins "
             f"where user_id is not null), {q(text)})")
    except Exception as e:
        log('Telegram gönderilemedi:', str(e)[-200:])


def release():
    """Bütün golleri hazır (ya da 3 denemede hazırlanamamış) maçların
    MP4'lerini birlikte yayına açar."""
    try:
        t0 = psql('select now()').strip()
        n = psql('select public.release_goal_clips()')
        if n and n.strip() not in ('', '0'):
            log('yayına açıldı:', n.strip(), 'gol videosu')
            # Maç başına bildirim: "Feriköy - Aras: 2 gol videosu hazır ve yayında".
            raw = psql(f"""
select coalesce(json_agg(x), '[]') from (
  select th.name as home, ta.name as away, count(*) as n
    from public.match_highlights h
    join public.matches m on m.id = h.match_id
    join public.teams th on th.id = m.home_team_id
    join public.teams ta on ta.id = m.away_team_id
   where h.clip_released_at >= {q(t0)}::timestamptz
   group by th.name, ta.name) x""")
            for r in json.loads(raw or '[]'):
                notify_admins(f"🎬 {r['home']} - {r['away']}\n{r['n']} gol videosu (MP4) hazır ve yayında.")
    except subprocess.CalledProcessError as e:
        # Komut satırında veritabanı adresi var; yalnız hata metni yazılır.
        log('yayına açılamadı:', (e.stderr or '').strip()[-300:])
    except Exception as e:
        log('yayına açılamadı:', type(e).__name__)


# fast_scan bu modülü 'goal_clips' adıyla kullanır (betik olarak çalışırken
# ikinci kopya yüklenmesin).
sys.modules.setdefault('goal_clips', sys.modules[__name__])
import fast_scan  # noqa: E402
import clip_b  # noqa: E402
import smart_cut  # noqa: E402
import yan_surum  # noqa: E402
import disk_bekcisi  # noqa: E402
import r2  # noqa: E402  (R2 aynası, not 50)

if __name__ == '__main__':
    # Maç sonu işleri canlı gol kesitinden (canli_gol.py) düşük öncelikli: aynı anda
    # çalışınca canlı kesit 4 dk'dan 10 dk'ya çıkıyordu (23.12). İşlemci boşsa fark yok.
    try:
        os.nice(10)
    except OSError:
        pass
    lock = os.path.join(tempfile.gettempdir(), 'ligmasasi_goal_clips.lock')
    try:
        fd = os.open(lock, os.O_CREAT | os.O_EXCL)
    except FileExistsError:
        # Önceki çalışma sürüyor (ya da yarım kaldı; 90 dk sonra kilit düşer).
        if datetime.datetime.now().timestamp() - os.path.getmtime(lock) < 5400:
            sys.exit(0)
        os.remove(lock)
        fd = os.open(lock, os.O_CREAT | os.O_EXCL)
    try:
        main()
    finally:
        os.close(fd)
        os.remove(lock)
