"""onemli_anlar_bul_model karar kuralı v1 (2026-12-22). Kaynak: model/an_model.py + spiker_puan.py
(kullanıcı etiketleri: video 2 = 28, video 3 = 51 kesit; yeni maç Galata City-Triokablo %89).
kel: [(baş, son, kelime)] video saniyesi (Whisper kelime zamanları)."""

GURULTU = ['izlediğiniz için teşekkür ederim', 'altyazı m.k.', 'izlediğiniz', 'teşekkür', 'altyazı']

# --- ön eleme: eski spiker puanı (etiket videosu 3 ile aynı) ---
ARTI = ['şut', 'kaleci', 'karşıladı', 'karşılıyor', 'kurtar', 'çıkart', 'kafa vuruş', 'kafa buruş', 'kafaburuş', 'direk',
        'kaleye', 'golü', 'gole', 'köşe vuruş', 'köşke vuruş', 'korner', 'corner', 'üstten', 'yandan', 'son anda', 'müdahale',
        'uzanıyor', 'çizgi', 'dokunamadı', 'karşı karşıya', 'yükseltti', 'vurdu', 'auta', 'out', 'baraj', 'vuruşunu yaptı',
        'şunu yaptı', 'gol pozisyonu', 'farkla', 'kaçıyor', 'kaçtı', 'net pozisyon', 'vuruşu']
EKSI = {'penaltı': 3, 'beyaz nokta': 3, 'vardan': 2, 'vara ': 2, 'varda': 2, 'monitör': 2, 'sakatlık': 1, 'sağlık ekip': 1,
        'yerde kaldı': 1, 'vuruş kararı': 1, 'duruş kararı': 1, 'itiraz': 1}
GUCLU = ['şut', 'kaleci', 'kurtar', 'direk', 'gol pozisyonu', 'karşı karşıya', 'çıkart', 'uzanıyor', 'kaleye', 'şunu yaptı',
         'farkla', 'kafa vuruş', 'kafa buruş', 'kafaburuş']


def puan(m):
    m = m.lower()
    for g in GURULTU[:2]: m = m.replace(g, '')
    return sum(m.count(k) for k in ARTI) - sum(w * m.count(k) for k, w in EKSI.items())


def on_eleme(kaynak, metin):
    p = puan(metin)
    if kaynak == 'tekrar':
        return p >= 1
    return p >= 2 and any(k in metin.lower() for k in GUCLU)


# --- karar: zamana duyarlı şut sözü / olumsuz söz ---
SUT = ['şut', 'şunu yaptı', 'vuruşunu yaptı', 'buluşunu yaptı', 'vurdu', 'kafa vuruş', 'kafa buruş', 'kafaburuş', 'kafayı denedi',
       'gol pozisyonu', 'karşı karşıya', 'çizgi üzerinde', 'çizgiden', 'kaleye doğru', 'kurtar', 'uzandı', 'uzanıyor', 'direk',
       'kaçtı', 'kokladı', 'az farkla',
       # 2026-12-27 GOP Autur-BMR 64' frikik: "kullanıldı atış … son anda kaleci … çeldi … kalesini gole
       # kapattı" şut sözü sayılmıyordu ("taç atışı" sayılmaz: karar()).
       'son anda', 'çeldi', 'kullanıldı atış', 'atış kullanıldı', 'gole kapattı', 'kalesini kapattı']
# Spiker pozisyonu çoğu kez birkaç saniye sonra anlatır ("Bu şutta…"): şut sözü kesit bitişinden
# bu kadar sn sonrasına kadar aranır (2026-12-27; ret sözleri de aynı kadar uzun pencerede).
SPK_EK = 7
# Kesit girişi hizalaması için yalnız vuruş anını söyleyen sözler.
SUT_AN = ['şut', 'vurdu', 'kafa vuruş', 'kafa buruş', 'kafaburuş', 'şunu yaptı', 'vuruşunu yaptı',
          'buluşunu yaptı', 'kafayı denedi', 'kaleye doğru']
GUCLU_KURTARIS = ['çizgi üzerinde', 'çizgiden', 'kurtar', 'uzandı', 'uzanıyor', 'direk', 'kaleci', 'gol pozisyonu']
RED = {'ofsayt': ['offside', 'ofsayt', 'bayrak'],
       'duran top': ['serbest', 'endirek', 'baraj', 'frikik'],
       'penaltı/VAR': ['penaltı', 'beyaz nokta', 'vardan', 'varda', "var'", 'var kontrol', 'var incele', 'monitör'],
       'gol': ['golle', 'gol oldu', 'gol geçerli', 'golü geçerli', 'golünü', 'golü bu', 'ikinci golü', 'üçüncü golü', 'santra'],
       'durma': ['sakatlık', 'sakatlan', 'sağlık ekip', 'yerde kaldı', 'itiraz', 'tartış', 'kenara']}


