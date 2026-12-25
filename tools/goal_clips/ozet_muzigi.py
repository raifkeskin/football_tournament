"""Turnuvaya özel maç özeti giriş müziği: sürüm gerektirmez, Drive'dan gelir.

Drive: LigMasasi / Özet Müzikleri / <Turnuva adı> / klasörüne bir müzik dosyası (mp3, m4a, wav…)
bırakılır. Her turnuvanın kendi klasörü var, müzikler karışmaz. Klasörde birden çok dosya varsa en son
eklenen kullanılır; müziği değiştirmek = yeni dosyayı bırakmak. Klasör boşsa ya da dosya okunamazsa
standart giriş müziği (giris_muzigi.py, A/stadyum) çalar.

Maç kartının geldiği an (vuruş) müziğin patladığı andan (bas/davul girişi, 0.8–4.5 sn) kendiliğinden bulunur; dosya adına
"@2.5" yazılırsa vuruş 2.5. saniye olur. Baştaki sessizlik atlanır; giriş vuruştan 3 sn sonra biter (en az 5,
en çok 8 sn), sonu yumuşakça söner; ses düzeyi standart müzikle eşitlenir.

Klasör adları "#LM" içermez: drive-sync yalnız #LM kodlu (maç) klasörlerine bakar, bunlara dokunmaz.

  python ozet_muzigi.py                       etkin turnuvaların klasörlerini açar
  python ozet_muzigi.py "<Turnuva adı>" o.wav  o turnuvanın müziğini hazırlar (deneme)
"""
import glob, json, os, re, subprocess, sys, unicodedata, wave
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

SR = 48000
UZANTI = ('.mp3', '.m4a', '.aac', '.wav', '.ogg', '.oga', '.flac', '.aif', '.aiff', '.opus', '.mp4')
KOK_ADI = 'Özet Müzikleri'
HEDEF_RMS = 0.085                  # giris_muzigi.yaz ile aynı düzey
OKU = """Maç özeti giriş müziği — her turnuvanın kendi klasörü

• Turnuvanın klasörüne bir müzik dosyası bırakın (mp3, m4a, wav). Sonraki özetten itibaren o çalar.
• Değiştirmek için yeni dosyayı bırakmanız yeterli: en son eklenen kullanılır (eskisini silebilirsiniz).
• Klasör boşsa Lig Masası'nın standart giriş müziği çalar.
• Maç kartı müziğin patladığı anda gelir (bas/davul girişi, ilk 4,5 sn içinde). Elle ayar için dosya adına @ ve
  saniyeyi yazın: ör. "jingle @2.5.mp3" → kart 2,5. saniyede gelir.
• Giriş 5–8 sn sürer (vuruştan 3 sn sonra biter), müziğin sonu yumuşakça söner.
• Yeni turnuvanın klasörü ilk özetinde kendiliğinden açılır; isterseniz klasörü turnuvanın adıyla
  kendiniz de açabilirsiniz.
• Telifli şarkı kullanmayın: YouTube / Instagram videonun sesini kapatabilir.
"""


def kok():
    """Bilgisayardaki Drive'da LigMasasi/Özet Müzikleri yolu (yoksa None)."""
    for d in sorted(glob.glob(os.path.expanduser('~/Library/CloudStorage/GoogleDrive-*'))):
        for alt in ("Drive'ım", 'My Drive'):
            p = os.path.join(d, alt, 'LigMasasi')
            if os.path.isdir(p):
                return os.path.join(p, KOK_ADI)
    return None


def _ad(s):
    return unicodedata.normalize('NFC', s or '').replace('/', '-').replace(':', '-').strip()


def _anahtar(s):
    return unicodedata.normalize('NFC', _ad(s).casefold())


def klasor(turnuva, olustur=True):
    k = kok()
    if not k or not _ad(turnuva):
        return None
    os.makedirs(k, exist_ok=True)
    hedef = _anahtar(turnuva)
    for f in os.listdir(k):
        p = os.path.join(k, f)
        if os.path.isdir(p) and _anahtar(f) == hedef:
            return p
    if not olustur:
        return None
    p = os.path.join(k, _ad(turnuva))
    os.makedirs(p, exist_ok=True)
    return p


