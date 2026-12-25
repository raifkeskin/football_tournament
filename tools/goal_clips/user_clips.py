"""Maçtan Kesit Al: kullanıcının istediği aralığı tam yayından keser.

launchd (com.ligmasasi.user-clips) dakikada bir çalıştırır:
  1. Sıradaki istek (user_clips 'queued'): bilgisayardaki tam yayından kesilir,
     altta (seçildiyse) takım logosu + futbolcu adı, sağ altta Lig Masası;
     720p, depoya (clips/user/...) yüklenir, kullanıcıya bildirim.
  2. Arşivden İndir ('restoring'): Drive'daki dosya 24 saatliğine yeniden
     yüklenir, bildirim.
  3. Arşiv: maçın tam yayını silinince hazır kesitler Drive'a
     (LigMasasi/Kullanıcı Kesitleri) taşınır, depodan silinir; geri
     getirilenler 24 saat sonra yeniden depodan silinir.
  4. Skorbord saati eşlemesi (clock_map): tam yayını bilgisayarda olan
     bitmiş maçlar için bir kez (Apple Vision, yerel).
Tam yayının silinmesi (fast_scan.finish) kesit alma süresi (maç sonu +
2 gün) dolmadan ve süren iş varken beklenir: user_clip_hold().
"""
from __future__ import annotations

import datetime
import json
import os
import shutil
import sys
import tempfile
import time
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import goal_clips as g  # noqa: E402
import fast_scan as fs  # noqa: E402
import clip_b as b  # noqa: E402
import clock_map  # noqa: E402
from PIL import Image, ImageChops, ImageDraw  # noqa: E402

MAX_TRIES = 3
RESTORE_HOURS = 24
DRIVE_SUB = 'Kullanıcı Kesitleri'


def _rows(sql):
    return json.loads(g.psql(f"select coalesce(json_agg(x), '[]') from ({sql}) x") or '[]')


def _push(uid, clip_id, title, body):
    try:
        g.psql("select public.push_send_split(array[{0}]::uuid[], array[{0}]::uuid[], {1}, {2}, '/', {3})"
               .format(g.q(uid), g.q(title), g.q(body), g.q(f'ukesit-{clip_id}')))
    except Exception as e:
        g.log('kesit bildirimi gönderilemedi:', str(e)[-200:])


def _delete_storage(url):
    mark = '/object/public/clips/'
    if not url or mark not in url:
        return
    key = url.split(mark, 1)[1].split('?', 1)[0]
    if not key.startswith('user/'):
        return  # yalnız kullanıcı kesitleri
    req = urllib.request.Request(
        f'{g.SUPABASE_URL}/storage/v1/object/clips', method='DELETE',
        data=json.dumps({'prefixes': [key]}).encode(),
        headers={'apikey': g.anon_key(), 'Authorization': f'Bearer {g.admin_token()}',
                 'Content-Type': 'application/json'})
    urllib.request.urlopen(req).read()
    g.r2.delete([key], log=g.log)


# --- tam yayın silinmeden önce (fast_scan.finish) --------------------------------

def user_clip_hold(match_id):
    """Tam yayın silinmesin mi? Özellik açıksa (ya da maçta kesit isteği
    varsa) kesit alma süresi dolana kadar ve sıradaki / süren iş bitene
    kadar True. Süre dolduktan 5 dk sonra silinir (son anda gelen istek
    sıraya girmiş olur)."""
    if not match_id:
        return False
    try:
        return g.psql(f"""
select exists (select 1 from public.user_clips c
                where c.match_id = {g.q(match_id)} and c.status in ('queued', 'running'))
    or ((coalesce((select value = 'true'::jsonb from public.app_settings
                    where key = 'user_clips_enabled'), false)
         or exists (select 1 from public.user_clips c where c.match_id = {g.q(match_id)}))
        and coalesce(now() < public.user_clip_until({g.q(match_id)}) + interval '5 minutes', false))
""") == 't'
    except Exception as e:
        g.log('kesit süresi okunamadı (yayın silinmedi):', str(e)[-150:])
        return True


