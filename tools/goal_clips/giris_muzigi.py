"""Maç özeti GİRİŞ MÜZİĞİ (kendi üretimimiz, telifsiz, 0 TL): maç önü Reels'teki ses
tasarımının (web/mac-onu renderAudio) numpy karşılığı.

Stadyum akışı (sure ≈ 5 sn, vurus = maç kartının geldiği an):
  tribün uğultusu boyunca · başta "vuuş" (logo gelir) · tom ritmi yükselir ·
  vurus anında derin vuruş (boom) + hakem düdüğü · ardından davul + akor · sonda söner
  (ilk kesitin sesiyle çapraz geçiş).
Üç tarz (TARZLAR): stadyum (varsayılan), elektronik, sinematik.
Kullanım: uret(sure, vurus, 'giris.wav', tarz)
"""
import wave

import numpy as np

SR = 48000


def _n(d):
    return int(SR * d)


def _env(n, peak, a, r):
    """Hızlı yükseliş, üstel sönüş (r sn'de -60 dB)."""
    t = np.arange(n) / SR
    return np.where(t < a, peak * t / max(a, 1e-4), peak * np.exp(-(t - a) * 6.9 / r))


def _sweep(f0, f1, d, toplam):
    t = np.arange(_n(toplam)) / SR
    f = np.where(t < d, f0 * (f1 / f0) ** (np.minimum(t, d) / d), f1)
    return np.sin(2 * np.pi * np.cumsum(f) / SR)


def _filtre(x, tur, fc, q=0.7, kat=2):
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / SR) + 1e-6
    if tur == 'lp':
        H = 1 / np.sqrt(1 + (f / fc) ** (2 * kat))
    elif tur == 'hp':
        H = 1 / np.sqrt(1 + (fc / f) ** (2 * kat))
    else:                                    # bant geçiren
        H = 1 / np.sqrt(1 + (q * (f / fc - fc / f)) ** 2)
    return np.fft.irfft(X * H, len(x))


