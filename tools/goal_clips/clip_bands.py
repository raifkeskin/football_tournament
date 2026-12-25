"""Turnuva temalı gol / önemli an bantları (leagues.clip_band).

B tasarımı sezonlarında turnuva bir bant seçtiyse clip_b.story / clip_b.wide
buraya yönlenir:
  serit     — Şerit: B düzeni; çapraz bant turnuvanın ana renginde, kenarda
              ikinci renk şerit, uçta turnuva logosu.
  tabela    — Yayın Tabelası: üst bölüm ana renkte; altta TV alt yazısı
              gibi kart (başlıkta turnuva + tür kapsülü, solda dakika
              bloğu, sağda oyuncu / asist / takım + skor).
  devdakika — Dev Dakika: ana renge dönen alt bölüm, dev dakika, damga.
Renk kuralı: zemin turnuvanın ana rengi (theme_primary); gol, dakika, asist
ikinci rengi (theme_secondary); önemli an türün kendi rengi.
Yatayda taban katman (skor + Lig Masası) hep, tam katman ilk saniyelerde.
"""
import math
import os

from PIL import Image, ImageChops, ImageDraw, ImageFilter

import clip_b as B

BANDS = ('serit', 'tabela', 'devdakika')
W, H, WW, WH = B.W, B.H, B.WW, B.WH
XB, XBI, tr, short = B.XB, B.XBI, B.tr_upper, B.short
WHITE, INK, SLATE, MUTED = B.WHITE, B.INK, B.SLATE, B.MUTED
LIGHT = (226, 232, 240, 255)
SPONSOR_TOP = 1664   # clip_b._sponsor bandının üst kenarı


def _mix(c1, c2, t):
    return tuple(int(c1[i] * (1 - t) + c2[i] * t) for i in range(3)) + (255,)


class Theme:
    def __init__(self, c):
        self.P = B.rgba(c.get('theme_primary'), 255, '#13223F')
        self.S = B.rgba(c.get('theme_secondary') if c.get('theme_primary') else None, 255, '#E2B845')
        self.P_dark = _mix(self.P, (0, 0, 0), 0.45)
        self.on_P = B.ink_on(self.P)
        self.on_S = B.ink_on(self.S)


def _kind(c, T):
    """(etiket, renk, ikon): gol = turnuva ikinci rengi, an = türün rengi."""
    if c.get('kind') == 'moment':
        return tr(c.get('m_label') or 'Önemli An'), B.rgba(c.get('m_color'), 255, '#38BDF8'), \
            c.get('m_icon') or 'star'
    return 'GOL!', T.S, 'goal'


def _is_goal(c):
    return c.get('kind') != 'moment'


def _og(c):
    return _is_goal(c) and bool(c.get('og'))


def _icon(c, h, kc, flat=False):
    """Golde 3D top (kendi kalesine: kırmızı); anda 3D ikon ya da düz ikon."""
    if _is_goal(c):
        bi = B.ball_image(_og(c))
    else:
        p = os.path.join(B.ICONS3D, f"{c.get('m_icon') or 'star'}.png")
        if flat or not os.path.exists(p):
            return B.icon(c.get('m_icon') or 'star', B.ink_on(kc) if flat else kc, h)
        bi = Image.open(p).convert('RGBA')
    return bi.resize((round(bi.width * h / bi.height), h), Image.LANCZOS)


def _text(d, xy, t, fo, fill, shadow=True):
    if shadow:
        d.text((xy[0] + 3, xy[1] + 3), t, font=fo, fill=(0, 0, 0, 150))
    d.text(xy, t, font=fo, fill=fill)


def _ellipsize(d, t, fo, maxw):
    while d.textlength(t, font=fo) > maxw and len(t) > 4:
        t = t[:-2].rstrip() + '…'
    return t


def _score_chip(im, d, c, logos, x0, y0, h, hl):
    """Golle gelen skor; golü atan taraf vurgu renginde. Genişliği döner."""
    sf = XB(int(h * 0.78))
    hs, as_ = str(c.get('rh', '')), str(c.get('ra', ''))
    wh, wd, wa = (d.textlength(t, font=sf) for t in (hs, '-', as_))
    lg = int(h * 0.7)
    pw = 12 + lg + 10 + wh + 8 + wd + 8 + wa + 10 + lg + 12
    d.rounded_rectangle((x0, y0, x0 + pw, y0 + h), h // 2, fill=(11, 18, 32, 230),
                        outline=hl[:3] + (190,), width=2)
    B.paste_logo(im, logos.get('home'), x0 + 12 + lg / 2, y0 + h / 2, lg)
    B.paste_logo(im, logos.get('away'), x0 + pw - 12 - lg / 2, y0 + h / 2, lg)
    ty = y0 + h / 2 - sum(sf.getmetrics()) / 2 + 2
    xx = x0 + 12 + lg + 10
    d.text((xx, ty), hs, font=sf, fill=hl if c.get('side') == 'home' else WHITE)
    d.text((xx + wh + 8, ty), '-', font=sf, fill=SLATE)
    d.text((xx + wh + 8 + wd + 8, ty), as_, font=sf, fill=hl if c.get('side') == 'away' else WHITE)
    return pw


