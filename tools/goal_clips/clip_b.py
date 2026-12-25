"""B tasarımı (dikey) + Y2 (yatay) gol / önemli an katmanları.

Sezonda clip_style = 'b' ise goal_clips.make() bunları kullanır:
  dikey: üstte maç sonucu bandı (klasikle aynı), altta tür renginde çapraz
         bant, solda dekupe (ayar açık ve varsa; yoksa takım arması),
         dakika + oyuncu, asist, takım (golde yanında golle gelen skor);
         sponsor bandı. Dekupe maç görüntüsünün altında kalır, bandın
         üstüne biner; ikonlar 3D (icons3d/).
  yatay: iki katman. Taban (hep): sağ üstte skor, sağ altta Lig Masası.
         Tam (ilk ~6 sn, sonra söner): sol altta dekupe + etiket + oyuncu +
         asist. Golden önce kaybolur, gol anını kapatmaz.
Ayarlar sezonda: clip_cutout_goals, clip_cutout_moments, clip_story_zoom.
"""
import math
import os

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FONTS = os.path.join(ROOT, 'assets', 'fonts')
APP_LOGO = os.path.join(ROOT, 'assets', 'images', 'app_logo.png')
W, H = 1080, 1920
WW, WH = 1920, 1080
GOLD = (226, 184, 69, 255)
WHITE = (255, 255, 255, 255)
MUTED = (203, 213, 225, 255)
SLATE = (148, 163, 184, 255)
INK = (12, 18, 32, 255)
GREEN = (52, 211, 153, 255)
GOAL_COLOR = '#22C55E'
RED = (239, 68, 68, 255)   # kendi kalesine gol: kırmızı top + etiket
OG_LABEL = 'KENDİ KALESİNE'
WIDE_FULL_SEC = 6  # yatayda dekupe + bant bu kadar görünür, sonra söner
# 3D ikonlar (dikey bant): gol = hız izli top, önemli an türleri adıyla
# (glove, post, miss, redcard, penalty, star). Üretici: icons3d/make_icons.py (+ make_ball.py; gol topu = ball_b → goal.png)
ICONS3D = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'icons3d')
BALL = os.path.join(ICONS3D, 'goal.png')

# Önemli an / gol bilgisi (tek kayıt). {id} yerine tırnaklı kimlik gelir.
ENRICH = """
with x as (
  select 'goal'::text as kind, h.id, h.match_id, h.video_id, h.start_sec as start,
         h.minute, h.added_minute as added, h.team_id,
         coalesce(h.player_id, e.player_id) as pid, e.assist_player_id as aid,
         coalesce(e.is_own_goal, false) as og, null::text as mtype, h.match_event_id as eid
    from public.match_highlights h
    left join public.match_events e on e.id = h.match_event_id
   where h.id = {id}
  union all
  select 'moment', k.id, k.match_id, k.video_id, k.start_sec, k.minute, k.added_minute,
         k.team_id, k.player_id, null, false, k.moment_type, null
    from public.key_moments k where k.id = {id}
), ev as (
  select e.id, e.team_id, e.is_own_goal, e.minute,
         row_number() over (order by e.minute, coalesce(e.added_minute, 0), e.created_at) as n
    from public.match_events e
   where e.event_type = 'goal' and e.match_id = (select match_id from x limit 1)
)
select json_build_object(
  'kind', x.kind, 'id', x.id, 'og', x.og, 'match_id', x.match_id, 'video_id', x.video_id, 'start', x.start,
  'minute', x.minute, 'added', x.added, 'week', m.week, 'date', m.match_date, 'league_id', m.league_id,
  'league', l.name, 'league_logo', l.logo_url,
  'home', th.name, 'away', ta.name, 'home_logo', th.logo_url, 'away_logo', ta.logo_url,
  'home_color', th.first_color, 'away_color', ta.first_color,
  'fh', m.home_score, 'fa', m.away_score,
  'team', st.name, 'team_logo', st.logo_url,
  'side', case when x.team_id = m.away_team_id then 'away' else 'home' end,
  'scorer', nullif(trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), ''),
  'assist', case when not x.og then (select nullif(trim(pa.name || ' ' || pa.surname), '')
                                       from public.players pa where pa.id = x.aid) end,
  'cutout', (select c.cutout_url from public.player_photo_cutouts c
              where c.photo_url = p.photo_url limit 1),
  'rh', (select count(*) from ev where ev.n <= r.upto
           and ((ev.team_id = m.home_team_id) <> coalesce(ev.is_own_goal, false))),
  'ra', (select count(*) from ev where ev.n <= r.upto
           and ((ev.team_id = m.away_team_id) <> coalesce(ev.is_own_goal, false))),
  'm_label', coalesce(tt.t->>'display', tt.t->>'label', 'Önemli An'),
  'm_color', coalesce(tt.t->>'color', '#38BDF8'), 'm_icon', coalesce(tt.t->>'icon', 'star'),
  'band', l.clip_band, 'theme_primary', l.theme_primary, 'theme_secondary', l.theme_secondary,
  'style', s.clip_style, 'cut_goals', s.clip_cutout_goals,
  'cut_moments', s.clip_cutout_moments, 'zoom', s.clip_story_zoom)
from x
join public.matches m on m.id = x.match_id
join public.seasons s on s.id = m.season_id
join public.leagues l on l.id = m.league_id
join public.teams th on th.id = m.home_team_id
join public.teams ta on ta.id = m.away_team_id
left join public.teams st on st.id = x.team_id
left join public.players p on p.id = x.pid
left join lateral (
  select t from public.app_settings a, jsonb_array_elements(a.value) t
   where a.key = 'moment_types' and jsonb_typeof(a.value) = 'array'
     and t->>'key' = x.mtype limit 1) tt on true
cross join lateral (
  select case when x.kind = 'goal' then coalesce(
           (select ev.n from ev where ev.id = x.eid),
           (select max(ev.n) from ev where ev.minute <= coalesce(x.minute, 0)), 0)
         else coalesce((select max(ev.n) from ev where ev.minute <= coalesce(x.minute, 0)), 0)
         end as upto) r
"""