def klasorleri_hazirla(log=print):
    """Etkin (demo olmayan) her turnuvaya klasör + kökte BENİ OKU. Dönen: klasör yolları."""
    k = kok()
    if not k:
        log('Drive klasörü bulunamadı (Google Drive bilgisayarda açık mı?)')
        return []
    os.makedirs(k, exist_ok=True)
    oku = os.path.join(k, 'BENİ OKU.txt')
    if not os.path.exists(oku):
        with open(oku, 'w') as f:
            f.write(OKU)
    import goal_clips as g
    ts = json.loads(g.psql("select coalesce(json_agg(name order by name), '[]') from public.leagues "
                           "where status = 'active' and is_demo is not true") or '[]')
    return [klasor(t) for t in ts]


# Yerel kopya (2026-12-24): arka plan işi (launchd) macOS gizlilik izni yüzünden Drive'ı
# okuyamıyor ("Operation not permitted"). Drive okunabilen oturumdan `python ozet_muzigi.py kopyala`
# müzikleri buraya kopyalar; Drive okunamazsa buradan çalınır.
YEREL = os.path.expanduser('~/Library/Application Support/LigMasasi/ozet_muzikleri')


def _son_muzik(p):
    fs = [os.path.join(p, f) for f in os.listdir(p)
          if not f.startswith('.') and f.lower().endswith(UZANTI)]
    return max(fs, key=os.path.getmtime) if fs else None


def _yerel(turnuva):
    if not os.path.isdir(YEREL):
        return None
    hedef = _anahtar(turnuva)
    for f in os.listdir(YEREL):
        p = os.path.join(YEREL, f)
        if os.path.isdir(p) and _anahtar(f) == hedef:
            return _son_muzik(p)
    return None


def dosya(turnuva):
    try:
        p = klasor(turnuva, olustur=False)
        if p:
            return _son_muzik(p) or _yerel(turnuva)
    except OSError:
        pass                                   # Drive izni yok: yerel kopya
    return _yerel(turnuva)


def kopyala(log=print):
    """Drive'daki turnuva müziklerini yerel kopyaya yazar (Drive okunabilen oturumdan)."""
    import shutil
    k = kok()
    if not k:
        log('Drive klasörü bulunamadı')
        return
    for f in sorted(os.listdir(k)):
        p = os.path.join(k, f)
        if not os.path.isdir(p):
            continue
        m = _son_muzik(p)
        hedef = os.path.join(YEREL, _ad(f))
        if os.path.isdir(hedef):
            shutil.rmtree(hedef)
        if m:
            os.makedirs(hedef, exist_ok=True)
            shutil.copy2(m, os.path.join(hedef, os.path.basename(m)))
            log('kopyalandı:', f, '→', os.path.basename(m))


def _oku(yol, sn):
    from goal_clips import BREW
    r = subprocess.run([f'{BREW}/ffmpeg', '-v', 'error', '-t', f'{sn}', '-i', yol, '-vn', '-ac', '2',
                        '-ar', f'{SR}', '-f', 'f32le', '-'], capture_output=True, check=True, timeout=180)
    return np.frombuffer(r.stdout, np.float32).reshape(-1, 2).astype(np.float64)


def _baslangic(m):
    """İlk sesin örnek indeksi (−45 dBFS üstü 10 ms blok)."""
    b = int(SR * 0.01)
    n = len(m) // b
    if not n:
        return 0
    rms = np.sqrt((m[:n * b].reshape(n, b) ** 2).mean(1))
    i = np.flatnonzero(rms > 0.0056)
    return max(0, int(i[0]) * b - int(SR * 0.02)) if len(i) else 0


