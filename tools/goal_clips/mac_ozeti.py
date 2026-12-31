"""MAÇ ÖZETİ (0 TL, yalnız bilgisayar): onaylı goller + onaylı önemli anlar dakika
sırasıyla tek videoda. YouTube'a gidilmez; kaynak bilgisayardaki tam yayın.

Geçişler sert kesme değil: kesitler arasında 0,6 sn çapraz geçiş (görüntü + ses),
gole girerken beyaz parlama, giriş / devre / kapanış kartlarında siyaha geçiş.
Her kesitte alt bant ilk saniyelerde görünüp söner: 1. satır dakika + (takım logosu) + oyuncu,
2. satır golde maç skoru ("Galata City 1-0 Triokablo"), kırmızı kartta takımlar (kullanıcı 12-22).
Sağ altta Lig Masası logosu + adı kesitler boyunca SABİT (yayıncının sağ üstteki turnuva
logosunun karşılığı); yalnız gol kesitinde gol anında söner (yayıncının "GOAL!" yazısı oraya
gelir). Giriş kartı: üstte logo + "LİG MASASI", altında "MAÇ ÖZETİNİ SUNAR"; skorun üstünde
altta "MAÇ ÖZETİ", altında tarih · saat. Giriş animasyonlu ve müzikli: üst yazı süzülür, müzikteki
vuruşta maç kartı gelir. Müzik turnuvaya özel, sürümsüz: Drive "Özet Müzikleri/<Turnuva adı>" klasöründeki
dosya (ozet_muzigi.py); yoksa kendi üretimimiz telifsiz A/stadyum (giris_muzigi.py). Golde bant 2. satırında golü atan takımın rakamı altın kutuda.
Kırmızı kartlar da özete girer (onaylı key_moments 'red').

Kullanım: python mac_ozeti.py <spec.json> <çıktı.mp4>
spec: {src, home, away, home_logo, away_logo, league, league_logo, date, saat, score:[h,a],
       half_at (2. yarı başlangıcı, video sn; yoksa devre kartı yok),
       kesitler: [{s, e, tur: GOL|KURTARIŞ|ŞUT|DİREK|KIRMIZI KART, dk, yazi, skor, alt,
                   taraf: home|away|null, band_at (kesit içi sn)}]}
"""
import json, os, re, subprocess, sys, tempfile, time
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from goal_clips import font, fetch, short, APP_LOGO, BREW  # noqa: E402

W, H, FPS = 1920, 1080, 30
XF = 0.6                       # çapraz geçiş süresi
RENK = {'GOL': (245, 183, 0), 'KURTARIŞ': (56, 189, 248), 'DİREK': (251, 146, 60), 'ŞUT': (148, 163, 184),
        'KIRMIZI KART': (239, 68, 68)}
ALTIN = (232, 190, 92)
LG = 44                        # alt satırdaki takım logosu
FF = f'{BREW}/ffmpeg'


def _run(cmd):
    subprocess.run(cmd, check=True, capture_output=True)


def _logo(path, size):
    if not path:
        return None
    im = Image.open(path).convert('RGBA')
    im.thumbnail((size, size), Image.LANCZOS)
    return im