def _assist_or_og(d, c, x, y, hl, tag_size=28, name_size=38, filled=False, maxw=None):
    """Asist satırı ya da KENDİ KALESİNE etiketi; satır çizildiyse True."""
    if _og(c):
        B._og_tag(d, x, y + 2, tag_size + 2, tag_size + 16)
        return True
    if not c.get('assist'):
        return False
    tf = XB(tag_size)
    tw = d.textlength('ASİST', font=tf)
    th = tag_size + 12
    if filled:
        d.rounded_rectangle((x, y + 4, x + tw + 26, y + 4 + th), 9, fill=hl)
        d.text((x + 13, y + 6), 'ASİST', font=tf, fill=B.ink_on(hl))
    else:
        d.rounded_rectangle((x, y + 4, x + tw + 26, y + 4 + th), 9, outline=hl, width=3)
        d.text((x + 13, y + 6), 'ASİST', font=tf, fill=hl)
    af = XB(name_size)
    an = tr(c['assist'])
    if maxw:
        af = B.fit_font(d, an, XB, name_size, maxw - tw - 44, 24)
    _text(d, (x + tw + 44, y), an, af, LIGHT if filled else MUTED, shadow=filled)
    return True


def _team_row(im, d, c, logos, x, y, hl, maxw, size=32, logo=44, chip=56):
    """Takım arması + adı (+ golde skor)."""
    if not c.get('team'):
        return
    B.paste_logo(im, logos.get('team'), x + logo / 2, y + logo / 2 + 2, logo)
    tf = B.font('Barlow-SemiBold.ttf', size)
    tn = short(c['team'])
    goal = _is_goal(c) and c.get('rh') is not None
    room = maxw - logo - 14 - (int(chip * 4.6) + 22 if goal else 0)
    if room < 150:
        tn = ''   # dar alanda yalnız arma (+ skor)
    else:
        tn = _ellipsize(d, tn, tf, room)
        d.text((x + logo + 14, y + 4), tn, font=tf, fill=SLATE)
    if goal:
        _score_chip(im, d, c, logos, x + logo + 14 + (d.textlength(tn, font=tf) + 22 if tn else 0),
                    y - (chip - logo) // 2 - 2, chip, hl)


def _has_sponsor(c):
    sp = c.get('sponsor_logos') or {}
    return bool(sp.get('main') or sp.get('sub'))


def _story_bottom(c):
    """Dikeyde alt içeriğin inebileceği son y (sponsor bandının üstü)."""
    return SPONSOR_TOP - 18 if _has_sponsor(c) else H - 40


# --------------------------------------------------------- üst bölüm
def _top_teams(im, c, logos, T):
    """B'nin üst bandı (takım renkleri); altın yerine turnuva ikinci rengi."""
    old = B.GOLD
    B.GOLD = T.S
    try:
        B._story_top(im, ImageDraw.Draw(im), c, logos)
    finally:
        B.GOLD = old


def _top_theme(im, c, logos, T, stripes=False):
    """Turnuvanın ana renginde üst bölüm: turnuva, armalar, maç sonucu."""
    d = ImageDraw.Draw(im)
    bh = 520
    band = Image.new('RGBA', (W, bh), T.P)
    sh = Image.new('RGBA', band.size, (0, 0, 0, 255))
    sh.putalpha(Image.linear_gradient('L').resize(band.size).point(lambda v: int(v * 0.5)))
    band.alpha_composite(sh)
    if stripes:
        bd = ImageDraw.Draw(band)
        for i in range(-4, 16):
            x = i * 90
            bd.polygon([(x, 0), (x + 26, 0), (x - 154, bh), (x - 180, bh)], fill=T.S[:3] + (22,))
    im.alpha_composite(band, (0, 0))
    d.rectangle((0, bh - 10, W, bh), fill=T.S)
    B.paste_logo(im, logos.get('league'), W / 2, 78, 96, shadow=True)
    lt = tr(c.get('league'))
    fo = B.fit_font(d, lt, XB, 32, W - 120, 22)
    d.text((W / 2 - d.textlength(lt, font=fo) / 2, 132), lt, font=fo, fill=T.S)
    B.paste_logo(im, logos.get('home'), 200, 300, 170, shadow=True)
    B.paste_logo(im, logos.get('away'), W - 200, 300, 170, shadow=True)
    for name, cx in ((tr(short(c.get('home'))), 200), (tr(short(c.get('away'))), W - 200)):
        nf = B.fit_font(d, name, XB, 36, 330, 22)
        _text(d, (cx - d.textlength(name, font=nf) / 2, 400), name, nf, WHITE)
    bx0, bx1, by0, by1 = W / 2 - 125, W / 2 + 125, 250, 410
    d.rounded_rectangle((bx0, by0, bx1, by1), 26, fill=(255, 255, 255, 250))
    d.rounded_rectangle((bx0, by0 - 34, bx1, by0 + 6), 14, fill=T.S)
    lab, lf = 'MAÇ SONUCU', XB(28)
    d.text((W / 2 - d.textlength(lab, font=lf) / 2, by0 - 30), lab, font=lf, fill=T.on_S)
    sc = f"{c.get('fh')}-{c.get('fa')}"
    sf = XB(120)
    d.text((W / 2 - d.textlength(sc, font=sf) / 2, by0 + 14), sc, font=sf, fill=INK)


def _wide_base(c, logos, T, out):
    """Yatay taban: sağ üstte skor (ikinci renk), sağ altta Lig Masası."""
    im = Image.new('RGBA', (WW, WH), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    old = B.GOLD
    B.GOLD = T.S
    try:
        B._score_pill(im, d, c, logos, WW - 30, 40)
    finally:
        B.GOLD = old
    fy = XB(44)
    tw = d.textlength('LİG MASASI', font=fy)
    bw = int(76 + 14 + tw + 28)
    x0, y0 = WW - bw - 30, WH - 130
    im.alpha_composite(Image.new('RGBA', (bw, 100), (11, 18, 32, 150)), (x0, y0))
    B.paste_logo(im, B.APP_LOGO, x0 + 14 + 38, y0 + 50, 76)
    d.text((x0 + 14 + 76 + 14, y0 + 22), 'LİG MASASI', font=fy, fill=WHITE)
    im.save(out)


def _wide_lines(im, d, c, logos, x, ny, T):
    """Yatay: dakika + ad, altında asist / kendi kalesine ya da takım."""
    mt = B.minute_text(c)
    mf = XB(66)
    mw = d.textlength(mt, font=mf) + (18 if mt else 0)
    name = tr(B.who(c))
    nf = B.fit_font(d, name, XB, 66, WW - 420 - x - mw, 40)
    if mt:
        _text(d, (x, ny), mt, mf, T.S)
    _text(d, (x + mw, ny), name, nf, WHITE)
    if not _assist_or_og(d, c, x, ny + 86, T.S, 26, 36, filled=False, maxw=WW - 420 - x):
        _team_row(im, d, c, logos, x, ny + 92, T.S, WW - 420 - x, 30, 40, 50)


def _left_fade(color, w, h, k=0.8, vk=2.2):
    gh = Image.linear_gradient('L').rotate(-90).resize((w, h))
    gv = Image.linear_gradient('L').resize((w, h)).point(lambda v: min(255, int(v * vk)))
    g = ImageChops.multiply(gh, gv).point(lambda v: int(v * k))
    lay = Image.new('RGBA', (w, h), color)
    lay.putalpha(g)
    return lay


def _skew(tag, deg=8):
    off = int(tag.height * math.tan(math.radians(deg)))
    sk = Image.new('RGBA', (tag.width + off, tag.height), (0, 0, 0, 0))
    sk.alpha_composite(tag, (off, 0))
    return sk.transform(sk.size, Image.AFFINE, (1, math.tan(math.radians(deg)), -off, 0, 1, 0),
                        resample=Image.BICUBIC)


def _drop(im, lay, xy, blur=10, a=0.45, dy=8):
    sh = Image.new('RGBA', lay.size, (0, 0, 0, 0))
    sh.putalpha(lay.getchannel('A').point(lambda v: int(v * a)))
    im.alpha_composite(sh.filter(ImageFilter.GaussianBlur(blur)), (int(xy[0]), int(xy[1] + dy)))
    im.alpha_composite(lay, (int(xy[0]), int(xy[1])))


def _cutout(im, cut, box):
    """Dekupe: kutuya sığar, alt kenarı kutunun altında."""
    B._face(im, cut, None, WHITE, box, (0, 0), 0, 0)


# ================================================================ ŞERİT
def _serit_story(c, logos, cut, zoom, T, out):
    im = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    _top_teams(im, c, logos, T)
    d = ImageDraw.Draw(im)
    _, vbot = B.video_box(zoom)
    label, kc, _ = _kind(c, T)
    lay = Image.new('RGBA', (1200, 300), (0, 0, 0, 0))
    ld = ImageDraw.Draw(lay)
    ld.rectangle((0, 81, 1200, 219), fill=T.S)
    ld.rectangle((0, 91, 1200, 209), fill=T.P)
    ld.polygon([(1010, 81), (1200, 81), (1200, 219), (970, 219)], fill=T.S)
    bi = _icon(c, 100, kc)
    lx = 420
    lay.alpha_composite(bi, (lx + 96 - bi.width, 100))
    tx = lx + 112
    fo = B.fit_font(ld, label, XBI, 92, 960 - tx - 30, 56)
    asc, desc = fo.getmetrics()
    ld.text((tx, 150 - (asc + desc) // 2 + 4), label, font=fo, fill=T.S if _is_goal(c) else WHITE)
    if not _is_goal(c):
        ld.rectangle((tx, 196, tx + ld.textlength(label, font=fo), 204), fill=kc)
    if logos.get('league'):
        lg = Image.open(logos['league']).convert('RGBA')
        lg.thumbnail((104, 104), Image.LANCZOS)
        lay.alpha_composite(lg, (1090 - lg.width // 2, 150 - lg.height // 2))
    sh = Image.new('RGBA', lay.size, (0, 0, 0, 0))
    sh.putalpha(lay.getchannel('A').point(lambda v: int(v * 0.45)))
    sh = sh.filter(ImageFilter.GaussianBlur(12)).rotate(2.5, resample=Image.BICUBIC)
    lay = lay.rotate(2.5, resample=Image.BICUBIC)
    by = max(1292, vbot + 26)
    im.alpha_composite(sh, (-60, by - 91 + 8))
    im.alpha_composite(lay, (-60, by - 91))
    fbot = 1650 if _has_sponsor(c) else 1684
    B._face(im, cut, logos.get('team'), T.S, (24, max(1262, vbot + 40), 384, fbot), (204, 1490), 140, 180)
    x, y = 414, 1452
    mt = B.minute_text(c)
    mf = XB(68)
    mw = d.textlength(mt, font=mf) + (18 if mt else 0)
    name = tr(B.who(c))
    nf = B.fit_font(d, name, XB, 64, W - 40 - x - mw, 40)
    if mt:
        d.text((x, y), mt, font=mf, fill=T.S)
    _text(d, (x + mw, y + 4), name, nf, WHITE)
    y = 1542
    if _assist_or_og(d, c, x, y, T.S, maxw=W - 40 - x):
        y += 58
    _team_row(im, d, c, logos, x, y, T.S, W - 40 - x)
    B._sponsor(im, d, c)
    B._watermark(im, d, vbot)
    im.save(out)


def _serit_wide(c, logos, cut, T, base_out, full_out):
    _wide_base(c, logos, T, base_out)
    im = Image.new('RGBA', (WW, WH), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    im.alpha_composite(_left_fade(T.P_dark, 1150, 380), (0, WH - 380))
    label, kc, _ = _kind(c, T)
    B._face(im, cut, logos.get('team'), T.S, (30, 730, 320, 1060), (175, 912), 118, 150)
    x, ty = 350, 812
    fo = XBI(56)
    tw = d.textlength(label, font=fo)
    tag = Image.new('RGBA', (int(96 + 22 + tw + 34), 96), (0, 0, 0, 0))
    td = ImageDraw.Draw(tag)
    td.rectangle((0, 0, tag.width, 96), fill=T.P)
    td.rectangle((0, 0, 96, 96), fill=kc)
    td.rectangle((96, 88, tag.width, 96), fill=T.S)
    ic = _icon(c, 62, kc, flat=not _is_goal(c))
    tag.alpha_composite(ic, (48 - ic.width // 2, 48 - ic.height // 2))
    asc, desc = fo.getmetrics()
    td.text((96 + 22, (96 - (asc + desc)) // 2 + 2), label, font=fo, fill=T.on_P)
    sk = _skew(tag)
    _drop(im, sk, (x, ty))
    if logos.get('league'):
        lg = Image.open(logos['league']).convert('RGBA')
        lg.thumbnail((84, 84), Image.LANCZOS)
        im.alpha_composite(lg, (x + sk.width + 14, ty + 6))
    _wide_lines(im, d, c, logos, x, ty + 110, T)
    im.save(full_out)


# ======================================================= YAYIN TABELASI
CARD_W, CARD_HH, CARD_BH = 1000, 96, 330


def _no_person(c):
    """Kişisi bulunamayan önemli an (2026-12-24, kullanıcı B tasarımını seçti):
    ad alanı boş kalmasın; bantta yalnız dakika + tür (ÖNEMLİ AN)."""
    return B.no_person(c)


def _tabela_card_short(c, logos, T):
    """Kişisiz önemli an: kısa kart (1000 x 296): başlıkta turnuva, altta
    dakika bloğu + tür rengi kutuda ikon + ÖNEMLİ AN."""
    cw, hh, bh = CARD_W, CARD_HH, 200
    lay = Image.new('RGBA', (cw, hh + bh), (0, 0, 0, 0))
    d = ImageDraw.Draw(lay)
    label, kc, _ = _kind(c, T)
    d.rounded_rectangle((0, 0, cw, hh + bh), 30, fill=(11, 18, 32, 235))
    d.rounded_rectangle((0, 0, cw, hh), 30, fill=T.P, corners=(True, True, False, False))
    d.rectangle((0, hh - 6, cw, hh), fill=T.S)
    B.paste_logo(lay, logos.get('league'), 60, hh / 2 - 3, 66)
    lt = tr(c.get('league'))
    lf = B.fit_font(d, lt, XB, 40, cw - 160, 24)
    d.text((108, hh / 2 - 3 - sum(lf.getmetrics()) / 2 + 2), _ellipsize(d, lt, lf, cw - 140),
           font=lf, fill=T.on_P)
    by, y1 = hh, hh + bh
    d.rectangle((0, by, 220, y1 - 30), fill=T.S)
    d.rounded_rectangle((0, y1 - 60, 220, y1), 30, fill=T.S, corners=(False, False, False, True))
    mt = B.minute_text(c) or '–'
    mf = B.fit_font(d, mt, XB, 110, 196, 60)
    d.text((110 - d.textlength(mt, font=mf) / 2, by + 22), mt, font=mf, fill=T.on_S)
    df = XB(28)
    d.text((110 - d.textlength('DAKİKA', font=df) / 2, by + 150), 'DAKİKA', font=df, fill=T.on_S)
    bx0, by0 = 262, int(by + bh / 2 - 60)
    d.rounded_rectangle((bx0, by0, bx0 + 120, by0 + 120), 28, fill=kc)
    ic = _icon(c, 80, kc, flat=True)
    lay.alpha_composite(ic, (int(bx0 + 60 - ic.width / 2), int(by0 + 60 - ic.height / 2)))
    kf = B.fit_font(d, label, XBI, 100, cw - (bx0 + 150) - 40, 56)
    d.text((bx0 + 150, by + bh / 2 - 66 * kf.size / 100), label, font=kf, fill=WHITE)
    return lay


def _tabela_card(c, logos, cut_room, T):
    """Dikey kart (1000 x 426) ayrı katman; cut_room: sağda dekupe payı."""
    if _no_person(c):
        return _tabela_card_short(c, logos, T)
    cw, hh, bh = CARD_W, CARD_HH, CARD_BH
    lay = Image.new('RGBA', (cw, hh + bh), (0, 0, 0, 0))
    d = ImageDraw.Draw(lay)
    label, kc, _ = _kind(c, T)
    x1 = cw
    d.rounded_rectangle((0, 0, x1, hh + bh), 30, fill=(11, 18, 32, 235))
    d.rounded_rectangle((0, 0, x1, hh), 30, fill=T.P, corners=(True, True, False, False))
    d.rectangle((0, hh - 6, x1, hh), fill=T.S)
    # tür kapsülü (dekupe varsa onun soluna)
    kf = XBI(50)
    ic = _icon(c, 50, kc, flat=not _is_goal(c))
    kw = d.textlength(label, font=kf)
    chip_w = int(16 + ic.width + 12 + kw + 26)
    cx1 = x1 - 26 - cut_room
    cx0 = cx1 - chip_w
    d.rounded_rectangle((cx0, 14, cx1, hh - 20), 30, fill=kc)
    lay.alpha_composite(ic, (cx0 + 16, int((hh - 6) / 2 - ic.height / 2)))
    d.text((cx0 + 16 + ic.width + 12, 18), label, font=kf, fill=B.ink_on(kc))
    B.paste_logo(lay, logos.get('league'), 60, hh / 2 - 3, 66)
    lt = tr(c.get('league'))
    lf = B.fit_font(d, lt, XB, 40, cx0 - 108 - 20, 24)
    d.text((108, hh / 2 - 3 - sum(lf.getmetrics()) / 2 + 2), _ellipsize(d, lt, lf, cx0 - 128),
           font=lf, fill=T.on_P)
    # dakika bloğu
    by, y1 = hh, hh + bh
    d.rectangle((0, by, 220, y1 - 30), fill=T.S)
    d.rounded_rectangle((0, y1 - 60, 220, y1), 30, fill=T.S, corners=(False, False, False, True))
    mt = B.minute_text(c) or '–'
    mf = B.fit_font(d, mt, XB, 130, 196, 70)
    d.text((110 - d.textlength(mt, font=mf) / 2, by + bh / 2 - 82), mt, font=mf, fill=T.on_S)
    df = XB(30)
    d.text((110 - d.textlength('DAKİKA', font=df) / 2, by + bh / 2 + 70), 'DAKİKA', font=df, fill=T.on_S)
    # ad, asist, takım
    x = 260
    maxw = x1 - 30 - x - cut_room
    name = tr(B.who(c))
    nf = B.fit_font(d, name, XB, 78, maxw, 40)
    d.text((x, by + 34), name, font=nf, fill=WHITE)
    _assist_or_og(d, c, x, by + 134, T.S, 30, 40, maxw=maxw)
    _team_row(lay, d, c, logos, x, by + 228, T.S, maxw, 34, 52, 58)
    return lay


def _tabela_story(c, logos, cut, zoom, T, out):
    im = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    _top_theme(im, c, logos, T)
    d = ImageDraw.Draw(im)
    _, vbot = B.video_box(zoom)
    cut_room = 230 if cut else 0
    card = _tabela_card(c, logos, cut_room, T)
    top = vbot + 60
    avail = _story_bottom(c) - top
    # Ölçek tam kartın yüksekliğine göre: kısa kart da aynı genişlikte.
    k = min(1.0, avail / (CARD_HH + CARD_BH))
    if k < 1:
        card = card.resize((round(card.width * k), round(card.height * k)), Image.LANCZOS)
    x0 = (W - card.width) // 2
    sh = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle((x0, top + 10, x0 + card.width, top + card.height + 10),
                                         30, fill=(0, 0, 0, 140))
    im.alpha_composite(sh.filter(ImageFilter.GaussianBlur(14)))
    im.alpha_composite(card, (x0, top))
    if cut:
        # Dekupe kartın sağında; başlığın üstüne taşar, görüntüye binmez.
        cx1 = x0 + card.width - 10
        _cutout(im, cut, (cx1 - round(250 * k), vbot + 30, cx1, top + card.height))
    B._sponsor(im, d, c)
    B._watermark(im, d, vbot)
    im.save(out)


def _tabela_wide_short(c, logos, T, full_out):
    """Kişisiz önemli an (yatay): başlıkta turnuva, altta dakika + ÖNEMLİ AN."""
    im = Image.new('RGBA', (WW, WH), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    label, kc, _ = _kind(c, T)
    hh, bh = 74, 160
    x0, y1 = 60, 1044
    y0 = y1 - hh - bh
    lt = tr(c.get('league'))
    lf = XB(38)
    kf = XBI(84)
    need = max(230 + 110 + 26 + d.textlength(label, font=kf) + 50,
               86 + d.textlength(lt, font=lf) + 40)
    x1 = int(min(1520, max(x0 + 760, x0 + need)))
    sh = Image.new('RGBA', (WW, WH), (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle((x0, y0 + 8, x1, y1 + 8), 22, fill=(0, 0, 0, 150))
    im.alpha_composite(sh.filter(ImageFilter.GaussianBlur(12)))
    d.rounded_rectangle((x0, y0, x1, y1), 22, fill=(11, 18, 32, 228))
    d.rounded_rectangle((x0, y0, x1, y0 + hh), 22, fill=T.P, corners=(True, True, False, False))
    d.rectangle((x0, y0 + hh - 5, x1, y0 + hh), fill=T.S)
    B.paste_logo(im, logos.get('league'), x0 + 46, y0 + hh / 2 - 2, 52)
    d.text((x0 + 86, y0 + 14), _ellipsize(d, lt, lf, x1 - x0 - 86 - 20), font=lf, fill=T.on_P)
    by = y0 + hh
    d.rectangle((x0, by, x0 + 200, y1 - 22), fill=T.S)
    d.rounded_rectangle((x0, y1 - 44, x0 + 200, y1), 22, fill=T.S, corners=(False, False, False, True))
    mt = B.minute_text(c) or '–'
    mf = B.fit_font(d, mt, XB, 96, 180, 56)
    d.text((x0 + 100 - d.textlength(mt, font=mf) / 2, by + 16), mt, font=mf, fill=T.on_S)
    df = XB(24)
    d.text((x0 + 100 - d.textlength('DAKİKA', font=df) / 2, by + 122), 'DAKİKA', font=df, fill=T.on_S)
    bx0, bs = x0 + 230, 110
    by0 = int(by + bh / 2 - bs / 2)
    d.rounded_rectangle((bx0, by0, bx0 + bs, by0 + bs), 24, fill=kc)
    ic = _icon(c, 72, kc, flat=True)
    im.alpha_composite(ic, (int(bx0 + bs / 2 - ic.width / 2), int(by0 + bs / 2 - ic.height / 2)))
    d.text((bx0 + bs + 26, by + bh / 2 - 56), label, font=kf, fill=WHITE)
    im.save(full_out)


def _tabela_wide(c, logos, cut, T, base_out, full_out):
    _wide_base(c, logos, T, base_out)
    if _no_person(c):
        return _tabela_wide_short(c, logos, T, full_out)
    im = Image.new('RGBA', (WW, WH), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    label, kc, _ = _kind(c, T)
    x0 = 330 if cut else 60
    y0, hh, bh = 770, 74, 200
    name = tr(B.who(c))
    nf = B.fit_font(d, name, XB, 72, 1520 - x0 - 240 - 40, 40)
    lf = XB(38)
    kf = XBI(44)
    ic = _icon(c, 42, kc, flat=not _is_goal(c))
    chip_w = int(14 + ic.width + 10 + d.textlength(label, font=kf) + 22)
    lt = tr(c.get('league'))
    need = max(240 + d.textlength(name, font=nf) + 50, 86 + d.textlength(lt, font=lf) + 30 + chip_w + 20)
    x1 = int(min(1520, max(x0 + 1000, x0 + need)))
    y1 = y0 + hh + bh
    sh = Image.new('RGBA', (WW, WH), (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle((x0, y0 + 8, x1, y1 + 8), 22, fill=(0, 0, 0, 150))
    im.alpha_composite(sh.filter(ImageFilter.GaussianBlur(12)))
    d.rounded_rectangle((x0, y0, x1, y1), 22, fill=(11, 18, 32, 228))
    d.rounded_rectangle((x0, y0, x1, y0 + hh), 22, fill=T.P, corners=(True, True, False, False))
    d.rectangle((x0, y0 + hh - 5, x1, y0 + hh), fill=T.S)
    cx0 = x1 - 20 - chip_w
    d.rounded_rectangle((cx0, y0 + 11, x1 - 20, y0 + hh - 16), 24, fill=kc)
    im.alpha_composite(ic, (cx0 + 14, int(y0 + (hh - 5) / 2 - ic.height / 2)))
    d.text((cx0 + 14 + ic.width + 10, y0 + 13), label, font=kf, fill=B.ink_on(kc))
    B.paste_logo(im, logos.get('league'), x0 + 46, y0 + hh / 2 - 2, 52)
    d.text((x0 + 86, y0 + 14), _ellipsize(d, lt, lf, cx0 - x0 - 86 - 20), font=lf, fill=T.on_P)
    by = y0 + hh
    d.rectangle((x0, by, x0 + 200, y1 - 22), fill=T.S)
    d.rounded_rectangle((x0, y1 - 44, x0 + 200, y1), 22, fill=T.S, corners=(False, False, False, True))
    mt = B.minute_text(c) or '–'
    mf = B.fit_font(d, mt, XB, 104, 180, 60)
    d.text((x0 + 100 - d.textlength(mt, font=mf) / 2, by + 22), mt, font=mf, fill=T.on_S)
    x = x0 + 240
    d.text((x, by + 18), name, font=nf, fill=WHITE)
    if not _assist_or_og(d, c, x, by + 118, T.S, 28, 38, maxw=x1 - x - 30):
        _team_row(im, d, c, logos, x, by + 124, T.S, x1 - x - 30, 32, 44, 52)
    if cut:
        _cutout(im, cut, (30, 700, 310, 1060))
    im.save(full_out)


# =========================================================== DEV DAKİKA
def _devdakika_story(c, logos, cut, zoom, T, out):
    im = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    _top_theme(im, c, logos, T, stripes=True)
    _, vbot = B.video_box(zoom)
    label, kc, _ = _kind(c, T)
    bg = Image.new('RGBA', (W, H - vbot), T.P_dark)
    bg.putalpha(Image.linear_gradient('L').resize(bg.size).point(lambda v: min(255, int(70 + v * 1.4))))
    bd = ImageDraw.Draw(bg)
    for i in range(-4, 16):
        xx = i * 90
        bd.polygon([(xx, 0), (xx + 26, 0), (xx - 234, bg.height), (xx - 260, bg.height)],
                   fill=T.S[:3] + (14,))
    im.alpha_composite(bg, (0, vbot))
    d = ImageDraw.Draw(im)
    d.polygon([(0, vbot), (W, vbot), (W, vbot + 10), (0, vbot + 34)], fill=T.S)
    # içerik ayrı katmanda (sponsor varsa küçülür)
    ch = 680
    lay = Image.new('RGBA', (W, ch), (0, 0, 0, 0))
    ld = ImageDraw.Draw(lay)
    mt = B.minute_text(c)
    mf = B.fit_font(ld, mt, XBI, 330, 560, 200)
    ld.text((40, 30), mt, font=mf, fill=(0, 0, 0, 0), stroke_width=6, stroke_fill=T.S)
    lf = B.fit_font(ld, label, XBI, 112, W - 100 - min(560, ld.textlength(mt, font=mf) + 60) - 120, 64)
    lw = ld.textlength(label, font=lf)
    lx, ly = W - 50 - lw, 96
    ic = _icon(c, 104, kc)
    lay.alpha_composite(ic, (int(lx - ic.width - 14), ly + 18))
    _text(ld, (lx, ly), label, lf, WHITE)
    ld.rectangle((lx, ly + 138, lx + lw, ly + 150), fill=kc)
    if cut:
        _cutout(lay, cut, (W - 330, 250, W - 30, ch))
    room = W - 100 - (310 if cut else 0)
    y = 400
    name = tr(B.who(c))
    nf = B.fit_font(ld, name, XB, 96, room, 52)
    _text(ld, (50, y), name, nf, WHITE)
    y += 118
    if _assist_or_og(ld, c, 50, y, T.S, 34, 46, filled=True, maxw=room):
        y += 76
    _team_row(lay, ld, c, logos, 50, y, T.S, room, 36, 54, 58)
    top = vbot + 20
    k = min(1.0, (_story_bottom(c) - top) / ch)
    if k < 1:
        lay = lay.resize((round(W * k), round(ch * k)), Image.LANCZOS)
    im.alpha_composite(lay, (0, top))
    B._sponsor(im, d, c)
    B._watermark(im, d, vbot)
    im.save(out)


def _devdakika_wide(c, logos, cut, T, base_out, full_out):
    _wide_base(c, logos, T, base_out)
    im = Image.new('RGBA', (WW, WH), (0, 0, 0, 0))
    im.alpha_composite(_left_fade(T.P_dark, 1300, 460, 0.9, 2.0), (0, WH - 460))
    d = ImageDraw.Draw(im)
    label, kc, _ = _kind(c, T)
    x0 = 50
    if cut:
        _cutout(im, cut, (20, 700, 300, 1060))
        x0 = 310
    mt = B.minute_text(c)
    mf = B.fit_font(d, mt, XBI, 250, 420, 150)
    d.text((x0, WH - 330), mt, font=mf, fill=(0, 0, 0, 0), stroke_width=5, stroke_fill=T.S)
    x = int(x0 + d.textlength(mt, font=mf) + 40)
    lf = XBI(76)
    ic = _icon(c, 70, kc)
    im.alpha_composite(ic, (x, WH - 300))
    lx = x + ic.width + 14
    _text(d, (lx, WH - 312), label, lf, WHITE)
    d.rectangle((lx, WH - 214, lx + d.textlength(label, font=lf), WH - 206), fill=kc)
    name = tr(B.who(c))
    nf = B.fit_font(d, name, XB, 70, WW - 460 - x, 40)
    _text(d, (x, WH - 190), name, nf, WHITE)
    if not _assist_or_og(d, c, x, WH - 108, T.S, 28, 40, filled=True, maxw=WW - 460 - x):
        _team_row(im, d, c, logos, x, WH - 104, T.S, WW - 460 - x, 32, 44, 52)
    im.save(full_out)


# ============================================================ giriş
def story(c, out, logos, cut, zoom=1.0):
    T = Theme(c)
    {'serit': _serit_story, 'tabela': _tabela_story,
     'devdakika': _devdakika_story}[c['band']](c, logos, cut, zoom, T, out)


def wide(c, base_out, full_out, logos, cut):
    T = Theme(c)
    {'serit': _serit_wide, 'tabela': _tabela_wide,
     'devdakika': _devdakika_wide}[c['band']](c, logos, cut, T, base_out, full_out)
