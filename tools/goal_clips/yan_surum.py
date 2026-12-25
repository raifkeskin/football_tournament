"""Instagram için yan çevrilmiş sürüm (gol ve önemli an kesitleri).

Yatay kesitin görüntüsü 90° saat yönünde döndürülür ve 1080x1920 dikey
çerçeveyi tamamen doldurur; başta 2,6 sn "Telefonu Yan Çevir" girişi olur.
Instagram dosyayı normal dikey video sanar; izleyen telefonu sola
çevirince gol tam ekran yatay görünür.

Dosya yatay kesitle aynı yerde, adı `<anahtar>_yan.mp4` (uygulama adresi
clip_url'den türetir; veritabanında ayrı alan yok). Yalnız paylaşım için:
YAN_KEEP_DAYS gün sonra silinir (uygulama dosya yoksa dikey hikâye
sürümünü gönderir).

  - make() içinden: build_cmd() 1080p birleşik görüntüden (720p'ye
    küçültülmeden) üretir.
  - backfill(): eski kesitlerde depodaki yatay MP4'ten üretir.
  - clean_old(): süresi dolan dosyaları siler.
"""
import json
import math
import os
import subprocess
import tempfile
import time
import urllib.request

BREW = '/opt/homebrew/bin'
W, H, FPS = 1080, 1920, 30
INTRO_SEC = 2.6
RATE = '10M'   # 2026-12-25: Instagram yeniden sıkıştırdığı için yüksek (4M bulanıktı); 5 gün tutulur
YAN_KEEP_DAYS = 5
CACHE = os.path.expanduser('~/Library/Caches/LigMasasi')
SUBS = {True: 'Golü tam ekran izle', False: 'Tam ekran izle'}
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
FONTS = os.path.join(ROOT, 'assets', 'fonts')
LOGO = os.path.join(ROOT, 'assets', 'images', 'app_logo.png')

ENC = ['-c:v', 'h264_videotoolbox', '-profile:v', 'high',
       '-b:v', RATE, '-maxrate', RATE, '-bufsize', RATE]


def _run(cmd):
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError((r.stderr or r.stdout).strip()[-400:])