def metin(kel, a, b):
    m = ' '.join(w for (x, y, w) in kel if a <= x <= b).lower()
    for g in GURULTU: m = m.replace(g, '')
    return ' ' + m.replace(',', ' ').replace('.', ' ') + ' '


def zamanlar(kel, a, b, kaliplar):
    """kalıpların (1-3 kelime) başladığı video saniyeleri"""
    w = [(x, (k or '').lower().strip(' .,!?')) for (x, y, k) in kel if a <= x <= b]
    out = []
    for i in range(len(w)):
        uc = ' ' + ' '.join(k for _, k in w[i:i + 3]) + ' '
        if any(uc.startswith(' ' + p) for p in kaliplar):
            out.append(w[i][0])
    return out


def karar(r, kel):
    """r: {'s','e','kaynak'} -> (0/1, neden). Olumsuz sözden SONRA şut sözü gelirse kabul;
    şuttan sonra ofsayt/gol/penaltı/duran top/durma gelirse ret. Tekrar adayı şut sözü istemez."""
    a, b_ic, b_gen = r['s'] - 1, r['e'] + 3 + SPK_EK, r['e'] + 8 + SPK_EK
    ic = metin(kel, a, b_ic)
    sut = [x for x in zamanlar(kel, a, b_ic, SUT)       # "taç atışı kullanıldı" şut değil
           if not any((k or '').lower().startswith('taç') for (y, _, k) in kel if x - 3 <= y < x)]
    son_sut = max(sut) if sut else -1
    for ad, ws in RED.items():
        z = zamanlar(kel, a, b_gen, ws)
        if z and max(z) > son_sut:
            return 0, ad
    if 'savunmadan' in ic and not any(w in ic for w in GUCLU_KURTARIS):
        return 0, 'defans engelledi'
    if r.get('kaynak') == 'tekrar':
        return 1, 'tekrar'
    if sut:
        return 1, 'şut sözü'
    return 0, 'şut sözü yok'


# Kaleci topa dokunduysa an KALECİ KURTARIŞI (kullanıcı 2026-12-24: "kalecinin kurtardığı
# şutlarda genelde kaleci kurtarışı"). Boğaziçi-Sivas: "yumrukluyor", "kalecide kalıyor"
# (Whisper: "kerecide"), "Mehmet dokundu dışarı".
KURTARIS = ('kurtar', 'uzandı', 'uzanıyor', 'çıkardı', 'çizgiden', 'çizgi üzerinde', 'karşıladı', 'parmak',
            'yumruk', 'kalecide', 'kerecide', 'kaleciden', 'kalecinin elinde', 'bloke', 'kucakla',
            'kontrol etti kaleci', 'çeldi', 'eldiven', 'gole kapattı', 'kalesini kapattı')
KALECI_EYLEM = ('dokun', 'yumruk', 'çeldi', 'tuttu', 'kurtar', 'çıkardı', 'uzan', 'bloke', 'kucak', 'sektirdi',
                # 2026-12-26 Sarıyer 31': "şunu yaptı ama kaleci Selçuk için çok rahat bir top" (Whisper: "Kareci")
                'rahat', 'yakala', 'elinde', 'kontrol')
# Whisper'ın "kaleci" yazışları; kaleci sözcüğünden sonraki 4 kelimede eylem = kurtarış
KALECI_SOZ = ('kaleci', 'kareci', 'kereci', 'kalaci')


def tur(kel, s, e, kaleci_adlari=()):
    """Spiker sözünden an türü (moment_types anahtarı): post / save / miss.
    kaleci_adlari: iki takımın kalecisinin ad/soyad parçaları (küçük harf); ad + 2 kelime
    içinde dokunma/çelme sözü = kurtarış."""
    m = metin(kel, s - 1, e + 6 + SPK_EK)
    if ' direk' in m:
        return 'post'
    if any(k in m for k in KURTARIS):
        return 'save'
    w = m.split()

    def eylem(xs):          # olumsuz çekim ("dokunamadı", "tutamadı") kurtarış değil
        return any(x.startswith(v) and not any(o in x for o in ('mad', 'med', 'amıyor', 'emiyor'))
                   for x in xs for v in KALECI_EYLEM)
    for i, k in enumerate(w):
        if kaleci_adlari and any(k.startswith(a) for a in kaleci_adlari) and eylem(w[i + 1:i + 4]):
            return 'save'
        if any(k.startswith(a) for a in KALECI_SOZ) and eylem(w[i + 1:i + 5]):
            return 'save'
    return 'miss'
