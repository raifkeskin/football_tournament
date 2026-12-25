"""Cloudflare R2 aynası (not 50, kararlar 2026-12-25).

Her MP4 önce Supabase'e yüklenir (yedek, değişmez), sonra R2'ye. R2'ye
yüklenen dosyanın adresi Worker üzerinden verilir:
  <R2_PUBLIC_URL>/storage/v1/object/public/clips/<anahtar>
Yol Supabase'inkiyle aynı olduğu için adresten anahtar çıkaran her kod
(uygulamada yanVideoUrl dahil) değişmeden çalışır. Worker R2'de olmayan
dosyayı Supabase'e yönlendirir (eski dosyalar, tavan, yarım yükleme).

Korumalar (kullanıcı kararı):
  - Depolama tavanı 9 GB (ücretsiz kota 10 GB): aşılacaksa R2'ye yüklenmez,
    adres Supabase olur, Telegram'a günde bir uyarı.
  - Supabase'den silinen dosya R2'den de silinir (delete).
  - İzlenme tarafı Worker'da: IP başına dakikada sınır; Workers Free
    planının günlük 100 bin istek sınırı aylık okumayı ücretsiz kotanın
    (10 milyon) altında tutar.

Kapatmak: r2.env'e R2_KAPALI=1 yazmak (yeni yüklemeler yalnız Supabase).
Bağımlılık yok (urllib + AWS SigV4 imzası elle).
"""
import datetime
import hashlib
import hmac
import json
import os
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

ENV = os.path.expanduser('~/.config/football_tournament/r2.env')
DURUM = os.path.expanduser('~/Library/Application Support/LigMasasi/r2_durum.json')
TAVAN = 9 * 1024 ** 3          # 9 GB (ücretsiz kota 10 GB)
_env = None
_boyut = None                  # (ölçüm zamanı, bayt)


def env():
    global _env
    if _env is None:
        e = {}
        try:
            for line in open(ENV):
                line = line.strip()
                if line and not line.startswith('#') and '=' in line:
                    k, v = line.split('=', 1)
                    e[k.strip()] = v.strip().strip('"').strip("'")
        except FileNotFoundError:
            pass
        _env = e
    return _env


def enabled():
    e = env()
    return (all(e.get(k) for k in ('R2_ACCOUNT_ID', 'R2_BUCKET', 'R2_ACCESS_KEY_ID',
                                    'R2_SECRET_ACCESS_KEY', 'R2_PUBLIC_URL'))
            and e.get('R2_KAPALI', '') not in ('1', 'true', 'evet'))


def public_url(key):
    return f"{env()['R2_PUBLIC_URL'].rstrip('/')}/storage/v1/object/public/clips/{key}"