class _Mix:
    def __init__(self, sure, tohum=7):
        self.L = np.zeros(_n(sure) + SR * 2)
        self.R = np.zeros_like(self.L)
        self.rng = np.random.default_rng(tohum)

    def gurultu(self, d):
        return self.rng.uniform(-1, 1, _n(d))

    def ekle(self, t, x, pan=0.0):
        i = _n(t)
        x = x[:max(0, len(self.L) - i)]
        self.L[i:i + len(x)] += x * (1 - max(0, pan))
        self.R[i:i + len(x)] += x * (1 + min(0, pan))

    # --- sesler (Reels ile aynı nota planı) ---
    def kick(self, t, v=1.0):
        self.ekle(t, _sweep(150, 42, .14, .45) * _env(_n(.45), v, .005, .38))

    def tom(self, t, f, v):
        self.ekle(t, _sweep(f, f * .55, .3, .5) * _env(_n(.5), v, .005, .4))

    def snare(self, t, v):
        s = _filtre(self.gurultu(.25), 'hp', 1400) * _env(_n(.25), v, .003, .18)
        tt = np.arange(_n(.15)) / SR
        tri = 2 * np.abs(2 * ((190 * tt) % 1) - 1) - 1
        self.ekle(t, s)
        self.ekle(t, tri * _env(len(tt), v * .6, .003, .1))

    def hat(self, t, v=.1):
        self.ekle(t, _filtre(self.gurultu(.08), 'hp', 7500) * _env(_n(.08), v, .002, .05), pan=.3)

    def boom(self, t, v):
        self.ekle(t, _sweep(90, 26, 1.3, 1.9) * _env(_n(1.9), v, .01, 1.7))
        self.ekle(t, _filtre(self.gurultu(1.2), 'lp', 500) * _env(_n(1.2), v * .55, .005, 1))

    def duduk(self, t, d):
        tt = np.arange(_n(d)) / SR
        faz = 2 * np.pi * np.cumsum(2950 + 140 * np.sin(2 * np.pi * 38 * tt)) / SR
        g = np.full(len(tt), .16)
        a, r = _n(.02), _n(.03)
        g[:a] *= np.linspace(0, 1, a)
        g[-r:] *= np.linspace(1, 0, r)
        self.ekle(t, np.sin(faz) * g)

    def pad(self, t, d, fs, v=.045):
        tt = np.arange(_n(d + .4)) / SR
        x = np.zeros(len(tt))
        for f in fs:
            for c in (-7, 7):
                ff = f * 2 ** (c / 1200)
                x += 2 * ((ff * tt) % 1) - 1
        x = _filtre(x, 'lp', 1100)
        g = np.full(len(tt), v)
        a = _n(.35)
        g[:a] *= np.linspace(0, 1, a)
        k = _n(d - .3)
        g[k:] *= np.linspace(1, 0, len(g) - k)
        self.ekle(t, x * g)

    def vuus(self, t):
        """Gürültü; bant 600 → 3500 Hz kayar (kısa pencerelerle)."""
        d = .5
        x = self.gurultu(d)
        out = np.zeros(len(x))
        win, hop = 2048, 512
        w = np.hanning(win)
        for i in range(0, len(x) - win, hop):
            fc = 600 * (3500 / 600) ** min(1, (i / SR) / .4)
            out[i:i + win] += _filtre(x[i:i + win] * w, 'bp', fc, q=1.4) * (hop / win) * 2
        self.ekle(t, out * _env(len(out), .9, .15, .3))

    def tribun(self, t, d, taban, dalgalar):
        s1 = _filtre(self.gurultu(d), 'bp', 950, q=.5)
        s2 = _filtre(self.gurultu(d), 'lp', 320)
        tt = np.arange(len(s1)) / SR
        g = taban * np.minimum(1, tt / 1.0)
        for w in dalgalar:
            g = g + taban * 2.2 * np.clip((tt - w) / .08, 0, 1) * np.exp(-np.maximum(0, tt - w - .1) / .7)
        son = np.clip((d - tt) / .6, 0, 1)
        self.ekle(t, s1 * g * son, pan=-.2)
        self.ekle(t, s2 * taban * .8 * son, pan=.2)

    def zil(self, t, v=.5, d=1.6):
        """Crash zili: parlak gürültü, uzun sönüş."""
        x = _filtre(self.gurultu(d), 'hp', 4500) + .4 * _filtre(self.gurultu(d), 'bp', 9000, q=.8)
        self.ekle(t, x * _env(len(x), v, .002, d))

    def el(self, t, v=.4):
        """El çırpma: üç kısa patlama."""
        for i, dt in enumerate((0, .011, .022)):
            x = _filtre(self.gurultu(.12), 'bp', 1500, q=1.2)
            self.ekle(t + dt, x * _env(len(x), v * (1 if i == 2 else .6), .001, .1 if i == 2 else .02))

    def pluk(self, t, f, v=.18, d=.28):
        tt = np.arange(_n(d)) / SR
        x = _filtre(2 * ((f * tt) % 1) - 1 + .5 * (2 * ((f * 1.005 * tt) % 1) - 1), 'lp', 2600)
        self.ekle(t, x * _env(len(x), v, .003, d), pan=.25 * np.sin(f))

    def bas(self, t, f, d, v=.35):
        tt = np.arange(_n(d)) / SR
        x = _filtre(2 * ((f * tt) % 1) - 1, 'lp', 280) + .6 * np.sin(2 * np.pi * f * tt)
        g = _env(len(x), v, .004, d * 1.4)
        r = _n(.03); g[-r:] *= np.linspace(1, 0, r)
        self.ekle(t, x * g)

    def vurgu(self, t, fs, v=.22, d=1.2, acik=3200):
        """Akor vurgusu (brass / synth stab): hızlı giriş, sönüş."""
        tt = np.arange(_n(d)) / SR
        x = np.zeros(len(tt))
        for f in fs:
            for c in (-9, 0, 9):
                x += 2 * ((f * 2 ** (c / 1200) * tt) % 1) - 1
        x = _filtre(x / max(1, len(fs)), 'lp', acik)
        self.ekle(t, x * _env(len(x), v, .012, d))

    def yukselen(self, t, d, f0=300, f1=6000, v=.35):
        """Riser: bant yukarı kayar, ses giderek artar, vuruşta kesilir."""
        x = self.gurultu(d)
        out = np.zeros(len(x))
        win, hop = 2048, 512
        w = np.hanning(win)
        for i in range(0, len(x) - win, hop):
            fc = f0 * (f1 / f0) ** ((i / SR) / d)
            out[i:i + win] += _filtre(x[i:i + win] * w, 'bp', fc, q=1.1) * (hop / win) * 2
        g = v * (np.arange(len(x)) / len(x)) ** 2.2
        self.ekle(t, out * g)

    def kabaran(self, t, d, fs, v=.06, son=.0):
        """Yavaş açılan yaylı dolgu (sinematik): ses giderek artar."""
        tt = np.arange(_n(d)) / SR
        x = np.zeros(len(tt))
        for f in fs:
            for c in (-6, 6):
                x += 2 * ((f * 2 ** (c / 1200) * tt) % 1) - 1
        x = _filtre(x, 'lp', 900)
        g = v * (tt / d) ** 1.6 + son
        self.ekle(t, x * g)

    def yaz(self, sure, yol, hedef_rms=0.085):
        n = _n(sure)
        st = np.stack([self.L[:n], self.R[:n]], 1)
        st = np.tanh(st * 1.4) / np.tanh(1.4)                 # yumuşak sıkıştırma
        rms = np.sqrt(np.mean(st ** 2)) + 1e-9
        st *= hedef_rms / rms
        st = np.clip(st, -.98, .98)
        f = _n(.8)
        st[-f:] *= np.linspace(1, 0, f)[:, None]
        with wave.open(yol, 'wb') as w:
            w.setnchannels(2)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes((st * 32767).astype('<i2').tobytes())