def _intro_frames(folder, sub):
    from PIL import Image, ImageDraw, ImageFont
    big = ImageFont.truetype(os.path.join(FONTS, 'BarlowCondensed-ExtraBold.ttf'), 104)
    small = ImageFont.truetype(os.path.join(FONTS, 'Barlow-SemiBold.ttf'), 46)
    logo = Image.open(LOGO).convert('RGBA')
    logo.thumbnail((190, 190))
    bg, gold = (8, 18, 38), (251, 191, 36)

    S = 4  # telefon simgesi süper örneklemeyle (kenarlar düzgün)
    pw, ph = 250 * S, 440 * S
    ph_im = Image.new('RGBA', (pw + 40 * S, ph + 40 * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(ph_im)
    x0 = y0 = 20 * S
    d.rounded_rectangle([x0, y0, x0 + pw, y0 + ph], radius=44 * S,
                        outline=(255, 255, 255), width=14 * S)
    d.rounded_rectangle([x0 + 34 * S, y0 + 60 * S, x0 + pw - 34 * S, y0 + ph - 60 * S],
                        radius=10 * S, fill=(16, 185, 129))
    cx, cy = x0 + pw // 2, y0 + ph // 2
    d.line([x0 + 34 * S, cy, x0 + pw - 34 * S, cy], fill=(255, 255, 255), width=5 * S)
    d.ellipse([cx - 40 * S, cy - 40 * S, cx + 40 * S, cy + 40 * S],
              outline=(255, 255, 255), width=5 * S)
    d.rounded_rectangle([cx - 30 * S, y0 + 26 * S, cx + 30 * S, y0 + 36 * S],
                        radius=5 * S, fill=(255, 255, 255))
    phone = ph_im.resize((ph_im.width // S, ph_im.height // S), Image.LANCZOS)

    def ease(t):
        return 0.5 - 0.5 * math.cos(math.pi * max(0.0, min(1.0, t)))

    def arrow(dr, a):
        if a <= 0.02:
            return
        acx, acy, r = W // 2, 860, 330
        start, end = -60, -60 - 100 * a
        dr.arc([acx - r, acy - r, acx + r, acy + r], start=end, end=start, fill=gold, width=16)
        th = math.radians(end)
        ex, ey = acx + r * math.cos(th), acy + r * math.sin(th)
        tx, ty, nx, ny, L = math.sin(th), -math.cos(th), math.cos(th), math.sin(th), 46
        dr.polygon([(ex + tx * L, ey + ty * L), (ex + nx * L * 0.6, ey + ny * L * 0.6),
                    (ex - nx * L * 0.6, ey - ny * L * 0.6)], fill=gold)

    n = round(INTRO_SEC * FPS)
    for i in range(n):
        t = i / FPS
        a = ease((t - 0.5) / 0.8)  # 0,5–1,3 sn arası döner, sonra bekler
        im = Image.new('RGB', (W, H), bg)
        im.paste(logo, ((W - logo.width) // 2, 230), logo)
        dr = ImageDraw.Draw(im)
        rp = phone.rotate(90 * a, expand=True, resample=Image.BICUBIC)
        im.paste(rp, ((W - rp.width) // 2, 860 - rp.height // 2), rp)
        arrow(dr, a)
        for txt, f, y, col in (('TELEFONU YAN ÇEVİR', big, 1300, (255, 255, 255)),
                               (sub, small, 1430, (148, 163, 184))):
            dr.text(((W - dr.textlength(txt, font=f)) / 2, y), txt, font=f, fill=col)
        im.save(os.path.join(folder, f'f{i:03d}.png'))


def intro(goal=True):
    """Giriş videosu (gol / önemli an; bir kez üretilir, önbellekte kalır)."""
    path = os.path.join(CACHE, f"yan_giris_{'gol' if goal else 'an'}_v1.mp4")
    if os.path.exists(path) and os.path.getsize(path) > 10_000:
        return path
    os.makedirs(CACHE, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        _intro_frames(tmp, SUBS[bool(goal)])
        part = os.path.join(tmp, 'giris.mp4')
        _run([f'{BREW}/ffmpeg', '-v', 'error', '-y', '-framerate', str(FPS),
              '-i', os.path.join(tmp, 'f%03d.png'),
              '-f', 'lavfi', '-t', str(INTRO_SEC), '-i', 'anullsrc=r=44100:cl=stereo',
              '-map', '0:v', '-map', '1:a', '-shortest', *ENC, '-pix_fmt', 'yuv420p',
              '-c:a', 'aac', '-b:a', '128k', part])
        os.replace(part, path)
    return path


def _has_audio(path):
    r = subprocess.run([f'{BREW}/ffprobe', '-v', 'error', '-select_streams', 'a',
                        '-show_entries', 'stream=index', '-of', 'csv=p=0', path],
                       capture_output=True, text=True)
    return bool(r.stdout.strip())


def build_cmd(src, extra_inputs, wide_fc_1080, dur, out, fade_out=0.0, goal=True):
    """make() içindeki yatay birleşik görüntüden (1920x1080, bantlarla) yan
    sürüm komutu. wide_fc_1080: yatay filtre zinciri, sonu `[out]`,
    720p küçültmesi çıkarılmış."""
    k = 1 + extra_inputs.count('-i')          # giriş videosunun sırası
    audio = _has_audio(src)
    fade = (f'afade=t=out:st={max(0.0, dur - fade_out):.2f}:d={fade_out},'
            if fade_out else '')
    body_a = (f'[0:a]{fade}aresample=44100,aformat=channel_layouts=stereo[ma];' if audio else
              f'anullsrc=r=44100:cl=stereo,atrim=0:{dur:.2f}[ma];')
    fc = (wide_fc_1080.replace('[out]', '[w]') + ';'
          f'[w]transpose=1,scale={W}:{H}:flags=lanczos,fps={FPS},format=yuv420p,setsar=1[wr];'
          f'[{k}:v]fps={FPS},format=yuv420p,setsar=1[iv];'
          f'[{k}:a]aresample=44100,aformat=channel_layouts=stereo[ia];'
          + body_a +
          '[iv][ia][wr][ma]concat=n=2:v=1:a=1[v][a]')
    return [f'{BREW}/ffmpeg', '-v', 'error', '-y', '-i', src, *extra_inputs, '-i', intro(goal),
            '-filter_complex', fc, '-map', '[v]', '-map', '[a]', *ENC, '-pix_fmt', 'yuv420p',
            '-c:a', 'aac', '-b:a', '128k', '-movflags', '+faststart', out]


def _duration(path):
    r = subprocess.run([f'{BREW}/ffprobe', '-v', 'error', '-show_entries', 'format=duration',
                        '-of', 'csv=p=0', path], capture_output=True, text=True)
    try:
        return float(r.stdout.strip())
    except ValueError:
        return 30.0


def from_wide(wide_mp4, out, goal=True):
    """Depodaki yatay MP4'ten (bantları içinde) yan sürüm."""
    body_a = ('[0:a]aresample=44100,aformat=channel_layouts=stereo[ma];' if _has_audio(wide_mp4)
              else f'anullsrc=r=44100:cl=stereo,atrim=0:{_duration(wide_mp4):.2f}[ma];')
    fc = (f'[0:v]transpose=1,scale={W}:{H}:flags=lanczos,fps={FPS},format=yuv420p,setsar=1[wr];'
          f'[1:v]fps={FPS},format=yuv420p,setsar=1[iv];'
          '[1:a]aresample=44100,aformat=channel_layouts=stereo[ia];'
          + body_a +
          '[iv][ia][wr][ma]concat=n=2:v=1:a=1[v][a]')
    _run([f'{BREW}/ffmpeg', '-v', 'error', '-y', '-i', wide_mp4, '-i', intro(goal),
          '-filter_complex', fc, '-map', '[v]', '-map', '[a]', *ENC, '-pix_fmt', 'yuv420p',
          '-c:a', 'aac', '-b:a', '128k', '-movflags', '+faststart', out])


def yan_key(clip_url):
    """clip_url → yan sürümün depo anahtarı (clips kovası) ya da None."""
    mark = '/object/public/clips/'
    if not clip_url or mark not in clip_url:
        return None
    key = clip_url.split(mark, 1)[1].split('?', 1)[0]
    return key[:-4] + '_yan.mp4' if key.endswith('.mp4') and not key.endswith('_yan.mp4') else None


def _key_sql(col):
    return (f"regexp_replace(split_part(split_part({col}, '/object/public/clips/', 2), '?', 1), "
            "'\\.mp4$', '_yan.mp4')")


BACKFILL = """
select coalesce(json_agg(x), '[]') from (
  select c.id, c.kind, c.clip_url
    from public.match_clips c
   where c.status = 'approved' and c.clip_url like '%/object/public/clips/%.mp4%'
     and c.created_at > now() - interval '{days} days'
     and not exists (select 1 from storage.objects o
                      where o.bucket_id = 'clips' and o.name = {key})
   order by c.created_at desc
   limit {limit}) x
"""


def backfill(psql, upload, log, days=7, limit=200):
    """Yan sürümü olmayan onaylı gol / an kesitleri (son `days` gün):
    depodaki yatay MP4'ten üretilir."""
    items = json.loads(psql(BACKFILL.format(days=int(days), limit=int(limit),
                                            key=_key_sql('c.clip_url'))) or '[]')
    done = 0
    for c in items:
        key = yan_key(c['clip_url'])
        if not key:
            continue
        try:
            with tempfile.TemporaryDirectory() as tmp:
                src, out = os.path.join(tmp, 'w.mp4'), os.path.join(tmp, 'yan.mp4')
                urllib.request.urlretrieve(c['clip_url'], src)
                from_wide(src, out, goal=c['kind'] == 'goal')
                upload(out, key)
            done += 1
            log('yan sürüm (eski kesit):', c['kind'], c['id'][:8])
        except Exception as e:
            log('yan sürüm üretilemedi:', c['id'][:8], str(e)[-200:])
    return done


def clean_old(psql, delete_keys, log):
    """YAN_KEEP_DAYS günden eski yan sürümler silinir (yalnız paylaşım içindi)."""
    keys = json.loads(psql(
        "select coalesce(json_agg(name), '[]') from (select name from storage.objects "
        "where bucket_id = 'clips' and name like '%\\_yan.mp4' "
        f"and coalesce(updated_at, created_at) < now() - interval '{YAN_KEEP_DAYS} days' "
        "limit 100) x") or '[]')
    keys = [k for k in keys if k.endswith('_yan.mp4')]
    if keys:
        delete_keys(keys)
        log('yan sürüm temizliği:', len(keys), 'dosya silindi')
