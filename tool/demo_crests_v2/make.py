"""Gemini armalarını kırpar, beyaz zemini (kenara bağlı) temizler, 512 PNG yapar."""
import os, sys
from collections import deque
from PIL import Image

IMG = '/private/tmp/claude-501/-Users-raifkeskin-football-tournament/0be37f3c-b55a-45b5-b42b-84241026fef9/images'
OUT = os.path.dirname(os.path.abspath(__file__)) + '/out'
os.makedirs(OUT, exist_ok=True)
I = 10  # ızgara çizgisinden kaçınma payı

# slug: (dosya, kutu)
JOBS = {
    'maltepe-sahil':        ('1.jpg', (0, 0, 629, 846)),
    'moda-masterlar':       ('1.jpg', (631, 0, 1264, 846)),
    'pendik-denizciler':    ('1.jpg', (1266, 0, 1898, 846)),
    'uskudar-dostlar':      ('1.jpg', (1900, 0, 2528, 846)),
    'sisli-efsaneler':      ('1.jpg', (0, 848, 840, 1696)),
    'uskudar-dostlar-b':    ('1.jpg', (842, 848, 1686, 1696)),
    'florya-kartallari':    ('2.jpg', None),
    'cekmekoy-kurtlari':    ('3.jpg', None),
    'eyup-sultanlar':       ('4.jpg', None),
    'bakirkoy-dostluk':     ('5.jpg', None),
    'atasehir-yildizlari':  ('6.jpg', None),
    'galata-veteranlar':    ('7.jpg', (0, 0, 1024, 1024)),
    'halic-spor':           ('7.jpg', (1024, 0, 2048, 1024)),
    'kartal-veteranlar':    ('7.jpg', (0, 1024, 1024, 2048)),
    'kuzey-yildizlari':     ('7.jpg', (1024, 1024, 2048, 2048)),
    'beylikduzu-masterlar': ('8.jpg', None),
    'beykoz-efsaneleri':    ('9.jpg', None),
}


def bg_like(p):
    r, g, b = p[:3]
    return min(r, g, b) > 214 and max(r, g, b) - min(r, g, b) < 22


def process(src, box):
    im = Image.open(os.path.join(IMG, src)).convert('RGB')
    if box:
        x0, y0, x1, y1 = box
        im = im.crop((x0 + I, y0 + I, x1 - I, y1 - I))
    # çalışma boyutu
    s = 1024 / max(im.size)
    if s < 1:
        im = im.resize((round(im.width * s), round(im.height * s)), Image.LANCZOS)
    w, h = im.size
    px = im.load()
    bg = bytearray(w * h)
    q = deque()
    for x in range(w):
        for y in (0, h - 1):
            q.append((x, y))
    for y in range(h):
        for x in (0, w - 1):
            q.append((x, y))
    while q:
        x, y = q.popleft()
        i = y * w + x
        if bg[i] or not bg_like(px[x, y]):
            continue
        bg[i] = 1
        if x > 0: q.append((x - 1, y))
        if x < w - 1: q.append((x + 1, y))
        if y > 0: q.append((x, y - 1))
        if y < h - 1: q.append((x, y + 1))
    out = Image.new('RGBA', (w, h))
    op = out.load()
    for y in range(h):
        for x in range(w):
            r, g, b = px[x, y]
            if bg[y * w + x]:
                op[x, y] = (r, g, b, 0)
                continue
            a = 255
            # kenar yumuşatma: zemine komşu açık pikseller yarı saydam
            edge = any(0 <= nx < w and 0 <= ny < h and bg[ny * w + nx]
                       for nx, ny in ((x-1, y), (x+1, y), (x, y-1), (x, y+1)))
            if edge:
                a = max(0, min(255, (255 - min(r, g, b)) * 4))
            op[x, y] = (r, g, b, a)
    bbox = out.getbbox()
    out = out.crop(bbox)
    side = round(max(out.size) * 1.06)
    sq = Image.new('RGBA', (side, side), (0, 0, 0, 0))
    sq.paste(out, ((side - out.width) // 2, (side - out.height) // 2))
    return sq.resize((512, 512), Image.LANCZOS)


tiles = []
for slug, (src, box) in JOBS.items():
    img = process(src, box)
    img.save(f'{OUT}/{slug}.png', optimize=True)
    tiles.append((slug, img))
    print(slug, os.path.getsize(f'{OUT}/{slug}.png') // 1024, 'KB')

# önizleme: koyu + açık zemin
cols = 6
rows = (len(tiles) + cols - 1) // cols
for name, color in (('preview_dark', (17, 27, 45)), ('preview_light', (245, 247, 250))):
    sheet = Image.new('RGB', (cols * 200, rows * 200), color)
    for i, (_, t) in enumerate(tiles):
        sheet.paste(t.resize((180, 180), Image.LANCZOS), ((i % cols) * 200 + 10, (i // cols) * 200 + 10), t.resize((180, 180), Image.LANCZOS))
    sheet.save(f'{OUT}/{name}.png')
