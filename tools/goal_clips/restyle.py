#!/usr/bin/env python3
"""Hazır gol / önemli an MP4'lerini sezonun GÜNCEL tasarımıyla (clip_style,
dekupe, zoom) yeniden üretir ve kayıtları yeni dosyalara çevirir.

Kullanım: restyle.py (--season ID ... | --match ID ...) [--only ID] [--dry]
Yeni dosya adı tasarım + zaman ekiyle yazılır (eski adres önbellekte
kalmasın); eski dosya silinmez. Kaynak YouTube'dan iner (yayın işlenmiş
olmalı).
"""
import argparse
import json
import tempfile
import time

import goal_clips as gc

ITEMS = """
select coalesce(json_agg(x order by x.minute nulls last), '[]') from (
  select 'goal' as kind, h.id, h.minute, h.match_id from public.match_highlights h
    join public.matches m on m.id = h.match_id
   where {where} and h.kind = 'goal' and h.status = 'approved'
     and coalesce(h.story_url, '') <> '' and h.video_id !~ '^http'
  union all
  select 'moment', k.id, k.minute, k.match_id from public.key_moments k
    join public.matches m on m.id = k.match_id
   where {where} and k.status = 'approved' and coalesce(k.clip_url, '') <> ''
     and k.video_id !~ '^http') x
"""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--season', nargs='*', default=[])
    ap.add_argument('--match', nargs='*', default=[])
    ap.add_argument('--only', help='yalnız bu kimlikle başlayan gol / an')
    ap.add_argument('--dry', action='store_true')
    a = ap.parse_args()
    conds = []
    if a.season:
        conds.append('m.season_id in (' + ','.join(gc.q(s) for s in a.season) + ')')
    if a.match:
        conds.append('m.id in (' + ','.join(gc.q(s) for s in a.match) + ')')
    if not conds:
        raise SystemExit('--season ya da --match gerekli')
    items = json.loads(gc.psql(ITEMS.format(where='(' + ' or '.join(conds) + ')')) or '[]')
    done = fail = 0
    if a.only:
        items = [it for it in items if str(it['id']).startswith(a.only)]
    for it in items:
        c = gc.clip_b.enrich(gc.psql, gc.q, it['id'])
        if not c:
            continue
        if c.get('style') != 'b':
            c['plain'] = it['kind'] == 'moment'
        name = f"{gc.clip_b.minute_text(c)} {gc.clip_b.who(c)} ({it['kind']}, {c.get('style')})"
        if a.dry:
            print('hazırlanacak:', name)
            continue
        if done or fail:
            time.sleep(45)  # YouTube art arda indirmeyi bot sanmasın
        try:
            with tempfile.TemporaryDirectory() as tmp:
                zoom = 1.0 if it['kind'] == 'moment' else 1.18
                wide, story = gc.make(c, tmp, zoom=zoom)
                folder = 'moments' if it['kind'] == 'moment' else 'goals'
                key = f"{folder}/{c['match_id']}/{c['id']}_{c.get('style')}{int(time.time())}"
                wu = gc.upload(wide, f'{key}.mp4')
                su = gc.upload(story, f'{key}_story.mp4')
            table = 'key_moments' if it['kind'] == 'moment' else 'match_highlights'
            gc.psql(f"update public.{table} set clip_url = {gc.q(wu)}, story_url = {gc.q(su)} "
                    f"where id = {gc.q(c['id'])}")
            done += 1
            gc.log('yeniden hazır:', name)
        except Exception as e:
            fail += 1
            gc.log('yeniden HATA:', name, str(e)[-300:])
    print(f'tamam {done}, hata {fail}, toplam {len(items)}')


if __name__ == '__main__':
    main()
