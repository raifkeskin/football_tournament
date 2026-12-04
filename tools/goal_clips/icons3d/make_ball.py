"""Gerçekçi futbol topu (kesik ikosahedron) PNG'leri."""
import math, sys
from PIL import Image, ImageDraw, ImageFilter

PHI = (1 + 5 ** .5) / 2
def norm(v):
    l = math.sqrt(sum(x * x for x in v)); return tuple(x / l for x in v)
def cyc(a, b, c):
    return [(a, b, c), (b, c, a), (c, a, b)]
pent = []
for s1 in (1, -1):
    for s2 in (1, -1):
        pent += cyc(0, s1, s2 * PHI)
hexa = [(a, b, c) for a in (1, -1) for b in (1, -1) for c in (1, -1)]
for s1 in (1, -1):
    for s2 in (1, -1):
        hexa += cyc(0, s1 * PHI, s2 / PHI)
centers = [(norm(p), 1/2.327, 1) for p in pent] + [(norm(h), 1/2.267, 0) for h in hexa]

def rot(v, ax, ay, az):
    x, y, z = v
    c, s = math.cos(ax), math.sin(ax); y, z = y * c - z * s, y * s + z * c
    c, s = math.cos(ay), math.sin(ay); x, z = x * c + z * s, -x * s + z * c
    c, s = math.cos(az), math.sin(az); x, y = x * c - y * s, x * s + y * c
    return (x, y, z)
C = [(rot(p, 0.0, 0.0, 0.0), r, k) for p, r, k in centers]
C = [(rot(p, -0.5, -0.25, 0.3), r, k) for p, r, k in C]
L = norm((-0.55, -0.7, 0.9))

def ball(N, dark=(18, 20, 26), flat=False):
    im = Image.new('RGBA', (N, N), (0, 0, 0, 0))
    px = im.load()
    R = N / 2 - 1
    for j in range(N):
        for i in range(N):
            x = (i + .5 - N / 2) / R; y = (j + .5 - N / 2) / R
            rr = x * x + y * y
            if rr > 1: continue
            z = math.sqrt(1 - rr)
            n = (x, y, z)
            best = sec = -1e9; kind = 0
            for c, r, k in C:
                d = (c[0]*x + c[1]*y + c[2]*z) * r
                if d > best: sec, best, kind = best, d, k
                elif d > sec: sec = d
            base = dark if kind else (246, 247, 250)
            seam = (best - sec) / best < 0.008
            if seam: base = (70, 76, 88)
            if flat:
                sh = 1.0
            else:
                lam = max(0, n[0]*L[0] + n[1]*L[1] + n[2]*L[2])
                sh = 0.55 + 0.55 * lam
                sh *= 0.82 + 0.18 * z  # kenar kararması
            col = [min(255, int(b * sh)) for b in base]
            if not flat:
                h = (n[0]*L[0] + n[1]*L[1] + n[2]*(L[2]+1))
                hl = norm((L[0], L[1], L[2] + 1))
                spec = max(0, n[0]*hl[0] + n[1]*hl[1] + n[2]*hl[2]) ** 40
                col = [min(255, int(c + 255 * spec * 0.55)) for c in col]
            px[i, j] = (*col, 255)
    return im

def finish(im, size, outline=None):
    out = im.resize((size, size), Image.LANCZOS)
    if outline:
        big = Image.new('RGBA', (size + 16, size + 16), (0, 0, 0, 0))
        m = out.getchannel('A').filter(ImageFilter.MaxFilter(5))
        ring = Image.new('RGBA', out.size, outline); ring.putalpha(m)
        big.alpha_composite(ring, (8, 8)); big.alpha_composite(out, (8, 8))
        return big
    return out

if __name__ == '__main__':
    N = 640
    a = ball(N)
    finish(a, 256).save('ball_a.png')                       # klasik 3D
    finish(a, 256, outline=(255, 255, 255, 255)).save('ball_c.png')  # 3D + beyaz çerçeve
    # B: 3D + hız izi
    b = Image.new('RGBA', (440, 256), (0, 0, 0, 0))
    d = ImageDraw.Draw(b)
    for k, (y, ln, w) in enumerate(((70, 150, 12), (128, 190, 14), (186, 150, 12))):
        for t in range(ln):
            al = int(200 * (t / ln) ** 1.6)
            d.line((184 - ln + t, y, 185 - ln + t, y), fill=(255, 255, 255, al), width=w)
    b.alpha_composite(finish(a, 256), (184, 0))
    b.save('ball_b.png')
    print('ok')
