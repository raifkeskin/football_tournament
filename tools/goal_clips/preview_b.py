#!/usr/bin/env python3
"""B/Y2 tasarımı önizlemesi: bir maçın golleri + önemli anları (onaylı ya
da bekleyen) yeni tasarımla hazırlanır, yalnız adminin Telegram'ına gider.
Uygulamadaki videolar ve kayıtlar DEĞİŞMEZ (dosyalar clips/preview/ altında).

Kullanım: preview_b.py <match_id> [--png DIR] [--only ID]
  --png: video yerine yalnız katmanları DIR'e çizer (hızlı göz kontrolü).
"""
import argparse
import json
import os
import shutil
import tempfile

import goal_clips as gc
import clip_b

ITEMS = """
select coalesce(json_agg(x.id order by x.minute nulls last), '[]') from (
  select h.id, h.minute from public.match_highlights h
   where h.match_id = {m} and h.kind = 'goal' and h.status = 'approved'
     and h.video_id !~ '^http'
  union all
  select k.id, k.minute from public.key_moments k
   where k.match_id = {m} and k.status <> 'rejected') x
"""


def send_admin_video(url, caption):
    """Admin(ler)in Telegram'ına video (adres ile; Telegram kendisi indirir)."""
    gc.psql(f"""
do $$
declare v_chat bigint; v_id bigint;
begin
  for v_chat in select distinct tl.chat_id from public.telegram_links tl
                  join public.admins a on a.user_id = tl.user_id loop
    insert into public.telegram_outbox (method, body, status)
    values ('sendVideo', jsonb_build_object('chat_id', v_chat, 'video', {gc.q(url)},
            'caption', {gc.q(caption)}, 'supports_streaming', true), 'pending')
    returning id into v_id;
    perform public.telegram_outbox_send(v_id);
  end loop;
end $$;""")


_orig_local = gc.fast_scan.local_source


def use_clip(c, item_id, tmp):
    """Hazır yatay gol videosu kaynak olur (20 sn, baştan). Köşedeki eski
    Lig Masası kutusu delogo ile silinir (Y2 aynı yere yenisini koyar)."""
    import urllib.request
    url = gc.psql(f"select clip_url from public.match_highlights where id = {gc.q(item_id)}")
    if not url:
        raise RuntimeError('hazır gol videosu yok')
    raw, clean = os.path.join(tmp, 'clip_raw.mp4'), os.path.join(tmp, 'clip_clean.mp4')
    urllib.request.urlretrieve(url, raw)
    from PIL import Image, ImageDraw
    tw = ImageDraw.Draw(Image.new('RGB', (1, 1))).textlength('LİG MASASI', font=clip_b.XB(44))
    bw = int(76 + 14 + tw + 28)
    gc.run([f'{gc.BREW}/ffmpeg', '-v', 'error', '-y', '-i', raw, '-vf',
            f'delogo=x={1920 - bw - 32}:y={1080 - 132}:w={bw + 4}:h=104',
            '-c:v', 'h264_videotoolbox', '-b:v', '25M', '-c:a', 'copy', clean])
    gc.fast_scan.local_source = lambda vid, p=clean: p
    c['start'] = 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('match')
    ap.add_argument('--png')
    ap.add_argument('--only')
    ap.add_argument('--kind', choices=['goal', 'moment'])
    ap.add_argument('--from-clip', action='store_true',
                    help='gol kaynağı YouTube yerine hazır yatay gol videosu '
                         '(köşedeki eski Lig Masası yazısı silinir)')
    ap.add_argument('--quiet-fail', action='store_true',
                    help='hiçbiri hazırlanamazsa Telegram gönderme, çıkış kodu 2')
    a = ap.parse_args()
    ids = json.loads(gc.psql(ITEMS.format(m=gc.q(a.match))) or '[]')
    if a.only:
        ids = [i for i in ids if i.startswith(a.only)]
    links = []
    for i in ids:
        c = clip_b.enrich(gc.psql, gc.q, i)
        if a.kind and c['kind'] != a.kind:
            continue
        c['style'] = 'b'
        label = 'GOL' if c['kind'] == 'goal' else clip_b.tr_upper(c.get('m_label'))
        name = f"{clip_b.minute_text(c)} {clip_b.who(c)} · {label}"
        if a.png:
            os.makedirs(a.png, exist_ok=True)
            with tempfile.TemporaryDirectory() as tmp:
                logos = {k: gc.fetch(c.get(f'{k}_logo'), os.path.join(tmp, f'{k}.png'))
                         for k in ('league', 'home', 'away')}
                logos['team'] = logos['away'] if c.get('side') == 'away' else logos['home']
                use = c.get('cut_moments') if c['kind'] == 'moment' else (c.get('cut_goals') and not c.get('og'))
                cut = gc.fetch(c.get('cutout'), os.path.join(tmp, 'cut.png')) \
                    if use and c.get('cutout') else None
                clip_b.story(c, os.path.join(a.png, f'{i[:8]}_story.png'), logos, cut,
                             float(c.get('zoom') or 1))
                clip_b.wide(c, os.path.join(a.png, f'{i[:8]}_base.png'),
                            os.path.join(a.png, f'{i[:8]}_full.png'), logos, cut)
            print('çizildi:', name)
            continue
        try:
            with tempfile.TemporaryDirectory() as tmp:
                if a.from_clip and c['kind'] == 'goal':
                    use_clip(c, i, tmp)
                try:
                    wide, story = gc.make(c, tmp)
                finally:
                    gc.fast_scan.local_source = _orig_local
                key = f"preview/{a.match}/{i}"
                wu = gc.upload(wide, f'{key}.mp4')
                su = gc.upload(story, f'{key}_story.mp4')
                mb = (os.path.getsize(wide) / 1e6, os.path.getsize(story) / 1e6)
                if os.environ.get('PREVIEW_KEEP'):
                    shutil.copy(story, os.path.join(os.environ['PREVIEW_KEEP'], f'{i[:8]}_story.mp4'))
                    shutil.copy(wide, os.path.join(os.environ['PREVIEW_KEEP'], f'{i[:8]}_wide.mp4'))
            send_admin_video(su, f"Önizleme (yalnız sen görüyorsun) · Dikey · {name}")
            send_admin_video(wu, f"Önizleme (yalnız sen görüyorsun) · Yatay · {name}")
            links.append(f"{name}\nDikey: {su}\nYatay: {wu}")
            gc.log('önizleme hazır:', name, f'({mb[0]:.1f} / {mb[1]:.1f} MB)')
        except Exception as e:
            gc.log('önizleme HATA:', name, str(e)[-300:])
            links.append(f"{name}: hazırlanamadı ({str(e)[-120:]})")
    ok = any('\nDikey: ' in x for x in links)
    if a.quiet_fail and not ok and not a.png:
        raise SystemExit(2)
    if links and not a.png:
        gc.notify_admins("🎬 B tasarımı önizlemesi (uygulamada değişiklik yok)\n\n" + "\n\n".join(links))


if __name__ == '__main__':
    main()