def enrich(psql, q, item_id):
    import json
    raw = psql(ENRICH.format(id=q(item_id)))
    return json.loads(raw) if raw else None


def font(name, size):
    return ImageFont.truetype(os.path.join(FONTS, name), size)


def XB(size):
    return font('BarlowCondensed-ExtraBold.ttf', size)


def XBI(size):
    return font('BarlowCondensed-ExtraBoldItalic.ttf', size)


def tr_upper(t):
    return (t or '').replace('i', 'İ').replace('ı', 'I').upper()


def short(n):
    return (n or '').replace(' Masterler', '').replace(' Masterlar', '').strip()


def rgba(h, a=255, default='#1F2937'):
    h = (h or default).strip().lstrip('#')
    try:
        return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)) + (a,)
    except ValueError:
        return rgba(default, a)


def ink_on(col):
    r, g, b = col[:3]
    return INK if (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255 > 0.55 else WHITE


def paste_logo(im, path, cx, cy, size, alpha=1.0, shadow=False, bottom=False):
    """Logo / dekupe: size kutusuna sığdırır; bottom=True ise alt kenarı cy."""
    if not path:
        return None
    lg = Image.open(path).convert('RGBA')
    if isinstance(size, tuple):
        lg.thumbnail(size, Image.LANCZOS)
        ref = max(size)
    else:
        lg.thumbnail((size, size), Image.LANCZOS)
        ref = size
    if alpha < 1:
        lg.putalpha(lg.getchannel('A').point(lambda v: int(v * alpha)))
    x = int(cx - lg.width / 2)
    y = int(cy - lg.height) if bottom else int(cy - lg.height / 2)
    if shadow:
        sh = Image.new('RGBA', lg.size, (0, 0, 0, 0))
        sh.putalpha(lg.getchannel('A').point(lambda v: int(v * 0.65)))
        sh = sh.filter(ImageFilter.GaussianBlur(ref * 0.05))
        im.alpha_composite(sh, (x, y + int(ref * 0.04)))
    im.alpha_composite(lg, (x, y))
    return lg.size


def icon(name, color, size):
    """Tür ikonu (24'lük ızgarada çizilip küçültülür)."""
    S = size * 4
    k = S / 24
    im = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    lw = max(2, int(2.3 * k))

    def P(*pts):
        return [(x * k, y * k) for x, y in pts]

    def circ(cx, cy, r, fill=None, outline=None, width=0):
        d.ellipse((k * (cx - r), k * (cy - r), k * (cx + r), k * (cy + r)),
                  fill=fill, outline=outline, width=width)

    if name == 'goal':
        circ(12, 12, 10.2, fill=WHITE, outline=INK, width=int(1.6 * k))
        pent = [(12 + 3.4 * math.cos(math.radians(-90 + 72 * i)),
                 12 + 3.4 * math.sin(math.radians(-90 + 72 * i))) for i in range(5)]
        d.polygon(P(*pent), fill=INK)
        for x, y in pent:
            ex, ey = 12 + (x - 12) * 2.6, 12 + (y - 12) * 2.6
            d.line(P((x, y), (ex, ey)), fill=INK, width=int(1.4 * k))
    elif name == 'glove':
        d.rounded_rectangle(P((5, 9.5), (17.6, 21.6)), radius=3.2 * k, fill=color)
        for x0, y0 in ((5, 6.2), (7.75, 3.4), (10.5, 2.4), (13.25, 3.6)):
            d.rounded_rectangle(P((x0, y0), (x0 + 2.55, 13)), radius=1.27 * k, fill=color)
        d.polygon(P((15.8, 13.6), (18.9, 8.6), (20.6, 9.7), (18.2, 15.2)), fill=color)
    elif name == 'post':
        d.line(P((3, 21), (3, 5), (21, 5), (21, 21)), fill=color, width=lw, joint='curve')
        circ(18.6, 9.6, 2.7, fill=color)
        d.line(P((14.2, 7.4), (12.6, 6.4)), fill=color, width=lw)
        d.line(P((14.1, 11.7), (12.3, 12.3)), fill=color, width=lw)
    elif name == 'miss':
        d.line(P((2.5, 21), (2.5, 9), (15.5, 9), (15.5, 21)), fill=color, width=lw, joint='curve')
        circ(20.2, 5, 2.5, fill=color)
        for i in range(7):
            t = i / 7
            x = (1 - t) ** 2 * 9 + 2 * (1 - t) * t * 12 + t * t * 18.2
            y = (1 - t) ** 2 * 17 + 2 * (1 - t) * t * 10 + t * t * 6.3
            circ(x, y, 0.75, fill=color)
    elif name == 'redcard':
        card = Image.new('RGBA', (S, S), (0, 0, 0, 0))
        ImageDraw.Draw(card).rounded_rectangle(P((7, 2.8), (17.5, 19.5)), radius=1.8 * k, fill=color)
        im = card.rotate(-12, resample=Image.BICUBIC, center=(12.25 * k, 11 * k))
    elif name == 'penalty':
        d.line(P((3, 12), (3, 4), (21, 4), (21, 12)), fill=color, width=lw, joint='curve')
        d.line(P((9.2, 6.4), (12.2, 9.4)), fill=color, width=lw)
        d.line(P((12.2, 6.4), (9.2, 9.4)), fill=color, width=lw)
        circ(12, 18, 3.1, fill=color)
    else:  # yıldız
        pts = []
        for i in range(10):
            r = 10 if i % 2 == 0 else 4.2
            a = math.radians(-90 + 36 * i)
            pts.append((12 + r * math.cos(a), 12 + r * math.sin(a)))
        d.polygon(P(*pts), fill=color)
    return im.resize((size, size), Image.LANCZOS)


def ball_image(og=False):
    """Gol topu (3D); kendi kalesine golde beyaz yüzeyler kırmızı."""
    im = Image.open(BALL).convert('RGBA')
    if not og:
        return im
    r, g, b, a = im.split()
    tint = Image.merge('RGB', (r, g, b))
    tint = ImageChops.multiply(tint, Image.new('RGB', im.size, RED[:3]))
    out = tint.convert('RGBA')
    out.putalpha(a)
    return out


def _og_tag(d, x, y, size, height):
    """Kırmızı 'KENDİ KALESİNE' etiketi; genişliğini döndürür."""
    tf = XB(size)
    tw = d.textlength(OG_LABEL, font=tf)
    d.rounded_rectangle((x, y, x + tw + 28, y + height), 9, fill=RED)
    asc, desc = tf.getmetrics()
    d.text((x + 14, y + (height - (asc + desc)) // 2 + 1), OG_LABEL, font=tf, fill=WHITE)
    return tw + 28


def kind_info(c):
    """(etiket, renk, ikon) — gol ya da önemli an türü."""
    if c.get('kind') == 'moment':
        return tr_upper(c.get('m_label') or 'Önemli An'), rgba(c.get('m_color'), 255, '#38BDF8'), \
            c.get('m_icon') or 'star'
    return 'GOL!', rgba(GOAL_COLOR), 'goal'


def minute_text(c):
    if c.get('minute') is None:
        return ''
    return f"{c['minute']}+{c['added']}'" if c.get('added') else f"{c['minute']}'"


def who(c):
    return c.get('scorer') or short(c.get('team'))


def no_person(c):
    """Kişisi bulunamayan önemli an: bantta yalnız dakika + ÖNEMLİ AN."""
    return c.get('kind') == 'moment' and not c.get('scorer')


def fit_font(d, text, maker, size, maxw, minsize):
    while size > minsize and d.textlength(text, font=maker(size)) > maxw:
        size -= 2
    return maker(size)


def video_box(zoom):
    """Dikeyde maç görüntüsünün üst / alt kenarı (ffmpeg ile aynı hesap)."""
    w = round(1080 * zoom / 2) * 2
    vh = round(w * 9 / 16 / 2) * 2
    top = 530 + (740 - vh) // 2
    return top, top + vh


def _story_top(im, d, c, logos):
    """Klasikle aynı üst bölüm: turnuva + maç sonucu bandı."""
    def ctext(y, t, fo, fill, cx=W / 2):
        w = d.textlength(t, font=fo)
        d.text((cx - w / 2, y), t, font=fo, fill=fill)

    shade = Image.linear_gradient('L').resize((W, 548)).transpose(Image.FLIP_TOP_BOTTOM)
    dark = Image.new('RGBA', (W, 548), (0, 0, 0, 255))
    dark.putalpha(shade.point(lambda v: int(v * 0.45)))
    im.alpha_composite(dark, (0, 0))
    paste_logo(im, logos.get('league'), W / 2, 90, 110, shadow=True)
    ctext(152, tr_upper(c['league']), XB(34), GOLD)
    y0, y1 = 210, 520
    bh = y1 - y0
    band = Image.new('RGBA', (W, bh), (0, 0, 0, 0))
    bd = ImageDraw.Draw(band)
    bd.polygon([(0, 0), (W / 2 + 60, 0), (W / 2 - 60, bh), (0, bh)], fill=rgba(c.get('home_color'), 235))
    bd.polygon([(W / 2 + 60, 0), (W, 0), (W, bh), (W / 2 - 60, bh)],
               fill=rgba(c.get('away_color'), 235, '#334155'))
    sh = Image.new('RGBA', (W, bh), (0, 0, 0, 255))
    sh.putalpha(Image.linear_gradient('L').resize((W, bh)).point(lambda v: int(v * 0.55)))
    band.alpha_composite(sh)
    im.alpha_composite(band, (0, y0))
    d.line([(W / 2 + 60, y0), (W / 2 - 60, y1)], fill=(255, 255, 255, 120), width=4)
    paste_logo(im, logos.get('home'), 200, y0 + 125, 170, shadow=True)
    paste_logo(im, logos.get('away'), W - 200, y0 + 125, 170, shadow=True)
    for name, cx in ((tr_upper(short(c['home'])), 200), (tr_upper(short(c['away'])), W - 200)):
        fo = fit_font(d, name, XB, 36, 330, 22)
        w = d.textlength(name, font=fo)
        d.text((cx - w / 2 + 2, y0 + 227), name, font=fo, fill=(0, 0, 0, 150))
        d.text((cx - w / 2, y0 + 225), name, font=fo, fill=WHITE)
    bx0, bx1, by0, by1 = W / 2 - 125, W / 2 + 125, y0 + 70, y0 + 230
    d.rounded_rectangle((bx0, by0, bx1, by1), 26, fill=(255, 255, 255, 250))
    d.rounded_rectangle((bx0, by0 - 34, bx1, by0 + 6), 14, fill=GOLD)
    lab, lf = 'MAÇ SONUCU', XB(28)
    lw = sum(d.textlength(ch, font=lf) for ch in lab) + 2 * (len(lab) - 1)
    x = W / 2 - lw / 2
    for ch in lab:
        d.text((x, by0 - 30), ch, font=lf, fill=INK)
        x += d.textlength(ch, font=lf) + 2
    ctext(by0 + 14, f"{c['fh']}-{c['fa']}", XB(120), INK)


def _lum(v):
    v = v / 255
    return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4


def _clear(px):
    return sum(1 for p in px if p[3] < 32) / max(1, len(px))


def light_logo(lg):
    """Beyaz zeminde kaybolan logo mu (2026-12-24: beyaz yazılı Kormetal
    beyaz bantta görünmüyordu): saydam zeminli ve görünen piksellerinin en az
    dörtte biri beyaza yakın. Kendi zemini olan (saydamsız) logo hep olduğu gibi."""
    im = lg.convert('RGBA')
    im.thumbnail((256, 256))
    px = list(im.getdata())
    if not px:
        return False
    op = [p for p in px if p[3] >= 128]
    if _clear(px) < 0.10 or not op:
        return False
    light = sum(1 for r, g, b, _ in op
                if 0.2126 * _lum(r) + 0.7152 * _lum(g) + 0.0722 * _lum(b) > 0.7)
    return light / len(op) >= 0.25


def sponsor_logo(pth, dark=False, box=(420, 104)):
    """Beyaz sponsor bandı için logo (box içine sığar); açık renkli logo ya da
    uygulamada "Koyu Zemin" seçilmiş logo (sponsors.logo_dark_bg = dark) koyu
    yuvarlak rozetin içine alınır. Zaten kendi zemini olan logo yeniden
    kutulanmaz."""
    lg = Image.open(pth).convert('RGBA')
    if dark:
        t = lg.copy()
        t.thumbnail((256, 256))
        dark = _clear(list(t.getdata())) >= 0.10
    if not (dark or light_logo(lg)):
        lg.thumbnail(box, Image.LANCZOS)
        return lg
    px, py = 18, 10
    lg.thumbnail((box[0] - 2 * px, box[1] - 2 * py), Image.LANCZOS)
    out = Image.new('RGBA', (lg.width + 2 * px, lg.height + 2 * py), (0, 0, 0, 0))
    ImageDraw.Draw(out).rounded_rectangle((0, 0, out.width - 1, out.height - 1), 14,
                                          fill=(17, 17, 20, 255))
    out.alpha_composite(lg, (px, py))
    return out


def _sponsor(im, d, c):
    sp = c.get('sponsor_logos') or {}
    allsp = sp.get('main', []) + sp.get('sub', [])
    if not allsp:
        return
    pth, nm = allsp[int(c.get('sponsor_rank') or 0) % len(allsp)]
    x0, x1, y0, y1 = 40, W - 40, 1664, 1868
    d.rounded_rectangle((x0, y0, x1, y1), 28, fill=(255, 255, 255, 255))
    lg = sponsor_logo(pth, pth in (c.get('sponsor_dark') or ()))
    im.alpha_composite(lg, (int(W / 2 - lg.width / 2), y0 + 14 + (104 - lg.height) // 2))
    fo = fit_font(d, nm, XB, 50, x1 - x0 - 60, 28)
    d.text((W / 2 - d.textlength(nm, font=fo) / 2, y0 + 14 + 104 + 4), nm, font=fo, fill=INK)


def _watermark(im, d, bottom, cx=W / 2):
    fw = XB(46)
    tt = 'LİG MASASI'
    tw = d.textlength(tt, font=fw)
    gx = cx - (78 + 14 + tw) / 2
    cy = bottom - 20 - 39
    paste_logo(im, APP_LOGO, gx + 39, cy, 78, alpha=0.92)
    d.text((gx + 92 + 2, cy - 26 + 2), tt, font=fw, fill=(0, 0, 0, 150))
    d.text((gx + 92, cy - 26), tt, font=fw, fill=(255, 255, 255, 235))


def _tag_row(label, col, icon_name, height, size, pad=(24, 30), img=None):
    """Renkli etiket şeridi (ikon + yazı) ayrı katman olarak; img verilirse
    ikon yerine o resim (ör. kırmızı top)."""
    fg = ink_on(col)
    fo = XBI(size)
    tmp = ImageDraw.Draw(Image.new('RGBA', (1, 1)))
    tw = tmp.textlength(label, font=fo)
    isz = int(size * 0.82)
    w = int(pad[0] + isz + 16 + tw + pad[1])
    lay = Image.new('RGBA', (w, height), (0, 0, 0, 0))
    ld = ImageDraw.Draw(lay)
    ld.rectangle((0, 0, w, height), fill=col)
    if img is not None:
        bi = img.resize((round(img.width * isz / img.height), isz), Image.LANCZOS)
        bi = bi.crop((bi.width - isz, 0, bi.width, isz)) if bi.width > isz else bi
        lay.alpha_composite(bi, (pad[0], (height - isz) // 2))
    else:
        lay.alpha_composite(icon(icon_name, fg, isz), (pad[0], (height - isz) // 2))
    asc, desc = fo.getmetrics()
    ld.text((pad[0] + isz + 16, (height - (asc + desc)) // 2 + 2), label, font=fo, fill=fg)
    return lay


def _face(im, cut, team_logo, col, box, circle_center, circle_r, crest_size):
    """Dekupe (alt kenarı kutunun altına oturur) ya da çember içinde arma."""
    x0, y0, x1, y1 = box
    if cut:
        # Boş kenarlar kırpılır, kutuya sığana dek büyütülür (küçük kaynak da
        # kutuyu doldurur).
        src = Image.open(cut).convert('RGBA')
        bb = src.getchannel('A').point(lambda v: 255 if v > 24 else 0).getbbox()
        if bb:
            src = src.crop(bb)
        k = min((x1 - x0) / src.width, (y1 - y0) / src.height)
        fit = cut + '.fit.png'
        src.resize((max(1, round(src.width * k)), max(1, round(src.height * k))),
                   Image.LANCZOS).save(fit)
        paste_logo(im, fit, (x0 + x1) / 2, y1, (x1 - x0, y1 - y0), shadow=True, bottom=True)
        return
    cx, cy = circle_center
    lay = Image.new('RGBA', im.size, (0, 0, 0, 0))
    ld = ImageDraw.Draw(lay)
    ld.ellipse((cx - circle_r, cy - circle_r, cx + circle_r, cy + circle_r),
               fill=(11, 18, 32, 170), outline=col, width=4)
    im.alpha_composite(lay)
    paste_logo(im, team_logo, cx, cy, crest_size, shadow=True)


def story(c, out, logos, cut, zoom=1.0):
    """Dikey (9:16) B katmanı; turnuva bant seçtiyse clip_bands."""
    if c.get('band'):
        import clip_bands
        if c['band'] in clip_bands.BANDS:
            return clip_bands.story(c, out, logos, cut, zoom)
    im = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    _story_top(im, d, c, logos)
    vtop, vbot = video_box(zoom)
    label, col, icn = kind_info(c)
    fg = ink_on(col)

    # Çapraz bant (görüntünün altında); yazı bandın içinde, sola dekupe alanı.
    lay = Image.new('RGBA', (1200, 300), (0, 0, 0, 0))
    ld = ImageDraw.Draw(lay)
    ld.rectangle((0, 91, 1200, 209), fill=col)
    goal = c.get('kind') != 'moment'
    lx = 470
    p3d = BALL if goal else os.path.join(ICONS3D, f'{icn}.png')
    if p3d and os.path.exists(p3d):
        bi = ball_image(c.get('og')) if goal else Image.open(p3d).convert('RGBA')
        bh = 100
        bi = bi.resize((round(bi.width * bh / bi.height), bh), Image.LANCZOS)
        lay.alpha_composite(bi, (lx + 96 - bi.width, 150 - bh // 2))
        tx = lx + 96 + 16
    else:
        isz = 70
        lay.alpha_composite(icon(icn, fg, isz), (lx, 150 - isz // 2))
        tx = lx + isz + 18
    fo = fit_font(ld, label, XBI, 92, 1200 - tx - 120, 60)
    asc, desc = fo.getmetrics()
    ld.text((tx, 150 - (asc + desc) // 2 + 4), label, font=fo, fill=fg)
    sh = Image.new('RGBA', lay.size, (0, 0, 0, 0))
    sh.putalpha(lay.getchannel('A').point(lambda v: int(v * 0.45)))
    sh = sh.filter(ImageFilter.GaussianBlur(12))
    sh = sh.rotate(2.5, resample=Image.BICUBIC)
    lay = lay.rotate(2.5, resample=Image.BICUBIC)
    by = max(1292, vbot + 26)
    im.alpha_composite(sh, (-60, by - 91 + 8))
    im.alpha_composite(lay, (-60, by - 91))

    # Dekupe / arma: görüntünün altından başlar, üstüne taşmaz.
    # Sponsor bandı varsa (y 1664) dekupe onun üstünde biter.
    sp = c.get('sponsor_logos') or {}
    fbot = 1650 if (sp.get('main') or sp.get('sub')) else 1684
    if no_person(c):
        # Kişisiz önemli an (2026-12-24, kullanıcı B'yi seçti): arma ve ad
        # yok; bantta ÖNEMLİ AN, altında büyük dakika.
        mt = minute_text(c)
        if mt:
            mf = XB(120)
            d.text((64 + 3, 1430 + 3), mt, font=mf, fill=(0, 0, 0, 140))
            d.text((64, 1430), mt, font=mf, fill=col)
            d.text((64 + d.textlength(mt, font=mf) + 22, 1430 + 74), 'DAKİKA', font=XB(36), fill=MUTED)
        _sponsor(im, d, c)
        _watermark(im, d, vbot)
        im.save(out)
        return
    _face(im, cut, logos.get('team'), col, (24, max(1262, vbot + 40), 384, fbot), (204, 1490), 140, 180)

    # Dakika + oyuncu, asist, takım
    x = 414
    mt = minute_text(c)
    mf = XB(68)
    mw = d.textlength(mt, font=mf) + (18 if mt else 0)
    name = tr_upper(who(c))
    nf = fit_font(d, name, XB, 64, W - 40 - x - mw, 40)
    y = 1452
    if mt:
        d.text((x, y), mt, font=mf, fill=col)
    d.text((x + mw + 2, y + 6), name, font=nf, fill=(0, 0, 0, 140))
    d.text((x + mw, y + 4), name, font=nf, fill=WHITE)
    y = 1542
    if goal and c.get('og'):
        _og_tag(d, x, y + 2, 32, 46)
        y += 58
    elif c.get('assist'):
        tf, af = XB(28), XB(38)
        tag = 'ASİST'
        tw = d.textlength(tag, font=tf)
        d.rounded_rectangle((x, y + 4, x + tw + 26, y + 42), 9, outline=GREEN, width=3)
        d.text((x + 13, y + 6), tag, font=tf, fill=GREEN)
        an = tr_upper(c['assist'])
        af = fit_font(d, an, XB, 38, W - 40 - x - tw - 44, 26)
        d.text((x + tw + 44, y), an, font=af, fill=MUTED)
        y += 58
    if c.get('team'):
        paste_logo(im, logos.get('team'), x + 22, y + 24, 44)
        tf = font('Barlow-SemiBold.ttf', 32)
        tn = short(c['team'])
        goal = c.get('kind') != 'moment' and c.get('rh') is not None
        # Golde takım adının yanında golle gelen skor (golü atan taraf altın).
        sf = XB(44)
        hs, as_ = str(c.get('rh', '')), str(c.get('ra', ''))
        wh, wd, wa = (d.textlength(t, font=sf) for t in (hs, '-', as_))
        pw = (12 + 40 + 10 + wh + 8 + wd + 8 + wa + 10 + 40 + 12) if goal else 0
        room = W - 40 - x - 58 - (pw + 22 if goal else 0)
        while d.textlength(tn, font=tf) > room and len(tn) > 4:
            tn = tn[:-2].rstrip() + '…'
        d.text((x + 58, y + 4), tn, font=tf, fill=SLATE)
        if goal:
            px0 = x + 58 + d.textlength(tn, font=tf) + 22
            py0 = y - 4
            d.rounded_rectangle((px0, py0, px0 + pw, py0 + 56), 28, fill=(11, 18, 32, 230),
                                outline=(226, 184, 69, 170), width=2)
            paste_logo(im, logos.get('home'), px0 + 12 + 20, py0 + 28, 40)
            paste_logo(im, logos.get('away'), px0 + pw - 12 - 20, py0 + 28, 40)
            xx = px0 + 12 + 40 + 10
            ty = py0 + 28 - sum(sf.getmetrics()) // 2 + 2
            d.text((xx, ty), hs, font=sf, fill=GOLD if c.get('side') == 'home' else WHITE)
            xx += wh + 8
            d.text((xx, ty), '-', font=sf, fill=SLATE)
            xx += wd + 8
            d.text((xx, ty), as_, font=sf, fill=GOLD if c.get('side') == 'away' else WHITE)

    _sponsor(im, d, c)
    _watermark(im, d, vbot)
    im.save(out)


def _score_pill(im, d, c, logos, right, top):
    sf = XB(54)
    hs, as_ = str(c.get('rh', '')), str(c.get('ra', ''))
    dash = ' - '
    wh, wd, wa = (d.textlength(t, font=sf) for t in (hs, dash, as_))
    w = 20 + 54 + 16 + wh + wd + wa + 16 + 54 + 20
    x0 = right - w
    d.rounded_rectangle((x0, top, right, top + 84), 42, fill=(11, 18, 32, 215),
                        outline=(226, 184, 69, 140), width=2)
    paste_logo(im, logos.get('home'), x0 + 20 + 27, top + 42, 54)
    paste_logo(im, logos.get('away'), right - 20 - 27, top + 42, 54)
    goal = c.get('kind') != 'moment'
    x = x0 + 20 + 54 + 16
    ty = top + 8
    d.text((x, ty), hs, font=sf, fill=GOLD if goal and c.get('side') == 'home' else WHITE)
    d.text((x + wh, ty), dash, font=sf, fill=SLATE)
    d.text((x + wh + wd, ty), as_, font=sf, fill=GOLD if goal and c.get('side') == 'away' else WHITE)


def wide(c, base_out, full_out, logos, cut):
    """Yatay (16:9) Y2: taban katman (hep) + tam katman (ilk saniyeler)."""
    if c.get('band'):
        import clip_bands
        if c['band'] in clip_bands.BANDS:
            return clip_bands.wide(c, base_out, full_out, logos, cut)
    # Taban: skor (sağ üst) + Lig Masası (sağ alt, klasikle aynı yer).
    base = Image.new('RGBA', (WW, WH), (0, 0, 0, 0))
    bd = ImageDraw.Draw(base)
    _score_pill(base, bd, c, logos, WW - 30, 40)
    fy = XB(44)
    tw = bd.textlength('LİG MASASI', font=fy)
    bw = int(76 + 14 + tw + 28)
    x0, y0 = WW - bw - 30, WH - 130
    base.alpha_composite(Image.new('RGBA', (bw, 100), (11, 18, 32, 150)), (x0, y0))
    paste_logo(base, APP_LOGO, x0 + 14 + 38, y0 + 50, 76)
    bd.text((x0 + 14 + 76 + 14, y0 + 22), 'LİG MASASI', font=fy, fill=WHITE)
    base.save(base_out)

    # Tam: sol alt koyu geçiş, dekupe, etiket, oyuncu, asist.
    im = Image.new('RGBA', (WW, WH), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    gh = Image.linear_gradient('L').rotate(-90).resize((1150, 380))  # soldan sağa söner
    gv = Image.linear_gradient('L').resize((1150, 380)).point(lambda v: min(255, int(v * 2.2)))
    g = ImageChops.multiply(gh, gv).point(lambda v: int(v * 0.78))
    dark = Image.new('RGBA', (1150, 380), (11, 18, 32, 255))
    dark.putalpha(g)
    im.alpha_composite(dark, (0, WH - 380))
    # Sol üstte turnuva yazılmaz: yayıncıların skor tabelası çoğunlukla orada.
    label, col, icn = kind_info(c)
    if not no_person(c):
        _face(im, cut, logos.get('team'), col, (30, 730, 320, 1060), (175, 912), 118, 150)
    og = c.get('kind') != 'moment' and bool(c.get('og'))
    has_assist = bool(c.get('assist')) and not og
    x = 60 if no_person(c) else 350
    ty = 812 if has_assist or og else 846
    tag = _tag_row(label, col, icn, 96, 56, img=ball_image(True) if og else None)
    # eğik etiket (sola yatık paralelkenar)
    off = int(96 * math.tan(math.radians(8)))
    sk = Image.new('RGBA', (tag.width + off, tag.height), (0, 0, 0, 0))
    sk.alpha_composite(tag, (off, 0))
    sk = sk.transform(sk.size, Image.AFFINE, (1, math.tan(math.radians(8)), -off, 0, 1, 0),
                      resample=Image.BICUBIC)
    shd = Image.new('RGBA', sk.size, (0, 0, 0, 0))
    shd.putalpha(sk.getchannel('A').point(lambda v: int(v * 0.45)))
    im.alpha_composite(shd.filter(ImageFilter.GaussianBlur(10)), (x, ty + 8))
    im.alpha_composite(sk, (x, ty))

    mt = minute_text(c)
    mf = XB(66)
    mw = d.textlength(mt, font=mf) + (18 if mt else 0)
    name = tr_upper(who(c))
    nf = fit_font(d, name, XB, 66, WW - 420 - x - mw, 40)
    ny = ty + 110
    for dx, dy, fill in ((3, 3, (0, 0, 0, 160)), (0, 0, None)):
        if mt:
            d.text((x + dx, ny + dy), mt, font=mf, fill=fill or col)
        d.text((x + mw + dx, ny + dy), name, font=nf, fill=fill or WHITE)
    if has_assist:
        ay = ny + 86
        tf = XB(26)
        tw = d.textlength('ASİST', font=tf)
        d.rounded_rectangle((x, ay + 4, x + tw + 24, ay + 40), 8, fill=(11, 18, 32, 150), outline=GREEN, width=3)
        d.text((x + 12, ay + 6), 'ASİST', font=tf, fill=GREEN)
        an = tr_upper(c['assist'])
        af = XB(36)
        d.text((x + tw + 40 + 2, ay + 2), an, font=af, fill=(0, 0, 0, 160))
        d.text((x + tw + 40, ay), an, font=af, fill=(226, 232, 240, 255))
    elif og:
        _og_tag(d, x, ny + 90, 30, 44)
    im.save(full_out)