# --- kesim -----------------------------------------------------------------------

def _overlay(c, out, tmp):
    W, H = b.WW, b.WH
    im = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    if c.get('show_brand') and (c.get('name') or c.get('logo')):
        gh = Image.linear_gradient('L').rotate(-90).resize((1150, 300))
        gv = Image.linear_gradient('L').resize((1150, 300)).point(lambda v: min(255, int(v * 2.2)))
        mask = ImageChops.multiply(gh, gv).point(lambda v: int(v * 0.78))
        dark = Image.new('RGBA', (1150, 300), (11, 18, 32, 255))
        dark.putalpha(mask)
        im.alpha_composite(dark, (0, H - 300))
        x = 60
        logo = g.fetch(c.get('logo'), os.path.join(tmp, 'team.png')) if c.get('logo') else None
        if logo:
            b.paste_logo(im, logo, 140, H - 150, 170, shadow=True)
            x = 260
        name = g.tr_upper(c.get('name') or '')
        if name:
            f = b.XB(70)
            while d.textlength(name, font=f) > W - x - 620 and f.size > 40:
                f = b.XB(f.size - 4)
            for dx, dy, fill in ((3, 3, (0, 0, 0, 160)), (0, 0, b.WHITE)):
                d.text((x + dx, H - 195 + dy), name, font=f, fill=fill)
    fy = b.XB(44)
    tw = d.textlength('LİG MASASI', font=fy)
    bw = int(76 + 14 + tw + 28)
    x0, y0 = W - bw - 30, H - 130
    im.alpha_composite(Image.new('RGBA', (bw, 100), (11, 18, 32, 150)), (x0, y0))
    b.paste_logo(im, b.APP_LOGO, x0 + 14 + 38, y0 + 50, 76)
    d.text((x0 + 14 + 76 + 14, y0 + 22), 'LİG MASASI', font=fy, fill=b.WHITE)
    im.resize((1280, 720), Image.LANCZOS).save(out)


def _cut(c, src, out, tmp):
    ov = os.path.join(tmp, 'ov.png')
    _overlay(c, ov, tmp)
    dur = int(c['end_sec']) - int(c['start_sec'])
    g.run([f'{g.BREW}/ffmpeg', '-v', 'error', '-y', '-ss', str(c['start_sec']), '-i', src,
           '-i', ov, '-t', str(dur), '-filter_complex',
           '[0:v]scale=1280:720:flags=lanczos[v];[v][1:v]overlay=0:0,format=yuv420p[out]',
           '-map', '[out]', '-map', '0:a?', *g.venc('wide', '20', 'medium'),
           '-af', f'afade=t=out:st={max(0, dur - 0.4):.2f}:d=0.4',
           '-c:a', 'aac', '-b:a', '128k', '-movflags', '+faststart', out])
    g.check_video(out, 'kullanıcı kesiti', min_sec=dur * 0.8, min_bytes=100_000)


INFO = """
select c.id, c.user_id, c.match_id, c.video_id, c.start_sec, c.end_sec, c.start_label,
       c.end_label, c.show_brand, c.tries, c.clip_url, c.archive_path,
       trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')) as name,
       t.logo_url as logo, th.name as home, ta.name as away, m.match_date as date
  from public.user_clips c
  join public.matches m on m.id = c.match_id
  join public.teams th on th.id = m.home_team_id
  join public.teams ta on ta.id = m.away_team_id
  left join public.players p on p.id = c.player_id
  left join public.teams t on t.id = c.team_id
"""


def _label(c):
    a, e = c.get('start_label') or '', c.get('end_label') or ''
    return f'{a}–{e}' if a and e else f"{int(c['end_sec']) - int(c['start_sec'])} sn"