def _vurus(m, bas=0.8, son=4.5):
    """Maç kartının geleceği an: müziğin 'patladığı' saniye (bas/davul girişi; yoksa genel sesin) — öncesindeki
    0,8 sn'ye göre sonraki 0,5 sn'nin en çok yükseldiği an; sonrası parçanın gür düzeyine yakın olmalı (sessiz
    bölümdeki tıkırtı sayılmaz); eşit yükselişte daha gür olan. bas–son sn arası; belirgin yükseliş (≥6 dB) yoksa None."""
    n, hop = 4096, int(SR * 0.02)
    k = (len(m) - n) // hop
    if k < 100:
        return None
    fr = m[np.arange(n)[None, :] + hop * np.arange(k)[:, None]] * np.hanning(n)
    X = np.abs(np.fft.rfft(fr, axis=1)) ** 2
    fq = np.fft.rfftfreq(n, 1 / SR)
    t = (np.arange(k) * hop + n / 2) / SR
    once, sonra = int(0.8 / 0.02), int(0.5 / 0.02)
    for bant in (fq < 200, fq < 20000):        # önce bas (davul/bas girişi), yoksa tüm ses
        d = 10 * np.log10(X[:, bant].sum(1) + 1e-12)
        tepe = np.percentile(d, 90)
        d = np.maximum(d, tepe - 30)          # sessizlikten küçük yükselişler abartılmasın
        en, en_i = -1e9, None
        for i in range(once, k - sonra):
            if not bas <= t[i] <= son:
                continue
            a = d[i:i + sonra].mean()
            yuk = a - d[i - once:i].mean()
            puan = yuk + 0.5 * (a - tepe)    # erken davul girişi değil, en gür patlama
            if a >= tepe - 8 and yuk >= 6 and puan > en:
                en, en_i = puan, i
        if en_i is not None:
            return float(t[en_i])
    return None


def hazirla(yol, out, log=print):
    """Müzik dosyası → giriş wav'ı. Dönen: (wav, süre, vuruş)."""
    x = _oku(yol, 30)
    x = x[_baslangic(x.mean(1)):]
    if len(x) < SR * 1.5:
        raise ValueError('müzik çok kısa ya da sessiz')
    el = re.search(r'@\s*(\d+(?:[.,]\d+)?)', os.path.basename(yol))
    v = float(el.group(1).replace(',', '.')) if el else _vurus(x[:SR * 7].mean(1))
    vurus = min(max(v if v is not None else 2.2, 0.5), 5.0)
    sure = min(max(5.0, vurus + 3.0), 8.0)
    n = int(SR * sure)
    devam = len(x) > n
    x = x[:n].copy()
    rms = np.sqrt((x ** 2).mean()) or 1.0
    x *= min(HEDEF_RMS / rms, 0.97 / (np.abs(x).max() or 1.0))
    if len(x) < n:
        x = np.vstack([x, np.zeros((n - len(x), 2))])
    x[:int(SR * 0.02)] *= np.linspace(0, 1, int(SR * 0.02))[:, None]
    son = int(SR * (0.8 if devam else 0.2))
    x[-son:] *= np.linspace(1, 0, son)[:, None]
    y = (np.clip(x, -1, 1) * 32767).astype('<i2')
    with wave.open(out, 'wb') as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes(y.tobytes())
    log(f"turnuva müziği: {os.path.basename(yol)} · vuruş {vurus:.2f} sn{' (elle)' if el else ''} · {sure:.1f} sn")
    return out, sure, vurus


def turnuva_muzigi(turnuva, out, log=print):
    """Turnuvanın müziği hazırsa (wav, süre, vuruş); yoksa None (standart müzik çalar)."""
    try:
        klasorleri_hazirla(log)
    except Exception as e:                    # DB/Drive sorunu özeti durdurmaz
        log('müzik klasörleri hazırlanamadı:', str(e)[-200:])
    try:
        yol = dosya(turnuva)
        return hazirla(yol, out, log) if yol else None
    except Exception as e:
        log('turnuva müziği kullanılamadı, standart müzik çalacak:', str(e)[-200:])
        return None


if __name__ == '__main__':
    if sys.argv[1:] == ['kopyala']:
        kopyala()
    elif len(sys.argv) >= 3:
        print(turnuva_muzigi(sys.argv[1], sys.argv[2]))
    else:
        for p in klasorleri_hazirla():
            print(p)