def _istek(method, key='', query=None, data=None, headers=None, timeout=600):
    """İmzalı S3 isteği (SigV4, bölge auto)."""
    e = env()
    host = f"{e['R2_ACCOUNT_ID']}.r2.cloudflarestorage.com"
    path = '/' + e['R2_BUCKET'] + ('/' + urllib.parse.quote(key, safe='/~') if key else '')
    qs = '&'.join(f'{urllib.parse.quote(k, safe="~")}={urllib.parse.quote(str(v), safe="~")}'
                  for k, v in sorted((query or {}).items()))
    now = datetime.datetime.now(datetime.timezone.utc)
    amz, gun = now.strftime('%Y%m%dT%H%M%SZ'), now.strftime('%Y%m%d')
    payload = 'UNSIGNED-PAYLOAD' if data is not None and len(data) > 0 else hashlib.sha256(data or b'').hexdigest()
    h = {'host': host, 'x-amz-date': amz, 'x-amz-content-sha256': payload}
    for k, v in (headers or {}).items():
        h[k.lower()] = v
    imzali = sorted(h)
    kanonik = '\n'.join([method, path, qs, ''.join(f'{k}:{h[k]}\n' for k in imzali),
                         ';'.join(imzali), payload])
    kapsam = f'{gun}/auto/s3/aws4_request'
    metin = '\n'.join(['AWS4-HMAC-SHA256', amz, kapsam, hashlib.sha256(kanonik.encode()).hexdigest()])
    k = ('AWS4' + e['R2_SECRET_ACCESS_KEY']).encode()
    for parca in (gun, 'auto', 's3', 'aws4_request'):
        k = hmac.new(k, parca.encode(), hashlib.sha256).digest()
    imza = hmac.new(k, metin.encode(), hashlib.sha256).hexdigest()
    h['Authorization'] = (f"AWS4-HMAC-SHA256 Credential={e['R2_ACCESS_KEY_ID']}/{kapsam}, "
                          f"SignedHeaders={';'.join(imzali)}, Signature={imza}")
    url = f'https://{host}{path}' + (f'?{qs}' if qs else '')
    req = urllib.request.Request(url, data=data, method=method,
                                 headers={k: v for k, v in h.items() if k != 'host'})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def toplam_bayt(taze=False):
    """Kovadaki toplam boyut (10 dk önbellek; yüklemeler üstüne eklenir)."""
    global _boyut
    if not taze and _boyut and time.time() - _boyut[0] < 600:
        return _boyut[1]
    ns = '{http://s3.amazonaws.com/doc/2006-03-01/}'
    toplam, token = 0, None
    while True:
        q = {'list-type': '2', 'max-keys': '1000'}
        if token:
            q['continuation-token'] = token
        kok = ET.fromstring(_istek('GET', query=q))
        toplam += sum(int(s.text) for s in kok.iter(ns + 'Size'))
        t = kok.find(ns + 'NextContinuationToken')
        if t is None or not t.text:
            break
        token = t.text
    _boyut = (time.time(), toplam)
    return toplam


def _durum():
    try:
        return json.load(open(DURUM))
    except Exception:
        return {}


def _tavan_uyarisi(notify, log, boyut):
    d = _durum()
    bugun = datetime.date.today().isoformat()
    if d.get('uyari') == bugun:
        return
    d['uyari'] = bugun
    try:
        os.makedirs(os.path.dirname(DURUM), exist_ok=True)
        json.dump(d, open(DURUM, 'w'))
    except Exception:
        pass
    log(f'R2 tavanı: {boyut / 1024 ** 3:.2f} GB, yeni videolar yalnız Supabase')
    if notify:
        notify(f'☁️ R2 depolama tavanına gelindi ({boyut / 1024 ** 3:.1f}/9 GB).\n'
               'Yeni videolar ücret çıkmasın diye yalnız Supabase\'den sunuluyor; '
               'mevcut R2 videoları çalışmaya devam ediyor.')


def put(path, key, content_type='video/mp4', notify=None, log=print):
    """R2'ye yükler; yüklendiyse Worker adresi, yüklenmediyse None."""
    global _boyut
    if not enabled():
        return None
    try:
        boyut = os.path.getsize(path)
        simdi = toplam_bayt()
        if simdi + boyut > TAVAN:
            simdi = toplam_bayt(taze=True)   # silmeler sonrası kesin ölçüm
            if simdi + boyut > TAVAN:
                _tavan_uyarisi(notify, log, simdi)
                return None
        with open(path, 'rb') as f:
            data = f.read()
        _istek('PUT', key, data=data, headers={
            'content-type': content_type, 'cache-control': 'public, max-age=31536000'})
        _boyut = (_boyut[0], _boyut[1] + boyut) if _boyut else None
        return public_url(key)
    except Exception as e:
        log('R2 yüklenemedi (Supabase adresi kullanılıyor):', key, str(e)[-200:])
        return None


def delete(keys, log=print):
    """R2'den siler (silme ücretsiz); hata akışı durdurmaz."""
    global _boyut
    if not enabled():
        return
    for k in keys or []:
        if not k:
            continue
        try:
            _istek('DELETE', k, timeout=60)
        except Exception as e:
            log('R2 silinemedi:', k, str(e)[-150:])
    _boyut = None


if __name__ == '__main__':
    import sys
    if sys.argv[1:] == ['durum']:
        print('etkin:', enabled())
        print(f'toplam: {toplam_bayt(taze=True) / 1024 ** 2:.1f} MB / tavan {TAVAN / 1024 ** 3:.0f} GB')