def process_one():
    """Sıradaki bir isteği keser. İş yaptıysa True."""
    # Yarım kalan (30 dk) iş sıraya döner ya da hata olur.
    g.psql("update public.user_clips set status = case when tries >= 3 then 'error' else 'queued' end, "
           "error = case when tries >= 3 then 'yarım kaldı' else error end "
           "where status = 'running' and coalesce(ready_at, created_at) < now() - interval '30 minutes'")
    got = _rows(f"""{INFO} where c.id = (
        select id from public.user_clips where status = 'queued'
         order by created_at limit 1)""")
    if not got:
        return False
    c = got[0]
    g.psql(f"update public.user_clips set status = 'running', tries = tries + 1, ready_at = now() "
           f"where id = {g.q(c['id'])} and status = 'queued'")
    src = fs.local_source(c['video_id'])
    if not src:
        g.psql(f"update public.user_clips set status = 'error', error = 'tam yayın yok', ready_at = null "
               f"where id = {g.q(c['id'])}")
        _push(c['user_id'], c['id'], 'Kesit hazırlanamadı',
              f"{c['home']} – {c['away']} · {_label(c)}\nMaç yayını artık yok; hakkın geri verildi.")
        g.log('kullanıcı kesiti: tam yayın yok', c['id'][:8])
        return True
    tmp = tempfile.mkdtemp(prefix='ukesit_')
    try:
        out = os.path.join(tmp, 'kesit.mp4')
        t0 = time.time()
        _cut(c, src, out, tmp)
        url = g.upload(out, f"user/{c['match_id']}/{c['id']}.mp4")
        g.psql(f"update public.user_clips set status = 'ready', clip_url = {g.q(url)}, error = null, "
               f"ready_at = now() where id = {g.q(c['id'])}")
        _push(c['user_id'], c['id'], 'Kesitin Hazır 🎬',
              f"{c['home']} – {c['away']} · {_label(c)}\nTelefona indir ya da paylaş.")
        g.log(f"kullanıcı kesiti hazır: {c['home']}-{c['away']} {_label(c)} "
              f"({int(c['end_sec']) - int(c['start_sec'])} sn, {round(time.time() - t0)} sn)")
    except Exception as e:
        msg = str(e)[-300:]
        last = int(c.get('tries') or 0) + 1 >= MAX_TRIES
        g.psql(f"update public.user_clips set status = {g.q('error' if last else 'queued')}, "
               f"error = {g.q(msg)}, ready_at = null where id = {g.q(c['id'])}")
        g.log('kullanıcı kesiti HATA:', c['id'][:8], msg)
        if last:
            _push(c['user_id'], c['id'], 'Kesit hazırlanamadı',
                  f"{c['home']} – {c['away']} · {_label(c)}\nHakkın geri verildi; tekrar deneyebilirsin.")
            g.notify_admins(f"⚠️ Kullanıcı kesiti hazırlanamadı ({c['home']} - {c['away']}): {msg[-150:]}")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    return True


# --- Drive arşivi --------------------------------------------------------------

def _drive_dir(c):
    if not g.DRIVE_ROOTS:
        return None
    date = str(c.get('date') or '')
    match = f"{date} {g.short(c['home'])}-{g.short(c['away'])} #{c['match_id'][:6]}".strip()
    folder = os.path.join(g.DRIVE_ROOTS[0], DRIVE_SUB, match.replace('/', '-'))
    os.makedirs(folder, exist_ok=True)
    return folder


