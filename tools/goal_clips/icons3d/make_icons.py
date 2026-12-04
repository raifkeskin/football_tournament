"""3D önemli an ikonları (kare PNG, 512)."""
import math
from PIL import Image, ImageDraw, ImageFilter, ImageChops
from make_ball import ball, finish

S = 512

def grad(size, top, bot):
    g = Image.linear_gradient('L').resize(size)
    a = Image.new('RGBA', size, top); b = Image.new('RGBA', size, bot)
    return Image.composite(b, a, g)

def bevel(mask, top, bot, depth=10, gloss=True, outline=(10, 14, 24, 255)):
    """Siluete hacim: dikey renk geçişi + kenar ışığı/gölgesi + parlama."""
    size = mask.size
    out = Image.new('RGBA', size, (0, 0, 0, 0))
    out.paste(grad(size, top, bot), (0, 0), mask)
    b = mask.filter(ImageFilter.GaussianBlur(depth))
    sh = ImageChops.offset(b, depth // 2, depth // 2)
    light = ImageChops.multiply(ImageChops.subtract(b, sh), mask).point(lambda v: min(255, v * 3))
    dark = ImageChops.multiply(ImageChops.subtract(sh, b), mask).point(lambda v: min(255, v * 3))
    w = Image.new('RGBA', size, (255, 255, 255, 0)); w.putalpha(light.point(lambda v: int(v * .75)))
    k = Image.new('RGBA', size, (0, 0, 0, 0)); k.putalpha(dark.point(lambda v: int(v * .55)))
    out.alpha_composite(w); out.alpha_composite(k)
    if gloss:
        bb = mask.getbbox()
        if bb:
            g = Image.new('L', size, 0)
            gd = ImageDraw.Draw(g)
            x0, y0, x1, y1 = bb
            gd.ellipse((x0 - (x1 - x0) * .2, y0 - (y1 - y0) * .55, x1 + (x1 - x0) * .2, y0 + (y1 - y0) * .42), fill=70)
            g = ImageChops.multiply(g.filter(ImageFilter.GaussianBlur(6)), mask)
            gl = Image.new('RGBA', size, (255, 255, 255, 0)); gl.putalpha(g)
            out.alpha_composite(gl)
    if outline:
        ring = mask.filter(ImageFilter.MaxFilter(9))
        o = Image.new('RGBA', size, outline); o.putalpha(ring)
        o.alpha_composite(out)
        out = o
    return out

def shadow(im, r=10, dy=10, a=.5):
    sh = Image.new('RGBA', im.size, (0, 0, 0, 0))
    sh.putalpha(im.getchannel('A').point(lambda v: int(v * a)))
    sh = sh.filter(ImageFilter.GaussianBlur(r))
    out = Image.new('RGBA', im.size, (0, 0, 0, 0))
    out.alpha_composite(sh, (0, dy)); out.alpha_composite(im)
    return out

def M():
    return Image.new('L', (S, S), 0)

def goal_frame(x0, y0, x1, y1, t=26, net=True):
    """Beyaz direkler + ağ."""
    lay = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    if net:
        n = ImageDraw.Draw(lay)
        for x in range(x0 + t, x1 - t, 30):
            n.line((x, y0 + t, x + 14, y1), fill=(220, 228, 240, 150), width=4)
        for y in range(y0 + t + 26, y1, 30):
            n.line((x0 + t, y, x1 - t, y), fill=(220, 228, 240, 150), width=4)
    m = M(); d = ImageDraw.Draw(m)
    d.rectangle((x0, y0, x1, y0 + t), fill=255)
    d.rectangle((x0, y0, x0 + t, y1), fill=255)
    d.rectangle((x1 - t, y0, x1, y1), fill=255)
    lay.alpha_composite(bevel(m, (255, 255, 255, 255), (176, 186, 204, 255), depth=8, gloss=False))
    return lay

BALL = None
def ballimg(size):
    global BALL
    if BALL is None:
        BALL = ball(560)
    return finish(BALL, size)

def streaks(lay, x, y, length, angle, n=3, gap=26, w=12):
    d = ImageDraw.Draw(lay)
    ca, sa = math.cos(angle), math.sin(angle)
    for i in range(n):
        off = (i - (n - 1) / 2) * gap
        bx, by = x - sa * off, y + ca * off
        ln = length * (0.75 if i != (n - 1) // 2 else 1)
        steps = 60
        for s in range(steps):
            t = s / steps
            al = int(220 * t ** 1.5)
            px, py = bx - ca * ln * (1 - t), by - sa * ln * (1 - t)
            d.ellipse((px - w / 2, py - w / 2, px + w / 2, py + w / 2), fill=(255, 255, 255, al))

def glove():
    m = M(); d = ImageDraw.Draw(m)
    # avuç + parmaklar + başparmak
    d.rounded_rectangle((120, 210, 380, 400), 60, fill=255)
    for i, (x, top) in enumerate(((122, 110), (186, 70), (250, 64), (314, 92))):
        d.rounded_rectangle((x, top, x + 62, 300), 31, fill=255)
    th = Image.new('L', (S, S), 0)
    ImageDraw.Draw(th).rounded_rectangle((330, 200, 400, 360), 35, fill=255)
    th = th.rotate(-38, center=(365, 330), resample=Image.BICUBIC)
    m = ImageChops.lighter(m, th)
    body = bevel(m, (255, 255, 255, 255), (190, 200, 215, 255), depth=14)
    # parmak araları
    dd = ImageDraw.Draw(body)
    for x in (184, 248, 312):
        dd.line((x + 2, 150, x + 2, 290), fill=(120, 132, 150, 255), width=5)
    # bilek bandı
    c = M(); ImageDraw.Draw(c).rounded_rectangle((128, 380, 372, 470), 24, fill=255)
    cuff = bevel(c, (40, 48, 64, 255), (12, 16, 26, 255), depth=10)
    ImageDraw.Draw(cuff).rectangle((150, 414, 350, 432), fill=(255, 255, 255, 230))
    body.alpha_composite(cuff)
    return shadow(body)

def card():
    m = M(); ImageDraw.Draw(m).rounded_rectangle((150, 70, 362, 440), 26, fill=255)
    c = bevel(m, (255, 72, 88, 255), (176, 14, 36, 255), depth=16, outline=(255, 255, 255, 255))
    c = c.rotate(-14, resample=Image.BICUBIC, center=(256, 256))
    return shadow(c)

def star():
    m = M(); pts = []
    for i in range(10):
        r = 230 if i % 2 == 0 else 100
        a = math.radians(-90 + 36 * i)
        pts.append((256 + r * math.cos(a), 270 + r * math.sin(a)))
    ImageDraw.Draw(m).polygon(pts, fill=255)
    m = m.filter(ImageFilter.GaussianBlur(2)).point(lambda v: 255 if v > 128 else 0)
    return shadow(bevel(m, (255, 226, 120, 255), (214, 150, 20, 255), depth=18))

def post():
    lay = goal_frame(20, 120, 400, 470)
    b = ballimg(150)
    lay.alpha_composite(b, (385 - 75, 235 - 75))
    d = ImageDraw.Draw(lay)
    for a in (-60, -20, 20):  # çarpma çizgileri
        r = math.radians(a)
        d.line((440 + 26 * math.cos(r), 235 + 26 * math.sin(r), 440 + 66 * math.cos(r), 235 + 66 * math.sin(r)),
               fill=(255, 255, 255, 255), width=12)
    return shadow(lay)

def miss():
    lay = goal_frame(10, 210, 340, 490)
    streaks(lay, 360, 150, 230, math.radians(-25), n=3, gap=30, w=14)
    b = ballimg(150)
    lay.alpha_composite(b, (420 - 75, 120 - 75))
    return shadow(lay)

def penalty():
    lay = goal_frame(40, 40, 472, 330)
    m = M(); d = ImageDraw.Draw(m)
    d.line((176, 110, 336, 260), fill=255, width=58)
    d.line((336, 110, 176, 260), fill=255, width=58)
    lay.alpha_composite(bevel(m, (255, 80, 96, 255), (180, 16, 40, 255), depth=10))
    b = ballimg(150)
    lay.alpha_composite(b, (256 - 75, 350))
    return shadow(lay)

if __name__ == '__main__':
    import os
    os.makedirs('icons3d', exist_ok=True)
    for name, f in (('glove', glove), ('redcard', card), ('star', star), ('post', post), ('miss', miss), ('penalty', penalty)):
        f().save(f'icons3d/{name}.png'); print(name)