def _yuvarlak(path, s):
    """Yayıncı logosu: kare kırp, yuvarlak, altın çerçeve."""
    try:
        im = Image.open(path).convert('RGBA')
    except Exception:
        return None
    w = min(im.size)
    im = im.crop(((im.width - w) // 2, (im.height - w) // 2, (im.width + w) // 2, (im.height + w) // 2)).resize((s, s), Image.LANCZOS)
    mk = Image.new('L', (s, s), 0); ImageDraw.Draw(mk).ellipse((0, 0, s - 1, s - 1), fill=255)
    out = Image.new('RGBA', (s, s)); out.paste(im, (0, 0), mk)
    ImageDraw.Draw(out).ellipse((0, 0, s - 1, s - 1), outline=ALTIN + (255,), width=4)
    return out


_MASTER = re.compile(r'(^|[^\w])master(?:ları|leri|lar|ler)?(?!\w)', re.I)


def takim_adi(kisa, ad):
    """Puan durumundaki kural (lib/core/utils/team_name.dart shortTeamName): teams.short_name
    varsa o; yoksa "Master/Masterler/Masterlar" atılır, Spor Kulübü → SK, Futbol Kulübü → FK."""
    if (kisa or '').strip():
        return kisa.strip()
    o = (ad or '').strip()
    s = _MASTER.sub(lambda m: m.group(1) + ' ', o)
    s = re.sub('Spor Kulübü', 'SK', s, flags=re.I)
    s = re.sub('Futbol Kulübü', 'FK', s, flags=re.I)
    s = re.sub(r'\s+', ' ', s).strip()
    return s or o


def _ctext(d, y, t, fo, fill, cx=W / 2):
    w = d.textlength(t, font=fo)
    d.text((cx - w / 2, y), t, font=fo, fill=fill)


def bant(k, sp, logos, out):
    """Alt bant, iki satır: [TÜR] 11'  (logo) Oyuncu [/ ASİST Ad]  /  (logo) Ev 1-0 Dep (logo).
    Asist varsa golcünün altında küçük satır (tasarım B, 2026-12-25); bant biraz yükselir."""
    im = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    renk = RENK.get(k['tur'], RENK['ŞUT'])
    f_tur, f_dk = font('BarlowCondensed-ExtraBold.ttf', 46), font('BarlowCondensed-ExtraBold.ttf', 64)
    f_y, f_alt = font('Barlow-SemiBold.ttf', 46), font('Barlow-SemiBold.ttf', 36)
    tur, yazi = k['tur'], k.get('yazi') or ''
    alt = k.get('alt') or ''
    skor = None
    if not alt and k.get('skor'):                         # golde 2. satır parça parça: atanın rakamı kutuda
        h_, a_ = (k['skor'].replace(' ', '').split('-') + [''])[:2]
        skor = [('L', 'home'), (sp['home'] + '  ', 0), (h_, 2 if k.get('taraf') == 'home' else 1), (' - ', 1),
                (a_, 2 if k.get('taraf') == 'away' else 1), ('  ' + sp['away'], 0), ('L', 'away')]
        alt = ''.join(t for t, tip in skor if t != 'L')
    lg = logos.get(k.get('taraf'))
    dk = f"{k['dk']}'"
    tw, dkw = d.textlength(tur, font=f_tur), d.textlength(dk, font=f_dk)
    yw, aw = (d.textlength(yazi, font=f_y) if yazi else 0), (d.textlength(alt, font=f_alt) if alt else 0)
    if skor:
        f_s = font('BarlowCondensed-ExtraBold.ttf', 44)
        aw = sum((LG + 12 if logos.get(tip) else 0) if t == 'L' else
                 d.textlength(t, font=f_alt if tip == 0 else f_s) + (22 if tip == 2 else 0) for t, tip in skor)
    ast = k.get('asist') or ''
    f_at, f_as = font('BarlowCondensed-ExtraBold.ttf', 30), font('Barlow-SemiBold.ttf', 32)
    ew = d.textlength('ASİST', font=f_at) + 20
    if ast:
        yw = max(yw, ew + 12 + d.textlength(ast, font=f_as))
    # Güvenli alan (2026-12-26): uygulama yatayda ekranı doldurunca üstten/alttan %10, tablette yanlardan
    # %5 kesilebilir; bant bu sınırların içinde kalır.
    x0, h1, h2 = 120, (124 if ast else 96), (62 if alt else 0)
    h = h1 + h2
    y0 = H - 120 - h
    sol = int(tw + 56)
    bw = int(sol + 24 + max(dkw + 24 + (86 if lg else 0) + yw, aw) + 40)
    im.alpha_composite(Image.new('RGBA', (bw, h), (11, 18, 32, 215)), (x0, y0))
    im.alpha_composite(Image.new('RGBA', (sol, h), renk + (255,)), (x0, y0))
    d.text((x0 + 28, y0 + (h - 56) // 2), tur, font=f_tur, fill=(255, 255, 255, 255) if k['tur'] == 'KIRMIZI KART'
           else (11, 18, 32, 255))
    x = x0 + sol + 24
    d.text((x, y0 + 8 + (h1 - 96) // 2), dk, font=f_dk, fill=(255, 255, 255, 255))
    x += dkw + 24
    if lg:
        l = lg.copy(); l.thumbnail((68, 68), Image.LANCZOS)
        im.alpha_composite(l, (int(x), y0 + (h1 - l.height) // 2)); x += 86
    if yazi and ast:
        d.text((x, y0 + 8), yazi, font=f_y, fill=(255, 255, 255, 255))
        d.rounded_rectangle((x, y0 + 72, x + ew, y0 + 108), radius=6, outline=renk + (255,), width=2)
        d.text((x + 10, y0 + 73), 'ASİST', font=f_at, fill=renk + (255,))
        d.text((x + ew + 12, y0 + 70), ast, font=f_as, fill=(220, 226, 236, 255))
    elif yazi:
        d.text((x, y0 + 22), yazi, font=f_y, fill=(255, 255, 255, 255))
    if alt:
        im.alpha_composite(Image.new('RGBA', (bw - sol, 2), (255, 255, 255, 40)), (x0 + sol, y0 + h1 - 1))
        if not skor:
            d.text((x0 + sol + 24, y0 + h1 + 8), alt, font=f_alt, fill=ALTIN + (255,))
        else:
            f_s = font('BarlowCondensed-ExtraBold.ttf', 44)
            x = x0 + sol + 24
            for t, tip in skor:
                if t == 'L':                               # takım logosu (adın yanında)
                    if logos.get(tip):
                        l = logos[tip].copy(); l.thumbnail((LG, LG), Image.LANCZOS)
                        im.alpha_composite(l, (int(x) + (LG - l.width) // 2, y0 + h1 + (h2 - l.height) // 2))
                        x += LG + 12
                elif tip == 2:                               # golü atan takımın rakamı: altın kutu, koyu yazı
                    tw2 = d.textlength(t, font=f_s)
                    d.rounded_rectangle((x - 2, y0 + h1 + 8, x + tw2 + 18, y0 + h1 + 54), radius=8, fill=renk + (255,))
                    d.text((x + 8, y0 + h1 + 4), t, font=f_s, fill=(11, 18, 32, 255)); x += tw2 + 22
                elif tip == 1:
                    d.text((x, y0 + h1 + 4), t, font=f_s, fill=(255, 255, 255, 255)); x += d.textlength(t, font=f_s)
                else:
                    d.text((x, y0 + h1 + 8), t, font=f_alt, fill=ALTIN + (255,)); x += d.textlength(t, font=f_alt)
    im.save(out)


def filigran(out):
    """Kesitler boyunca sağ altta sabit: Lig Masası logosu + adı."""
    im = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    lm, fo = _logo(APP_LOGO, 76), font('BarlowCondensed-ExtraBold.ttf', 44)
    t = 'LİG MASASI'
    tw = d.textlength(t, font=fo)
    x = int(W - 120 - tw - 14 - lm.width); y = H - 124 - lm.height   # güvenli alan (bant gibi)
    pill = Image.new('RGBA', (int(lm.width + 14 + tw + 34), lm.height + 12), (0, 0, 0, 0))
    ImageDraw.Draw(pill).rounded_rectangle((0, 0, pill.width - 1, pill.height - 1), radius=(lm.height + 12) // 2,
                                           fill=(8, 12, 24, 150))
    im.alpha_composite(pill, (x - 6, y - 6))
    im.alpha_composite(lm, (x, y))
    d.text((x + lm.width + 14, y + (lm.height - 52) // 2), t, font=fo, fill=(255, 255, 255, 235))
    im.save(out)


def kart(sp, logos, out, tip, arka=None, katmanlar=None):
    """Giriş (maç kartı), devre ('2. YARI') ve kapanış (Lig Masası) kartları."""
    if arka is not None:
        im = arka.convert('RGB').resize((W, H)).filter(ImageFilter.GaussianBlur(28)).convert('RGBA')
        im.alpha_composite(Image.new('RGBA', (W, H), (8, 12, 24, 170)))
    else:
        im = Image.new('RGBA', (W, H), (8, 12, 24, 255))
    d = ImageDraw.Draw(im)
    if tip == 'giris':
        # İki katman (giriş animasyonu): üst = logo + "LİG MASASI" / "MAÇ ÖZETİNİ SUNAR";
        # alt = turnuva, tarih · saat, takımlar, skor, "MAÇ ÖZETİ" (müzikteki vuruşla gelir).
        arka_im = im.copy()
        u = Image.new('RGBA', (W, H), (0, 0, 0, 0)); du = ImageDraw.Draw(u)
        a = Image.new('RGBA', (W, H), (0, 0, 0, 0)); da = ImageDraw.Draw(a)
        lm = _logo(APP_LOGO, 150)
        f1, f2 = font('BarlowCondensed-ExtraBold.ttf', 104), font('Barlow-SemiBold.ttf', 40)
        alt = 'MAÇ ÖZETİNİ SUNAR'
        w1, w2 = du.textlength('LİG MASASI', font=f1), du.textlength(alt, font=f2) + 4 * (len(alt) - 1)
        x = int((W - (lm.width + 32 + max(w1, w2))) / 2); tx = x + lm.width + 32
        # Güvenli alan: üst grup 80 px aşağıda, alt grup sıkıştırıldı (üstten/alttan %10 kesimde görünür kalır).
        u.alpha_composite(lm, (x, 120))
        du.text((tx, 114), 'LİG MASASI', font=f1, fill=ALTIN + (255,))
        cx = tx
        for ch in alt:                                   # harf aralıklı
            du.text((cx, 226), ch, font=f2, fill=(255, 255, 255, 235)); cx += du.textlength(ch, font=f2) + 4
        u.alpha_composite(Image.new('RGBA', (560, 3), ALTIN + (200,)), ((W - 560) // 2, 300))
        yy = sp.get('yayinci') or {}
        if yy.get('ad'):                                 # sağ üst: maçın yayıncısı (logo + "CANLI YAYIN" + ad)
            ya, fy1, fy2 = logos.get('yayinci'), font('Barlow-SemiBold.ttf', 30), font('BarlowCondensed-ExtraBold.ttf', 50)
            ad = yy['ad'].upper()
            lw = (ya.width + 20) if ya else 0
            yx = int(W - 120 - lw - max(du.textlength('CANLI YAYIN', font=fy1), du.textlength(ad, font=fy2)))
            if ya:
                u.alpha_composite(ya, (yx, 140))
            du.text((yx + lw, 138), 'CANLI YAYIN', font=fy1, fill=(200, 210, 225, 255))
            du.text((yx + lw, 166), ad, font=fy2, fill=(255, 255, 255, 255))
        if logos.get('league'):
            l = logos['league'].copy(); l.thumbnail((96, 96), Image.LANCZOS)
            lw = l.width + 20 + da.textlength((sp.get('league') or '').upper(), font=font('Barlow-SemiBold.ttf', 40))
            a.alpha_composite(l, (int((W - lw) / 2), 322))
            da.text((int((W - lw) / 2) + l.width + 20, 322 + (l.height - 48) // 2), (sp.get('league') or '').upper(),
                    font=font('Barlow-SemiBold.ttf', 40), fill=(200, 210, 225, 255))
        else:
            _ctext(da, 342, (sp.get('league') or '').upper(), font('Barlow-SemiBold.ttf', 40), (200, 210, 225, 255))
        for side, cx in (('home', W / 2 - 520), ('away', W / 2 + 520)):
            if logos.get(side):
                l = logos[side]; a.alpha_composite(l, (int(cx - l.width / 2), 440))
            _ctext(da, 716, sp[side].upper(), font('BarlowCondensed-ExtraBold.ttf', 70), (255, 255, 255, 255), cx)
        _ctext(da, 460, f"{sp['score'][0]}  -  {sp['score'][1]}", font('BarlowCondensed-ExtraBold.ttf', 220), (255, 255, 255, 255))
        _ctext(da, 812, 'MAÇ ÖZETİ', font('BarlowCondensed-ExtraBold.ttf', 76), (245, 183, 0, 255))
        zaman = '  ·  '.join(x for x in (sp.get('date'), sp.get('saat')) if x)
        if zaman:                                        # tarih · saat başlığın altında
            _ctext(da, 896, zaman, font('Barlow-SemiBold.ttf', 44), (200, 210, 225, 255))
        im.alpha_composite(u); im.alpha_composite(a)
        if katmanlar is not None:
            for k, x in (('arka', arka_im.convert('RGB')), ('ust', u), ('alt', a)):
                katmanlar[k] = out[:-4] + f'_{k}.png'
                x.save(katmanlar[k])
    elif tip == 'devre':
        _ctext(d, 440, '2. YARI', font('BarlowCondensed-ExtraBold.ttf', 160), (255, 255, 255, 255))
    else:
        # Kapanış: üstte Lig Masası logosu + adı; altta sonuç — takım logoları, altlarında adları, ortada skor.
        lm = _logo(APP_LOGO, 200)
        im.alpha_composite(lm, ((W - lm.width) // 2, 130))   # güvenli alan
        _ctext(d, 340, 'LİG MASASI', font('BarlowCondensed-ExtraBold.ttf', 96), ALTIN + (255,))
        im.alpha_composite(Image.new('RGBA', (560, 3), ALTIN + (200,)), ((W - 560) // 2, 452))
        _ctext(d, 480, 'MAÇ SONUCU', font('Barlow-SemiBold.ttf', 38), (200, 210, 225, 255))
        for side, cx in (('home', W / 2 - 480), ('away', W / 2 + 480)):
            if logos.get(side):
                l = logos[side].copy(); l.thumbnail((220, 220), Image.LANCZOS)
                im.alpha_composite(l, (int(cx - l.width / 2), 580 + (220 - l.height) // 2))
            _ctext(d, 812, sp[side].upper(), font('BarlowCondensed-ExtraBold.ttf', 62), (255, 255, 255, 255), cx)
        _ctext(d, 580, f"{sp['score'][0]}  -  {sp['score'][1]}", font('BarlowCondensed-ExtraBold.ttf', 200),
               (255, 255, 255, 255))
    im.convert('RGB').save(out)


def _kare(src, t, out):
    _run([FF, '-v', 'error', '-y', '-ss', f'{t:.2f}', '-i', src, '-frames:v', '1', out])
    return Image.open(out)


GIRIS_SURE, GIRIS_VURUS = 5.0, 2.2      # giriş animasyonu: maç kartı müzikteki vuruşla gelir


def giris_muzik(sp, out_wav):
    """Önce turnuvanın Drive'daki müziği (ozet_muzigi), yoksa standart üretilen müzik. Dönen: (wav, süre, vuruş)."""
    import ozet_muzigi
    m = ozet_muzigi.turnuva_muzigi(sp.get('league'), out_wav)
    if m:
        return m
    import giris_muzigi
    return giris_muzigi.uret(GIRIS_SURE, GIRIS_VURUS, out_wav, sp.get('muzik', 'stadyum')), GIRIS_SURE, GIRIS_VURUS


def _parca_giris(k, sure, vurus, wav, out):
    """Giriş animasyonu + müzik: siyahtan açılır, üst yazı süzülür, vuruşta maç kartı gelir."""
    _run([FF, '-v', 'error', '-y', '-loop', '1', '-t', f'{sure}', '-i', k['arka'],
          '-loop', '1', '-t', f'{sure}', '-i', k['ust'], '-loop', '1', '-t', f'{sure}', '-i', k['alt'], '-i', wav,
          '-filter_complex',
          f'[0:v]scale={W}:{H},fps={FPS},format=yuv420p,setsar=1,fade=t=in:st=0:d=0.4[b];'
          f'[1:v]fps={FPS},format=rgba,fade=t=in:st=0.25:d=0.5:alpha=1[u];'
          f'[2:v]fps={FPS},format=rgba,fade=t=in:st={vurus - 0.05:.2f}:d=0.3:alpha=1[a];'
          '[b][u]overlay=0:0[bu];[bu][a]overlay=0:0,format=yuv420p[v];'
          '[3:a]aresample=48000,aformat=channel_layouts=stereo[m]',
          '-map', '[v]', '-map', '[m]', '-t', f'{sure}', '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18',
          '-c:a', 'aac', '-b:a', '192k', out])


def _parca_kart(png, sure, out):
    _run([FF, '-v', 'error', '-y', '-loop', '1', '-t', f'{sure}', '-i', png,
          '-f', 'lavfi', '-t', f'{sure}', '-i', 'anullsrc=r=48000:cl=stereo',
          '-vf', f'scale={W}:{H},fps={FPS},format=yuv420p,setsar=1', '-c:v', 'libx264', '-preset', 'veryfast',
          '-crf', '18', '-c:a', 'aac', '-b:a', '192k', '-shortest', out])


def _parca_kesit(src, k, band_png, wm_png, out):
    dur = round(k['e'] - k['s'], 2)
    bas = min(k.get('band_at', 0.5), max(0.5, dur - 3))   # golde bant gol anından sonra (önceden söylemesin)
    # Yayıncının "GOAL!" yazısı golden ~1 sn sonra sağ alta gelir: sabit logo gol anında söner.
    wm_son = f",fade=t=out:st={max(0.0, k['band_at'] - 0.8):.2f}:d=0.4:alpha=1" if k['tur'] == 'GOL' and k.get('band_at') else ''
    _run([FF, '-v', 'error', '-y', '-ss', f"{k['s']:.2f}", '-t', f'{dur}', '-i', src,
          '-loop', '1', '-t', f'{dur}', '-i', band_png, '-loop', '1', '-t', f'{dur}', '-i', wm_png, '-filter_complex',
          f'[0:v]scale={W}:{H}:flags=lanczos,fps={FPS},format=yuv420p,setsar=1[v];'
          f'[1:v]format=rgba,fade=t=in:st={bas:.2f}:d=0.4:alpha=1,fade=t=out:st={min(bas + 5, dur - 1):.2f}:d=0.5:alpha=1[b];'
          f"[2:v]format=rgba{wm_son}[w];[v][w]overlay=0:0:shortest=1[vw];"
          '[vw][b]overlay=0:0:shortest=1,format=yuv420p[ov];'
          '[0:a]aresample=48000,aformat=channel_layouts=stereo[a]',
          '-map', '[ov]', '-map', '[a]', '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18',
          '-c:a', 'aac', '-b:a', '192k', out])
    return dur


def ozet(sp, out):
    with tempfile.TemporaryDirectory() as tmp:
        logos = {}
        for key, url, size in (('league', sp.get('league_logo'), 150), ('home', sp.get('home_logo'), 260),
                               ('away', sp.get('away_logo'), 260)):
            p = fetch(url, os.path.join(tmp, f'{key}.png'))
            logos[key] = _logo(p, size)
        if (sp.get('yayinci') or {}).get('logo'):
            p = fetch(sp['yayinci']['logo'], os.path.join(tmp, 'yayinci.img'))
            logos['yayinci'] = _yuvarlak(p, 72) if p else None
        ks = sorted(sp['kesitler'], key=lambda k: k['s'])
        parca = []                        # (dosya, süre, buraya girerken geçiş)
        ilk = _kare(sp['src'], ks[0]['s'] + 3, os.path.join(tmp, 'ilk.png'))
        kat = {}
        kart(sp, logos, os.path.join(tmp, 'giris.png'), 'giris', ilk, kat)
        wav, gsure, vurus = giris_muzik(sp, os.path.join(tmp, 'giris.wav'))
        _parca_giris(kat, gsure, vurus, wav, os.path.join(tmp, 'p_giris.mp4'))
        parca.append((os.path.join(tmp, 'p_giris.mp4'), gsure, None))
        devre = False
        wm = os.path.join(tmp, 'filigran.png'); filigran(wm)
        for i, k in enumerate(ks):
            if sp.get('half_at') and not devre and k['s'] >= sp['half_at']:
                devre = True
                kart(sp, logos, os.path.join(tmp, 'devre.png'), 'devre', _kare(sp['src'], k['s'] + 3, os.path.join(tmp, 'dk.png')))
                _parca_kart(os.path.join(tmp, 'devre.png'), 2.2, os.path.join(tmp, 'p_devre.mp4'))
                parca.append((os.path.join(tmp, 'p_devre.mp4'), 2.2, 'fadeblack'))
            b = os.path.join(tmp, f'b{i}.png'); bant(k, sp, logos, b)
            p = os.path.join(tmp, f'p{i:02d}.mp4')
            dur = _parca_kesit(sp['src'], k, b, wm, p)
            gecis = 'fadeblack' if parca[-1][2] is None or parca[-1][0].endswith('p_devre.mp4') else \
                ('fadewhite' if k['tur'] == 'GOL' else 'fade')
            parca.append((p, dur, gecis))
        kart(sp, logos, os.path.join(tmp, 'son.png'), 'son')
        _parca_kart(os.path.join(tmp, 'son.png'), 3.5, os.path.join(tmp, 'p_son.mp4'))
        parca.append((os.path.join(tmp, 'p_son.mp4'), 3.5, 'fadeblack'))
        # xfade zinciri: her geçiş bir öncekiyle XF sn örtüşür.
        ins, fc, t = [], [], 0.0
        for i, (p, d, _) in enumerate(parca):
            ins += ['-i', p]
        vprev, aprev, t = '0:v', '0:a', parca[0][1]
        for i in range(1, len(parca)):
            p, d, g = parca[i]
            off = t - XF
            fc.append(f'[{vprev}][{i}:v]xfade=transition={g}:duration={XF}:offset={off:.3f}[v{i}]')
            fc.append(f'[{aprev}][{i}:a]acrossfade=d={XF}:c1=tri:c2=tri[a{i}]')
            vprev, aprev, t = f'v{i}', f'a{i}', t + d - XF
        n = len(parca) - 1
        _run([FF, '-v', 'error', '-y', *ins, '-filter_complex', ';'.join(fc),
              '-map', f'[v{n}]', '-map', f'[a{n}]', '-c:v', 'libx264', '-preset', 'medium', '-crf', '20',
              '-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart', out])
        return round(t, 1)


# --- spec: veritabanından (onaylı goller + onaylı önemli anlar) -------------------------
TUR = {'save': 'KURTARIŞ', 'post': 'DİREK', 'miss': 'ŞUT', 'red': 'KIRMIZI KART', 'penalty': 'ŞUT'}


def _pencere(gec, t, sonra, uzun):
    """t anı çevresinde kesit: tekrar geçişinden önce biter, önceki tekrardan sonra başlar."""
    e = t + sonra
    nx = [x for x in gec if x > t - 3]
    if nx:
        e = min(e, nx[0] - 0.5)
    s = e - uzun
    pv = [x for x in gec if x < e - 3]
    if pv:
        s = max(s, pv[-1] + 1.5)
    return round(s, 1), round(e, 1)


def spec_olustur(match_id, src, klasor, log=print, onek=''):
    """Maçın özet spec'i: goller (gol bulma modeliyle gol anı) + onaylı önemli anlar
    (yerel modelin kayıtlı penceresi ya da kesit başı + 10 sn). YouTube'a gidilmez."""
    import goal_clips as g
    import fast_scan as fs
    import gol_bulma_modeli as gbm
    import onemli_anlar_bul_model as oabm
    from gol_bulma_modeli import sinyal
    from gol_bulma_modeli.model import Mac
    m = json.loads(g.psql(f"""
select row_to_json(x) from (
  select m.id, m.home_team_id, m.away_team_id, th.name as home, th.short_name as home_short,
         ta.name as away, ta.short_name as away_short, th.logo_url as home_logo, ta.logo_url as away_logo, l.name as league, l.logo_url as league_logo,
         coalesce(to_char(m.kickoff_at at time zone 'Europe/Istanbul', 'DD.MM.YYYY'), to_char(m.match_date, 'DD.MM.YYYY')) as date,
         left(m.match_time, 5) as saat, m.home_score, m.away_score,
         j.second_half_sec as sh,
         (select json_build_object('ad', c.name, 'logo', c.avatar_url) from public.match_media_crew w
            join public.media_credits c on c.id = w.credit_id
           where w.match_id = m.id and c.kind = 'broadcast' and c.is_active
           order by w.created_at limit 1) as yayinci_mac,
         (select json_build_object('ad', c.name, 'logo', c.avatar_url) from public.league_media_credits lc
            join public.media_credits c on c.id = lc.credit_id
           where lc.league_id = l.id and lc.kind = 'broadcast' and lc.is_default and c.is_active
           limit 1) as yayinci_lig
    from public.matches m join public.teams th on th.id = m.home_team_id
    join public.teams ta on ta.id = m.away_team_id
    join public.seasons s on s.id = m.season_id join public.leagues l on l.id = s.league_id
    left join public.match_highlight_jobs j on j.match_id = m.id
   where m.id = {g.q(match_id)}) x"""))
    m['home_ad'], m['away_ad'] = takim_adi(m['home_short'], m['home']), takim_adi(m['away_short'], m['away'])
    mac = Mac(sinyal.hazirla(src, klasor, onek))
    gec = sorted(mac.gec)
    taraf = {m['home_team_id']: 'home', m['away_team_id']: 'away'}
    ks = []
    # Goller: girilen olaylar (dakika + takım) → gol anı
    goller = fs._goals(m['id'], m['home_team_id'], m['home'], m['away'])
    ev_mi = [(gl['team_id'] == m['home_team_id']) != bool(gl['own']) for gl in goller]
    girdi = [{'dk': int(gl['minute']) + int(gl['added'] or 0), 'taraf': 'ev' if e else 'dep'}
             for gl, e in zip(goller, ev_mi)]
    # 2026-12-24 (kullanıcı): özet golleri YENİDEN HESAPLAMAZ, onaylı gol kesitinin penceresini
    # kullanır (00:42 özeti modelin ara sürümüyle 26'/53' yanlış kesmişti; kesitler doğruydu).
    # Pencere: gol bulma modelinin kayıtlı ondalıklı penceresi, yoksa kesitin start/end saniyesi.
    kesit = {c['ev']: c for c in json.loads(g.psql(f"""
select coalesce(json_agg(x), '[]') from (
  select distinct on (c.match_event_id) c.match_event_id as ev, c.start_sec, c.end_sec
    from public.match_clips c
   where c.match_id = {g.q(m['id'])} and c.kind = 'goal' and c.status = 'approved'
     and c.match_event_id is not null and c.start_sec is not null and c.end_sec > c.start_sec
   order by c.match_event_id, c.created_at desc) x""") or '[]')}
    kayit = {}
    if os.path.exists(gbm.kayit_yolu(m['id'])):
        kayit = json.load(open(gbm.kayit_yolu(m['id'])))
    gl_t = []
    for gl, e in zip(goller, ev_mi):
        c = kesit.get(gl['id'])
        if not c:
            log('özet: onaylı gol kesiti yok, atlandı:', gl['minute'], gl['player'])
            continue
        s, en = kayit.get(str(c['start_sec'])) or (c['start_sec'], c['end_sec'])
        t = min(s + 12, en - 6)                           # kesit golden ~12 sn önce başlar
        gl_t.append((t, gl, e, round(s, 1), round(en, 1)))
    # Golle gelen skor bütün gollerin sırasıyla (2026-12-31 "Yine De Hazırla": videosu olmayan gol özete
    # girmez ama sonraki gollerin skoru gerçek kalır: 2-0'dan sonraki gol 4-0 yazar).
    skor, h, a = {}, 0, 0
    for gl, e in zip(goller, ev_mi):
        h, a = (h + 1, a) if e else (h, a + 1)
        skor[gl['id']] = f'{h}-{a}'
    for t, gl, e, s, en in sorted(gl_t, key=lambda x: x[0]):
        dk = int(gl['minute']) + int(gl['added'] or 0)
        ks.append({'s': s, 'e': en, 'tur': 'GOL', 'dk': dk, 'skor': skor[gl['id']], 'taraf': 'home' if e else 'away',
                   'yazi': (gl['player'] or '') + (' (k.k.)' if gl['own'] else ''),
                   'asist': None if gl['own'] else gl.get('assist'), 'band_at': round(t - s + 1, 1)})
    # Onaylı önemli anlar
    anlar = json.loads(g.psql(f"""
select coalesce(json_agg(x order by x.start_sec), '[]') from (
  select k.id, k.kind, k.start_sec, k.end_sec, coalesce(k.minute, 0) + coalesce(k.added_minute, 0) as dk, k.team_id,
         trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')) as oyuncu
    from public.match_clips k left join public.players p on p.id = k.player_id
   where k.match_id = {g.q(m['id'])} and k.kind <> 'goal' and k.status = 'approved') x""") or '[]')
    yerel = {}
    if os.path.exists(oabm.kayit_yolu(m['id'])):
        yerel = json.load(open(oabm.kayit_yolu(m['id'])))
    for k in anlar:
        tur = TUR.get(k['kind'], 'ŞUT')
        if str(k['start_sec']) in yerel:
            s, en = yerel[str(k['start_sec'])]
        else:
            t = k['start_sec'] + 10
            s, en = _pencere(gec, t, 14, 26) if tur == 'KIRMIZI KART' else _pencere(gec, t, 3.2, 14)
        ayni = [x for x in ks if x['tur'] == tur == 'KIRMIZI KART' and abs(x['s'] - s) < 5]
        if ayni:                                          # aynı pozisyonda ikinci kırmızı kart
            ayni[0]['yazi'] += '  ·  ' + k['oyuncu']
            ayni[0]['ids'].append(k['id'])
            ayni[0].pop('taraf', None)
            continue
        if any(x['s'] < en - 3 and s + 3 < x['e'] for x in ks):
            continue                                      # golle / başka anla örtüşüyor
        ks.append({'s': s, 'e': en, 'tur': tur, 'dk': k['dk'], 'yazi': k['oyuncu'] or '',
                   'taraf': taraf.get(k['team_id']), 'ids': [k['id']]})   # ids: onay ekranında "çıkar"
    return {'src': src, 'home': m['home_ad'], 'away': m['away_ad'], 'home_logo': m['home_logo'],
            'away_logo': m['away_logo'], 'league': m['league'], 'league_logo': m['league_logo'],
            'date': m['date'], 'saat': m['saat'], 'score': [m['home_score'], m['away_score']],
            'half_at': m['sh'], 'yayinci': m.get('yayinci_mac') or m.get('yayinci_lig'), 'kesitler': sorted(ks, key=lambda x: x['s'])}


# --- üretim: onaylı akış (2026-12-22, kullanıcı) ------------------------------------------
# Biten maçın özeti hazırlanır → match_summaries 'pending' (kullanıcıya görünmez) + bildirim
# (admin, kurucu başkan, bölge sorumlusu). Yönetim Paneli'nde onaylanır ya da çıkarılan anlarla
# 'regenerate' → burada yeniden hazırlanır. launchd com.ligmasasi.mac-ozeti (10 dk), tek iş.
OZET_DIR = os.path.expanduser('~/Library/Application Support/LigMasasi/ozetler')
OZET_YOK = os.path.join(OZET_DIR, 'ozet_yok.txt')   # özeti çıkarılmayacak maçlar (satır başına kimlik, '#' açıklama)


def _ozet_yok():
    try:
        return {x.split('#', 1)[0].strip() for x in open(OZET_YOK)} - {''}
    except OSError:
        return set()


BEKLE_SAAT = 12            # önemli an taraması en çok bu kadar beklenir (takılırsa özet anlarsız; 2026-12-26)
DENEME = 3
ADAY_SQL = """
select coalesce(json_agg(x), '[]') from (
  select m.id, j.video_id, s.status as ozet, extract(epoch from now() - j.finished_at) as yas,
         (select count(*) from public.match_clips c where c.match_id = m.id and c.kind <> 'goal'
             and c.source = 'ai' and c.status = 'pending'
             -- 2026-12-26: Belirsiz işaretlenen an özeti bekletmez (yayına / özete girmez)
             and c.review_label is distinct from 'unsure')
         -- 2026-12-27 (kullanıcı): admin / yetkili onayı olmadan özet başlamaz. Onay bekleyen
         -- GOL kesiti de bekletir (GOP-BMR özeti 01:14'te goller onaysızken golsüz hazırlanmıştı).
         + (select count(*) from public.match_clips c where c.match_id = m.id and c.kind = 'goal'
             and c.status = 'pending') as bekleyen,
         -- 2026-12-31 (kullanıcı, Özeti Hazırla akışı): videosu olmayan gol de bekletir (yetkili panelde
         -- "Eksik Golü Bul" ya da yayın kaynaklıysa "Yine De Hazırla" seçer).
         (select count(*) from public.match_events e where e.match_id = m.id and e.event_type = 'goal'
             and not exists (select 1 from public.match_clips c where c.match_event_id = e.id
                              and c.kind = 'goal' and c.status <> 'rejected')) as eksik,
         -- "Yine De Hazırla" (match_summary_prepare_anyway): onay / eksik / an taraması beklenmez.
         r.force_at is not null as zorla
    from public.match_highlight_jobs j
    join public.matches m on m.id = j.match_id
    left join public.match_summaries s on s.match_id = m.id
    left join public.match_summary_requests r on r.match_id = m.id
   where j.status = 'done' and j.stream_deleted_at is null
     and (j.finished_at > now() - interval '3 days' or r.force_at > now() - interval '2 days')
     and m.status = 'finished' and not public.is_demo_league(m.league_id)
     and (s.match_id is null or s.status = 'regenerate')
   order by r.force_at is not null desc, (s.status = 'regenerate') desc nulls last, j.finished_at) x
"""


def _sil_depo(urls):
    import urllib.request
    import goal_clips as g
    mark = '/object/public/clips/'
    keys = [u.split(mark, 1)[1].split('?', 1)[0] for u in urls if u and mark in u]
    keys = [k for k in keys if k.startswith('summaries/')]
    if keys:
        urllib.request.urlopen(urllib.request.Request(
            f'{g.SUPABASE_URL}/storage/v1/object/clips', method='DELETE', data=json.dumps({'prefixes': keys}).encode(),
            headers={'apikey': g.anon_key(), 'Authorization': f'Bearer {g.admin_token()}',
                     'Content-Type': 'application/json'})).read()
        g.r2.delete(keys, log=g.log)


def _hata(mid, metin, log):
    """Deneme sayacı (yerel); DENEME kez olmazsa satır hata metniyle onay ekranına düşer."""
    import goal_clips as g
    p = os.path.join(OZET_DIR, f'{mid}.hata')
    n = (int(open(p).read() or 0) if os.path.exists(p) else 0) + 1
    open(p, 'w').write(str(n))
    log(f'maç özeti hazırlanamadı ({n}/{DENEME}):', metin[-300:])
    if n >= DENEME:
        g.psql(f"""insert into public.match_summaries (match_id, status, error) values ({g.q(mid)}, 'pending', {g.q(metin[-300:])})
 on conflict (match_id) do update set status = 'pending', error = excluded.error, updated_at = now()""")


def hazirla(mid, vid, src, log=print, bildir=True):
    """Özeti hazırlar (1080p ana kopya Mac'te kalır: YouTube'a yüklenecek), 720p inceleme kopyasını
    depoya yükler, satırı 'pending' yapar ve bildirim gönderir."""
    import goal_clips as g
    import fast_scan as fs
    os.makedirs(OZET_DIR, exist_ok=True)
    out = os.path.join(OZET_DIR, f'{mid}.mp4')
    sp = spec_olustur(mid, src, os.path.join(fs._dir(vid), 'gol_bulma_modeli'), log)
    if not sp['kesitler']:
        raise RuntimeError('özete girecek gol ya da onaylı an yok')
    json.dump(sp, open(out[:-4] + '.json', 'w'), ensure_ascii=False, indent=1)
    sure = ozet(sp, out)
    kucuk = out[:-4] + '_720.mp4'
    vb = int(min(2500, 44 * 8 * 1024 / max(sure, 1) - 128))     # tek parça yükleme sınırı 50 MB
    _run([FF, '-v', 'error', '-y', '-i', out, '-vf', 'scale=1280:-2,format=yuv420p', '-c:v', 'libx264', '-profile:v', 'high', '-preset', 'medium',
          '-b:v', f'{vb}k', '-maxrate', f'{int(vb * 1.2)}k', '-bufsize', f'{vb * 2}k', '-c:a', 'aac', '-b:a', '128k',
          '-movflags', '+faststart', kucuk])
    url = g.upload(kucuk, f'summaries/{mid}_{int(time.time())}.mp4')
    os.remove(kucuk)
    eski = g.psql(f"select video_url from public.match_summaries where match_id = {g.q(mid)}")
    items = [{'tur': k['tur'], 'dk': k.get('dk'), 'yazi': k.get('yazi') or '', 'skor': k.get('skor'),
              'ids': k.get('ids') or []} for k in sp['kesitler']]
    g.psql(f"""insert into public.match_summaries (match_id, status, video_url, duration_sec, items, error)
 values ({g.q(mid)}, 'pending', {g.q(url)}, {round(sure, 1)}, {g.q(json.dumps(items, ensure_ascii=False))}::jsonb, null)
 on conflict (match_id) do update set status = 'pending', video_url = excluded.video_url,
   duration_sec = excluded.duration_sec, items = excluded.items, error = null, updated_at = now()""")
    if eski and eski != url:
        try:
            _sil_depo([eski])
        except Exception as e:
            log('eski inceleme kopyası silinemedi:', str(e)[-150:])
    try:
        if not bildir:
            raise RuntimeError('bildirim kapalı (deneme)')
        g.psql(f"select public.match_summary_notify({g.q(mid)})")
        n_gol = sum(1 for k in sp['kesitler'] if k['tur'] == 'GOL')
        g.psql("select public.telegram_notify(array(select user_id from public.admins where user_id is not null), "
               + g.q(f"🎬 Maç özeti onay bekliyor\n{sp['home']} {sp['score'][0]}-{sp['score'][1]} {sp['away']}\n"
                     f"{int(sure // 60)}:{int(sure % 60):02d} · {n_gol} gol · {len(items) - n_gol} an. "
                     "Yönetim Paneli › Bekleyen Onaylar › Maç özeti onayı") + ")")
    except Exception as e:
        log('özet bildirimi gönderilemedi:', str(e)[-200:])
    p = os.path.join(OZET_DIR, f'{mid}.hata')
    if os.path.exists(p):
        os.remove(p)
    log(f"maç özeti hazır: {sp['home']} - {sp['away']} · {sure:.0f} sn · {len(items)} kesit → onay bekliyor")
    return url


YUKLE_SQL = """
select coalesce(json_agg(r), '[]') from (
  select s.match_id as id, s.video_url
  from public.match_summaries s
  where s.status = 'approved' and coalesce(s.youtube_id, '') = ''
  order by s.reviewed_at nulls last limit 3) r"""


def yukle_onaylilar(log=print):
    """Onaylanan özeti Lig Masası YouTube kanalına liste dışı yükler; kimliği yazılınca uygulamada görünür.
    YouTube günlük kotası ~6 yükleme: kota dolarsa sonraki turda yeniden dener."""
    import goal_clips as g
    import youtube_yukle as yt
    for c in json.loads(g.psql(YUKLE_SQL) or '[]'):
        mid = c['id']
        ana = os.path.join(OZET_DIR, f'{mid}.mp4')
        gecici = None
        if not os.path.exists(ana):                     # ana kopya yoksa 720p inceleme kopyası
            if not c.get('video_url'):
                continue
            import urllib.request
            gecici = os.path.join(OZET_DIR, f'{mid}_indir.mp4')
            urllib.request.urlretrieve(c['video_url'], gecici)
        sp = {}
        try:
            sp = json.load(open(ana[:-4] + '.json'))
        except Exception:
            pass
        if not sp.get('home'):
            r = json.loads(g.psql(f"""select json_build_object('home', ht.name, 'away', at.name, 'league', l.name,
  'date', to_char(m.match_date, 'DD.MM.YYYY'))
 from public.matches m join public.teams ht on ht.id = m.home_team_id join public.teams at on at.id = m.away_team_id
 left join public.leagues l on l.id = m.league_id where m.id = {g.q(mid)}""") or '{}')
            sp.update(r)
        lig = (sp.get('league') or '').strip()
        baslik = f"{sp.get('home', '')} - {sp.get('away', '')} | Maç Özeti" + (f' | {lig}' if lig else '')
        aciklama = (f"{lig} · {sp.get('date', '')}\n" if lig else '') + \
            f"{sp.get('home', '')} - {sp.get('away', '')} maç özeti.\n\nLig Masası · ligmasasi.com"
        try:
            vid, durum = yt.yukle(gecici or ana, baslik, aciklama, 'unlisted',
                                  ['Lig Masası', 'maç özeti'] + ([lig] if lig else []))
        except Exception as e:
            log('YouTube yüklemesi olmadı (sonra yeniden):', str(e)[-200:])
            return
        finally:
            if gecici and os.path.exists(gecici):
                os.remove(gecici)
        g.psql(f"select public.match_summary_set_youtube({g.q(mid)}, {g.q(vid)})")
        if durum != 'unlisted':
            log('UYARI: YouTube videoyu', durum, 'yaptı (liste dışı değil):', vid)
        for p in (ana, ana[:-4] + '.json'):
            if os.path.exists(p):
                os.remove(p)
        log(f"özet YouTube'da: {sp.get('home')} - {sp.get('away')} → https://youtu.be/{vid}")


def isle(log=print):
    """launchd: onaylananları YouTube'a yükler, sonra sıradaki bir özeti hazırlar (yeniden oluşturma önce)."""
    import fcntl
    import goal_clips as g
    import fast_scan as fs
    os.makedirs(OZET_DIR, exist_ok=True)
    kilit = open(os.path.join(OZET_DIR, '.kilit'), 'w')
    try:
        fcntl.flock(kilit, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        return
    try:
        yukle_onaylilar(log)
    except Exception as e:
        log('onaylı özet yüklemesi hata:', str(e)[-200:])
    # 2026-12-31: yetkilinin "Eksik Golü Bul" isteği (tek; bulunan gol onaya düşer, özeti bekletir).
    try:
        fs.eksik_istekleri()
    except Exception as e:
        log('eksik gol isteği hata:', str(e)[-200:])
    yok = _ozet_yok()
    for c in json.loads(g.psql(ADAY_SQL) or '[]'):
        mid = c['id']
        if mid in yok:
            continue                                   # 2026-12-27 (kullanıcı): bu maçın özeti çıkarılmaz
        hp = os.path.join(OZET_DIR, f'{mid}.hata')
        if c['ozet'] is None and os.path.exists(hp) and int(open(hp).read() or 0) >= DENEME:
            continue
        if (c['bekleyen'] or c.get('eksik')) and not c.get('zorla'):
            continue                                   # önemli anların hepsi onaylanmadan / reddedilmeden özet yok
        # 2026-12-26 (kullanıcı): önemli an TARAMASI bitmeden özet başlamaz (Sarıyer: özet 07:05,
        # anlar 07:11 geldi; tarama sürerken bekleyen an 0 görünüyordu). Tarama 3 denemede de
        # olmazsa (moments_failed) ya da gol taramasından BEKLE_SAAT geçtiyse anlarsız devam edilir.
        mt = fs._meta(c['video_id'])
        if (mt.get('moments') and not mt.get('moments_done') and not mt.get('moments_failed')
                and (c['yas'] or 0) < BEKLE_SAAT * 3600 and not c.get('zorla')):
            continue
        src = fs.scan_source(c['video_id'])
        if not src or not os.path.exists(src):
            if c['ozet'] == 'regenerate' or c.get('zorla'):
                g.psql(f"insert into public.match_summaries (match_id, status, error) values ({g.q(mid)}, 'pending', "
                       f"{g.q('Tam yayın bilgisayarda yok; özet hazırlanamadı.')}) on conflict (match_id) do update "
                       "set status = 'pending', error = excluded.error, updated_at = now()")
            continue
        try:
            hazirla(mid, c['video_id'], src, log)
        except Exception as e:
            _hata(mid, f'{type(e).__name__}: {e}', log)
        return                                         # her turda tek özet (~6 dk)


if __name__ == '__main__':
    if sys.argv[1] == '--isle':         # launchd: python mac_ozeti.py --isle
        isle(lambda *a: print(time.strftime('%H:%M:%S'), 'maç özeti:', *a, flush=True))
        sys.exit(0)
    if sys.argv[1] == '--mac':          # python mac_ozeti.py --mac <match_id> <tam_yayin.mp4> <çıktı.mp4>
        mid, src, out = sys.argv[2:5]       # [sinyal klasörü] [önek]: hazır sinyaller yeniden üretilmez
        kl = sys.argv[5] if len(sys.argv) > 5 else os.path.join(os.path.dirname(os.path.abspath(src)), 'sinyal_' + mid[:8])
        sp = spec_olustur(mid, src, kl, onek=sys.argv[6] if len(sys.argv) > 6 else '')
        json.dump(sp, open(out[:-4] + '.json', 'w'), ensure_ascii=False, indent=1)
    else:
        sp, out = json.load(open(sys.argv[1])), sys.argv[2]
    print('süre', ozet(sp, out), 'sn →', out)