Am, F, C, G = [110, 130.81, 164.81], [87.31, 110, 130.81], [130.81, 164.81, 196], [98, 123.47, 146.83]
TARZLAR = {'stadyum': 'Stadyum: tom ritmi, vuruş + hakem düdüğü, tribün',
           'elektronik': 'Elektronik: 128 vuruş/dk, arpej + yükselen ses, vuruşta zil, sonra dans ritmi',
           'sinematik': 'Sinematik: kabaran yaylılar + timpani, vuruşta bakır vurgu + taiko'}


def _stadyum(m, sure, vurus):
    m.tribun(0, sure, .07, [vurus])
    m.vuus(.05)
    b = .5                                                # 120 vuruş/dk
    s = .3
    m.kick(s, .7); m.tom(s, 90, .9); m.tom(s + b * 1.5, 90, .6); m.tom(s + b * 2, 130, .7)
    m.tom(s + b * 2.5, 130, .5); m.snare(s + b * 3, .45)
    m.tom(vurus - .3, 150, .6); m.tom(vurus - .15, 170, .7)            # vuruşa giriş
    m.pad(s, vurus - s, Am)
    m.duduk(vurus - .15, .14); m.duduk(vurus + .05, .55)
    m.boom(vurus, 1.0)
    t, j = vurus + b, 0
    while t < sure - .3:                                  # kart ekrandayken davul
        (m.kick if j % 2 == 0 else (lambda x, v: m.snare(x, v * .5)))(t, .7)
        m.hat(t, .08); m.hat(t + b / 2, .06)
        t += b; j += 1
    m.pad(vurus, sure - vurus - .2, [x * 2 for x in F])


def _elektronik(m, sure, vurus):
    b = 60 / 128
    m.yukselen(.2, vurus - .2, v=.4)
    arp = [220, 261.63, 329.63, 440, 329.63, 261.63]
    t, i = .25, 0
    while t < vurus - .05:                                # 8'lik arpej, giderek parlak
        m.pluk(t, arp[i % len(arp)], v=.10 + .10 * t / vurus)
        t += b / 2; i += 1
    t = .25
    while t < vurus - b * .9:                             # dörtlük kick
        m.kick(t, .55); t += b
    for k, dt in enumerate((.36, .28, .21, .15, .1, .05)):   # trampet sıklaşır
        m.snare(vurus - dt, .18 + .06 * k)
    m.kick(vurus, 1.0); m.boom(vurus, .55); m.zil(vurus, .45)
    m.vurgu(vurus, [220, 261.63, 329.63, 440], v=.28, d=.9)
    t, j = vurus + b, 0
    while t < sure - .3:                                  # dans ritmi: kick + ara bas + el
        m.kick(t, .8)
        m.bas(t + b / 2, 55 if t < vurus + 4 * b else 43.65, b / 2, .3)
        m.hat(t + b / 2, .09)
        if j % 2:
            m.el(t, .35)
        t += b; j += 1
    m.pad(vurus, sure - vurus - .2, [x * 2 for x in F], v=.035)


def _sinematik(m, sure, vurus):
    m.bas(0, 55, vurus + .1, .18)                          # alt drone
    m.kabaran(.1, vurus - .1, [110, 164.81, 220, 261.63], v=.08)
    t = .3
    while t < vurus - 1.1:                                # saat tıkırtısı
        m.hat(t, .05); t += .25
    t = vurus - 1.1                                       # timpani tremolosu, kabarır
    while t < vurus - .04:
        m.tom(t, 68, .15 + .55 * (1 - (vurus - t) / 1.1)); t += .07
    m.yukselen(vurus - .9, .9, f0=200, f1=2500, v=.2)
    m.boom(vurus, 1.0); m.zil(vurus, .25, 2.2)
    m.vurgu(vurus, [110, 164.81, 220, 261.63, 329.63], v=.32, d=1.8, acik=2200)   # bakır vurgu
    for dt, f, v in ((.75, 82, .8), (1.0, 82, .55), (1.5, 62, .9), (2.25, 82, .6), (2.5, 62, .8)):
        if vurus + dt < sure - .3:
            m.tom(vurus + dt, f, v)                       # taiko
    m.kabaran(vurus + .3, sure - vurus - .3, [87.31, 130.81, 174.61, 220], v=.04, son=.03)


def uret(sure, vurus, yol, tarz='stadyum'):
    m = _Mix(sure)
    {'stadyum': _stadyum, 'elektronik': _elektronik, 'sinematik': _sinematik}[tarz](m, sure, vurus)
    m.yaz(sure, yol)
    return yol


if __name__ == '__main__':
    import sys
    uret(float(sys.argv[1]), float(sys.argv[2]), sys.argv[3], *(sys.argv[4:5]))