def archive():
    """Tam yayını silinmiş maçların hazır kesitleri Drive'a; geri getirilip
    süresi dolanlar depodan silinir."""
    rows = _rows(f"""{INFO}
 where c.status = 'ready' and (
       (c.restore_until is null and c.archive_path is null and exists (
          select 1 from public.match_highlight_jobs j
           where j.match_id = c.match_id and j.stream_deleted_at is not null))
    or (c.restore_until is not null and c.restore_until < now()))
 order by c.created_at limit 20""")
    for c in rows:
        try:
            path = c.get('archive_path')
            if not path:
                folder = _drive_dir(c)
                if not folder:
                    g.log('kullanıcı kesiti arşivi: Drive klasörü yok; depoda kalıyor')
                    return
                base = f"{c.get('name') or 'Kesit'} {_label(c)} {c['id'][:6]}".replace('/', '-').replace(':', '.')
                path = os.path.join(folder, base + '.mp4')
                with urllib.request.urlopen(c['clip_url']) as r, open(path, 'wb') as f:
                    shutil.copyfileobj(r, f)
                if os.path.getsize(path) < 50_000:
                    raise RuntimeError('Drive kopyası eksik')
            _delete_storage(c['clip_url'])
            g.psql(f"update public.user_clips set status = 'archived', clip_url = null, "
                   f"archive_path = {g.q(path)}, restore_until = null, "
                   f"archived_at = coalesce(archived_at, now()) where id = {g.q(c['id'])}")
            g.log('kullanıcı kesiti Drive\'a taşındı:', os.path.basename(path))
        except Exception as e:
            g.log('kullanıcı kesiti arşivlenemedi:', c['id'][:8], str(e)[-200:])


def restore():
    rows = _rows(f"{INFO} where c.status = 'restoring' order by c.created_at limit 3")
    for c in rows:
        path = c.get('archive_path')
        if not path or not os.path.exists(path):
            g.psql(f"update public.user_clips set status = 'archived' where id = {g.q(c['id'])}")
            _push(c['user_id'], c['id'], 'Kesit bulunamadı',
                  f"{c['home']} – {c['away']} · {_label(c)}\nArşivdeki dosyaya ulaşılamadı.")
            g.log('arşiv kesiti yok:', c['id'][:8])
            continue
        try:
            url = g.upload(path, f"user/{c['match_id']}/{c['id']}-r{int(time.time())}.mp4")
            g.psql(f"update public.user_clips set status = 'ready', clip_url = {g.q(url)}, "
                   f"restore_until = now() + interval '{RESTORE_HOURS} hours' where id = {g.q(c['id'])}")
            _push(c['user_id'], c['id'], 'Kesitin İndirilebilir 🎬',
                  f"{c['home']} – {c['away']} · {_label(c)}\n{RESTORE_HOURS} saat içinde telefona indir.")
            g.log('arşiv kesiti geri yüklendi:', c['id'][:8])
        except Exception as e:
            g.log('arşiv kesiti yüklenemedi:', c['id'][:8], str(e)[-200:])


# --- skorbord saati ---------------------------------------------------------------

def clock_maps():
    rows = _rows("""
select j.match_id, j.video_id from public.match_highlight_jobs j
  join public.matches m on m.id = j.match_id
 where j.status = 'done' and j.video_id is not null and j.clock_map is null
   and j.stream_deleted_at is null and m.status::text = 'finished'
   and m.match_date >= current_date - 3
 order by m.match_date desc""")
    for r in rows:
        src = fs.local_source(r['video_id'])
        if not src:
            continue
        try:
            pts = clock_map.build(src, log=g.log)
        except Exception as e:
            g.log('saat eşlemesi atlandı:', str(e)[-200:])
            pts = []
        g.psql(f"update public.match_highlight_jobs set clock_map = {g.q(json.dumps(pts))}::jsonb "
               f"where match_id = {g.q(r['match_id'])}")
        return  # çalışma başına bir maç (~1-2 dk)


def main():
    t_end = time.time() + 50
    worked = True
    while worked and time.time() < t_end:
        worked = process_one()
    restore()
    archive()
    if not process_pending():
        clock_maps()


def process_pending():
    return g.psql("select exists (select 1 from public.user_clips where status = 'queued')") == 't'


if __name__ == '__main__':
    lock = os.path.join(tempfile.gettempdir(), 'ligmasasi_user_clips.lock')
    try:
        fd = os.open(lock, os.O_CREAT | os.O_EXCL)
    except FileExistsError:
        if time.time() - os.path.getmtime(lock) < 1800:
            sys.exit(0)
        os.remove(lock)
        fd = os.open(lock, os.O_CREAT | os.O_EXCL)
    try:
        main()
    except Exception as e:
        g.log('kullanıcı kesitleri:', str(e)[-300:])
    finally:
        os.close(fd)
        os.remove(lock)
