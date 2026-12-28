#!/usr/bin/env python3
"""CANLI GOL (0 TL): maç sürerken gol videosu 2-3 dk içinde uygulamada.

Dağıtıcı (launchd, 60 sn; LIVE_GOAL_CLIPS=1): yayın linki olan canlı maçlara birer kaydedici başlatır.
Kaydedici (--mac <id>):
  1. YouTube'a TEK istek (yt-dlp -j) → canlı HLS adresi; ffmpeg tek bağlantıyla 10 sn'lik parçalar
     yazar. Bağlantı koparsa en çok 3 dk'da bir, en çok 6 kez yeniden sorulur.
     TAM KAYIT (Faz D, 2026-12-25; LIVE_FULL_RECORD=0 kapatır): parçalar maç boyunca saklanır, yayın
     saniyesiyle (-copyts: YouTube HLS zaman damgası = parça no × 5 sn = YouTube'daki video saniyesi).
     Kayıt başlama saatinden BAS_PAY önceden başlar, kopunca kaldığı yerden sürer. Maç bitince
     tam_yayin() parçaları streams/<video>/full.mp4 yapar: maç sonu taraması, kesitler, önemli anlar,
     özet ve Kesit Al YouTube'a gitmeden buradan çalışır (saniyeler YouTube'dakiyle aynı). Kayıt
     eksikse (boşluk, disk) yazılmaz, maç sonu eski yoldan YouTube'dan iner. Videolar harici SSD
     takılıysa orada (goal_clips.VIDEO_DIR).
  2. Sorumlu golü girince (match_events) girişten önceki 6 (olmazsa 15) dakika birleştirilir (giriş
     saati yalnız aranan yer, karar koşulu değil). Gol anı adayları: GOL BULMA MODELİ (gol tekrarı / ses),
     spikerin gol sözü, GOAL! yazısı. Her aday bağımsız işaretlerle puanlanır (gol_bulma_modeli/isaretler.py):
     spiker (ana işaret; sözdeki skor bu golün skoru olmalı), GOAL yazısı, gol tekrarı, santra (spikerin
     "santra" demesi), skorbord, yakın çekim. Kesin (puan >= 4, en az iki güçlü işaret) değilse girişten CANLI_SURE
     boyunca YENIDEN sn'de bir yeniden bakılır. Spiker sesi kayıt sürdükçe ayrı süreçte yazıya dökülür
     (gol_bulma_modeli/spiker_canli.py), gol girildiğinde hazırdır.
  3. match_highlights'a gol satırı ('pending') + yedek parça + pencere kaydı → goal_clips.make() ile
     yatay + hikâye MP4.
     GİZLİ MOD (app_settings.live_goal_mode yok / 'gizli'; varsayılan): satır onay bekler, kullanıcılar
     görmez; adminlere Telegram (video bağlantısı, süreler, işaretler). Admin uygulamada onaylayınca
     gizli_yayinla MP4'ü yazar → gol videosu bildirimi o an gider. 'yayin': doğrudan yayına.
  Model golü kesin bulamazsa canlı video yapılmaz (Telegram'a yazılır); maç sonrası normal yol (fast_scan) hazırlar.
  Her karar karne.jsonl'e yazılır (karne.py: doğruluk, süreler).
Maç sonrası: fast_scan tam yayından (canlı kayıt ya da YouTube) golleri yeniden bulur; canlı video yenisi hazır olana kadar
yayında kalır ('yeniden' işareti, bkz. fast_scan.scan_match_local).
"""
import csv
import json
import math
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import goal_clips as g  # noqa: E402
import fast_scan as fs  # noqa: E402

ROOT = fs.CANLI_DURUM         # durum.json, karne, gizli: hep bilgisayarda
KAYIT_KOK = os.path.join(g.VIDEO_DIR, 'canli')   # parçalar + spiker: videoların diski (SSD takılıysa)
PY = sys.executable
SEG = 10                     # parça süresi (sn)
KEEP = 20 * 60               # tam kayıt kapalı / bırakıldıysa saklanan son süre
TAM_KAYIT = os.environ.get('LIVE_FULL_RECORD', '1') != '0'   # maç boyunca sakla → tam yayın (Faz D)
BAS_PAY = 5 * 60             # tam kayıt başlama saatinden (uygulama / maç saati, erken olanı) bu kadar önceden
# 2026-12-26 (kullanıcı): YouTube canlı HLS listesi yalnız SON 60 DK'yı tutar (playlist_duration 3600).
# 2026-12-27 (kullanıcı): kayıt maç detayındaki BAŞLAMA DÜDÜĞÜNÜ bekler (maç saatiyle kendiliğinden başlama
# kaldırıldı: amatör maçlar geç başlıyor, "yayın başladı mı" yoklamaları YouTube bot engeline takıldı).
# Düdükten sonra yayın bulunamazsa YAYIN_ARALIK'ta bir, en çok YAYIN_DENEME kez sorulur; sonra canlı kayıt
# bırakılır (goller maç sonunda tam yayından). PLAN_UYARI'da maç hâlâ başlatılmadıysa Telegram hatırlatır.
YAYIN_DENEME = 4
YAYIN_ARALIK = 5 * 60
PLAN_UYARI = 15 * 60
PLAN_BIRAK = 46 * 60
DISK_MIN = 6e9               # boş yer bunun altına inerse tam kayıt bırakılır (son 20 dk tutulur)
# 2026-12-26 (kullanıcı): kayıt boşluğu yalnız bir golün aranacağı yeri kaçırırsa tam yayın atılır
# (_kacan_goller); eski "en uzun 20 sn / toplam 60 sn" sınırı kaldırıldı.
BITIS_SONRA = 8 * 60         # tam kayıt maç bitince bu kadar sürer (röportaj / Kesit Al); yayın kapanırsa biter
# 2026-12-26 (kullanıcı: "özet maçtan çok kısa süre sonra hazır olsun"): tam yayın maç bitince (yayın
# gecikmesi + son parça payıyla) ERKEN_TAM sn sonra hazırlanır ve maç sonu işi hemen başlatılır; kayıt
# röportaj için BITIS_SONRA'ya kadar sürer, sonunda tam yayın uzun haliyle yenilenir (saniyeler aynı).
ERKEN_TAM = 90
# Canlı önemli an taraması (onemli_anlar_bul_model/canli.py; LIVE_MOMENTS=0 kapatır): AN_ADIM sn yeni kayıt
# birikince bölüm taranır (canlı uçtaki AN_UC sn sonraki bölüme kalır); maç bitince AN_SON sn sonra son bölüm.
AN_ADIM = 10 * 60
AN_UC = 40
AN_SON = 75
AN_DENEME = 3
LAT = 20                     # YouTube canlı gecikmesi (yaklaşık; yalnız start_sec tahmini için)
MAX_REC = 3                  # aynı anda en çok kaydedici
GIRIS_SONRA = 150            # girişten sonrası da aranır: gol tekrarı ve skor değişimi girişten sonra gelebilir
YENIDEN = 30                 # gol kesin değilse yeniden bakma aralığı (sn)
CANLI_SURE = 6 * 60          # girişten bu kadar sonra hâlâ kesin değilse video maç sonuna kalır
GIRIS_PAY = 90               # bulunan an girişten en çok bu kadar sonra olabilir (gecikme tahmini payı)
# YouTube canlıda (12-2026) görüntü ve ses ayrı HLS akışı; tek parça (eski 91-96) biçim kalmadı.
# Çözünürlük fs.FULL_HEIGHT (2026-12-25: 1080p, kesit kalitesi). Parçalar .ts: YouTube aynı boyda VP9
# de veriyor (TS'e girmez) → önce H.264 (avc1) seçilir. 2K/4K yalnız VP9: parça biçimi değişmeli (SSD ile).
_H = fs.FULL_HEIGHT
FMT = (f'bv*[height<={_H}][vcodec^=avc1][protocol*=m3u8]+ba[protocol*=m3u8]'
       f'/bv*[height<={_H}][protocol*=m3u8]+ba[protocol*=m3u8]/best[height<={_H}][protocol*=m3u8]/best[height<={_H}]')


def log(*a):
    print(time.strftime('%H:%M:%S'), 'canlı gol:', *a, flush=True)


def kalite_logu(info):
    """2K denemesi (2026-12-25): canlı yayının sunduğu en yüksek kaliteler log'a yazılır.
    Ek YouTube isteği yok (baslat()'ın zaten aldığı yt-dlp -j cevabı). Kayıt değişmez."""
    try:
        v = [f for f in info.get('formats') or []
             if f.get('vcodec') not in (None, 'none') and f.get('height')]
        hls = [f for f in v if 'm3u8' in (f.get('protocol') or '')]

        def ad(f):
            return f"{f['height']}p{int(f.get('fps') or 0)} {str(f.get('vcodec')).split('.')[0]}"
        en = max(hls, key=lambda f: (f['height'], f.get('fps') or 0), default=None)
        ust = sorted({ad(f) for f in hls if f['height'] > 1080})
        log('canlı kaliteler: HLS en yüksek', ad(en) if en else 'yok',
            '| 2K/4K (HLS):', ', '.join(ust) or 'YOK', f'| {len(v)} görüntü biçimi')
    except Exception as e:
        log('canlı kalite listesi okunamadı:', str(e)[-120:])


def _dir(mid):
    d = os.path.join(ROOT, mid)
    os.makedirs(d, exist_ok=True)
    return d


def _kayit_dir(mid):
    d = os.path.join(KAYIT_KOK, mid)
    os.makedirs(d, exist_ok=True)
    return d


def _vsure(f):
    """Parçadaki görüntünün süresi (sn) ya da None."""
    try:
        return float(subprocess.run([f'{g.BREW}/ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_entries',
                                     'stream=duration', '-of', 'csv=p=0', f], capture_output=True, text=True,
                                    timeout=30).stdout.strip().splitlines()[0])
    except Exception:
        return None


def _durum(mid):
    try:
        return json.load(open(os.path.join(_dir(mid), 'durum.json')))
    except (OSError, ValueError):
        return {}


def _kaydet_durum(mid, d):
    p = os.path.join(_dir(mid), 'durum.json')
    json.dump(d, open(p + '.tmp', 'w'))
    os.replace(p + '.tmp', p)


def _canli_mi(pid):
    try:
        os.kill(pid, 0)
        return True
    except (OSError, TypeError):
        return False


# Maç saati (Türkiye) — match_date + match_time; saat yoksa null.
_PLAN = ("(m.match_date + nullif(substring(m.match_time from '^[0-9]{1,2}:[0-9]{2}'), '')::time) "
         "at time zone 'Europe/Istanbul'")
_UYGUN = """
     and s.ai_clips_enabled is not false and not public.is_demo_league(m.league_id)
     and l.status is distinct from 'passive' and coalesce(l.is_active, true)
     -- taraması kapatılan maç ("atla" işi) canlı da kaydedilmez
     and not exists (select 1 from public.match_highlight_jobs j
                      where j.match_id = m.id and j.mode = 'skip')"""
_MAC_SEC = """
  select m.id, m.status, th.name as home, ta.name as away,
         (select mm.url from public.match_media mm
           where mm.match_id = m.id and mm.media_type = 'Maç Yayın Linki'
           order by mm.created_at desc limit 1) as url,
         extract(epoch from p.plan)::bigint as plan
    from public.matches m
    cross join lateral (select """ + _PLAN + """ as plan) p
    join public.seasons s on s.id = m.season_id
    join public.leagues l on l.id = m.league_id
    join public.teams th on th.id = m.home_team_id
    join public.teams ta on ta.id = m.away_team_id"""
LIVE_SQL = """
select coalesce(json_agg(x), '[]') from (""" + _MAC_SEC + f"""
   where m.deleted_at is null
     -- yalnız başlama düdüğü çalınmış maç (2026-12-27): öncesinde YouTube'a hiç gidilmez
     and m.status in ('live', 'halftime') and m.kickoff_at > now() - interval '3 hours'
""" + _UYGUN + ") x"
# Maç saatinden PLAN_UYARI sonra: başlatılmadı / link yok / yayın bulunamadı uyarısı (maç başına bir kez).
UYARI_SQL = """
select coalesce(json_agg(x), '[]') from (""" + _MAC_SEC + f"""
   where m.deleted_at is null and m.status in ('notStarted', 'live', 'halftime')
     and p.plan between now() - interval '60 minutes' and now() - interval '{PLAN_UYARI} seconds'
""" + _UYGUN + ") x"


def dagit():
    """Canlı maçlara kaydedici başlatır (çalışanı yeniden başlatmaz)."""
    if os.environ.get('LIVE_GOAL_CLIPS') != '1':
        return
    _ssd_uyar()
    gizli_yayinla()
    try:
        maclar = json.loads(g.psql(LIVE_SQL) or '[]')
    except Exception as e:
        log('canlı maçlar okunamadı:', str(e)[-150:])
        return
    calisan = 0
    for m in maclar:
        if _canli_mi(_durum(m['id']).get('pid')):
            calisan += 1
    for m in maclar:
        vid = fs.youtube_id(m.get('url'))
        d = _durum(m['id'])
        if not vid or _canli_mi(d.get('pid')) or d.get('bitti') or d.get('vazgec'):
            continue
        if calisan >= MAX_REC or fs.youtube_blocked() or time.time() < d.get('sonraki', 0):
            continue
        logf = open(os.path.expanduser('~/Library/Logs/ligmasasi-canli-gol.log'), 'a')
        p = subprocess.Popen([PY, os.path.abspath(__file__), '--mac', m['id']], stdout=logf, stderr=logf,
                             start_new_session=True, env=os.environ.copy())
        d['pid'] = p.pid
        _kaydet_durum(m['id'], d)
        calisan += 1
        log('kaydedici başladı:', g.short(m['home']), '-', g.short(m['away']), vid)
    try:
        _baslama_uyarisi()
    except Exception as e:
        log('başlama uyarısı hatası:', str(e)[-150:])


def _baslama_uyarisi():
    """Maç saatinden PLAN_UYARI sonra hâlâ sorun varsa adminlere Telegram (maç başına bir kez):
    uygulamada başlatılmadı / yayın linki yok / YouTube yayını bulunamadı (kayıt başlamadı).
    Bayrak ayrı dosyada (uyari.json): kaydedici durum.json'u kendi kopyasıyla yazar, bayrağı ezmesin."""
    for m in json.loads(g.psql(UYARI_SQL) or '[]'):
        p = os.path.join(_dir(m['id']), 'uyari.json')
        if os.path.exists(p):
            continue
        d = _durum(m['id'])
        vid = fs.youtube_id(m.get('url'))
        neden = []
        if m.get('status') == 'notStarted':
            neden.append('Maç uygulamada hâlâ başlatılmadı: canlı kayıt başlama düdüğünü bekliyor.')
        if not vid:
            neden.append('Maç yayın linki girilmemiş: kayıt yapılamıyor.')
        elif m.get('status') != 'notStarted' and not _canli_mi(d.get('pid')) and not d.get('bitti') \
                and not d.get('vazgec'):
            neden.append('YouTube yayını bulunamadı, kayıt başlamadı (en çok '
                         f'{YAYIN_DENEME} kez denenir).'
                         if not fs.youtube_blocked() else 'YouTube erişim engeli var, kayıt bekliyor.')
        if not neden:
            continue
        saat = time.strftime('%H:%M', time.localtime(int(m['plan']))) if m.get('plan') else '?'
        _bildir(f"⚠️ {m['home']} - {m['away']} (maç saati {saat})\n" + '\n'.join(f'• {x}' for x in neden))
        json.dump({'at': int(time.time()), 'neden': neden}, open(p, 'w'))
        log('başlama uyarısı:', g.short(m['home']), '-', g.short(m['away']), '|', ' '.join(neden))


def _ssd_uyar():
    """Harici SSD takılı ama yazılamıyorsa (macOS izni) adminlere en çok 6 saatte bir."""
    if not g.VIDEO_UYARI:
        return
    p = os.path.join(ROOT, 'ssd_uyari.json')
    try:
        if time.time() - json.load(open(p)).get('at', 0) < 6 * 3600:
            return
    except (OSError, ValueError):
        pass
    os.makedirs(ROOT, exist_ok=True)
    json.dump({'at': time.time()}, open(p, 'w'))
    log('SSD yazılamıyor:', g.VIDEO_UYARI)
    _bildir(f"💾 Harici SSD ({g.SSD_ADI}) takılı ama yazılamıyor; videolar bilgisayarın diskine yazılıyor.\n"
            f"Sistem Ayarları > Gizlilik ve Güvenlik > Tam Disk Erişimi'nde Python'a izin verin.\n({g.VIDEO_UYARI})")


# --- kaydedici ----------------------------------------------------------------------

class Kayit:
    def __init__(self, mid, vid, ko=None, ad=''):
        self.mid, self.vid, self.d = mid, vid, _kayit_dir(mid)
        self.proc, self.rel, self.ts, self.sorgu, self.spk = None, None, None, 0, None
        self.ko, self.ad = ko, ad
        # Yeniden başlatılan kaydedici önceki bağlantıların dosyalarını ezmez (tam kayıt).
        self.n = max(self._listeler(), default=0)
        self.mutlak = True                            # akış sn = yayın sn (-copyts)
        self.eksik, self._disk_t, self.D = None, 0, 5.0
        self.yayin_bitti = False                      # YouTube yayını kapandı (kayıt yayının sonuna kadar)

    def _listeler(self):
        return sorted(int(f[5:-4]) for f in os.listdir(self.d)
                      if f.startswith('liste') and f.endswith('.csv') and f[5:-4].isdigit())

    def _baslangic(self, url):
        """ffmpeg -live_start_index. Tam kayıtta ilk bağlantı başlama saatinden BAS_PAY önce, yeniden
        bağlanınca kaydın kaldığı yer (YouTube canlı oynatma listesi yalnız SON 60 DK'yı tutar — 2026-12-26
        Sarıyer: yayından 65 dk sonra bağlanınca ilk 330 sn yoktu; daha eskiyse en eski parça). Liste
        okunamazsa / tam kayıt kapalıysa son ~10 dk (-120)."""
        if not TAM_KAYIT:
            return '-120'
        try:
            txt = urllib.request.urlopen(url, timeout=20).read().decode('utf-8', 'replace')
            ms = int(re.search(r'#EXT-X-MEDIA-SEQUENCE:(\d+)', txt).group(1))
            self.D = float(re.search(r'#EXTINF:([\d.]+)', txt).group(1)) or 5.0
            n = sum(1 for x in txt.splitlines() if x.strip() and not x.startswith('#'))
        except Exception as e:
            log('oynatma listesi okunamadı:', str(e)[-150:])
            return '-120'
        son = self.tam_son()
        if son is not None:
            # Son parçanın başından: yeni parçalar eskilerle aynı sınırlardan kesilir, boşluk kalmaz
            # (yarım kalan son parçanın yerini yenisi alır, bkz. tam_yayin).
            hedef = son[0]
        elif self.ko and self.rel:
            hedef = self.ko - self.rel - BAS_PAY
        else:
            return '-120'
        i = int((max(0.0, hedef) + 0.01) // self.D) - ms
        return str(max(0, min(i, n - 1)))

    def baslat(self):
        """YouTube'a tek istek: canlı HLS adresi + yayın başlangıcı. Dönen: başladı mı."""
        if fs.youtube_blocked() or self.sorgu >= 6:
            return False
        self.sorgu += 1
        try:
            info = json.loads(subprocess.run(
                [f'{g.BREW}/yt-dlp', '-j', '--no-warnings', '--no-playlist', '-f', FMT,
                 f'https://www.youtube.com/watch?v={self.vid}'],
                capture_output=True, text=True, timeout=90, check=True).stdout)
        except subprocess.CalledProcessError as e:
            fs.note_youtube_error(e.stderr or '')
            log('yayın adresi alınamadı:', (e.stderr or '')[-200:])
            return False
        except Exception as e:
            log('yayın adresi alınamadı:', str(e)[-200:])
            return False
        rf = [f for f in info.get('requested_formats') or [] if f.get('url')]
        vid = next((f['url'] for f in rf if f.get('vcodec') not in (None, 'none')), None)
        aud = next((f['url'] for f in rf if f.get('vcodec') == 'none'), None)
        if not vid:
            vid, aud = info.get('url'), None          # tek parça (görüntü + ses) biçim
        if info.get('live_status') != 'is_live' or not vid:
            log('yayın canlı değil:', info.get('live_status'))
            if info.get('live_status') in ('was_live', 'post_live'):
                self.yayin_bitti = True
            return False
        kalite_logu(info)
        self.rel = info.get('release_timestamp') or info.get('timestamp')
        self.ts = info.get('timestamp')
        bi = self._baslangic(vid)
        self.n += 1
        girdi = ['-live_start_index', bi, '-i', vid]
        harita = ['-map', '0:v:0', '-map', '0:a:0?']
        if aud:                                       # ayrı ses akışı: aynı sıra numarasından başlar
            girdi += ['-live_start_index', bi, '-i', aud]
            harita = ['-map', '0:v:0', '-map', '1:a:0']
        # -copyts: parça saatleri (liste csv) yayın saniyesi = YouTube'daki video saniyesi; görüntü ve
        # ses kendi damgalarıyla eşleşir (ayrı akışlar farklı parçadan başlasa da kaymaz).
        self.proc = subprocess.Popen(
            [f'{g.BREW}/ffmpeg', '-v', 'error', '-copyts', *girdi,
             *harita, '-c', 'copy', '-f', 'segment', '-segment_time', str(SEG),
             '-reset_timestamps', '1', '-segment_list', os.path.join(self.d, f'liste{self.n}.csv'),
             '-segment_list_type', 'csv', os.path.join(self.d, f'k{self.n}_%05d.ts')],
            stdout=subprocess.DEVNULL, stderr=open(os.path.join(self.d, 'ffmpeg.log'), 'a'))
        log('kayıt başladı', self.vid, f'(bağlantı {self.n}, başlangıç parçası {bi})')
        self.spiker_baslat()
        return True

    def spiker_baslat(self):
        """Spiker sesini kayıt sürdükçe yazıya döken süreç (gol_bulma_modeli/spiker_canli.py)."""
        from gol_bulma_modeli.isaretler import WHISPER_PY
        if os.environ.get('LIVE_SPIKER', '1') == '0' or not os.path.exists(WHISPER_PY):
            return
        if self.spk and self.spk.poll() is None:
            return
        self.spk = subprocess.Popen(
            [WHISPER_PY, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'gol_bulma_modeli', 'spiker_canli.py'),
             self.d, str(os.getpid())],
            stdout=open(os.path.join(self.d, 'spiker.log'), 'a'), stderr=subprocess.STDOUT)

    def kelimeler(self, a, b):
        """Spikerin [a, b] akış saniyelerindeki sözleri: [[baş, son, kelime]] (akış sn)."""
        p = os.path.join(self.d, f'spiker{self.n}.jsonl')
        out = []
        try:
            for line in open(p):
                try:
                    k = json.loads(line)
                except ValueError:
                    continue
                if a <= k[0] <= b:
                    out.append(k)
        except OSError:
            pass
        if self.spk is not None and self.spk.poll() is not None:
            self.spiker_baslat()                      # düştüyse yeniden
        return out

    def parcalar(self):
        """[(dosya, akış_baş, akış_son, yazıldığı an)] — tamamlanmış parçalar, sıralı (son bağlantı).
        Bağlantının ilk parçası csv'de 0'dan başlar (-copyts): yayının ilk 20 sn'si değilse atlanır."""
        out = []
        p = os.path.join(self.d, f'liste{self.n}.csv')
        if not os.path.exists(p):
            return out
        for j, row in enumerate(csv.reader(open(p))):
            f = os.path.join(self.d, row[0])
            a, b = float(row[1]), float(row[2])
            if j == 0 and b - a > 2 * SEG:
                continue
            if os.path.exists(f):
                out.append((f, a, b, os.path.getmtime(f)))
        return out

    def tum_parcalar(self):
        """Tüm bağlantıların parçaları [(dosya, yayın_baş, yayın_son)], başa göre sıralı. Bağlantının
        ilk parçasının başı süresinden bulunur (csv 0 yazar)."""
        out = []
        for n in self._listeler():
            try:
                rows = list(csv.reader(open(os.path.join(self.d, f'liste{n}.csv'))))
            except OSError:
                continue
            for j, row in enumerate(rows):
                f = os.path.join(self.d, row[0])
                if not os.path.exists(f):
                    continue
                a, b = float(row[1]), float(row[2])
                if j == 0:
                    v = _vsure(f)
                    if v is None:
                        continue
                    a = b - v
                out.append((f, a, b))
        out.sort(key=lambda x: (x[1], x[2]))
        return out

    def tam_son(self):
        """Kaydın son parçası (yayın_baş, yayın_son), tüm bağlantılar; kayıt yoksa None."""
        son = None
        for n in self._listeler():
            try:
                for j, row in enumerate(csv.reader(open(os.path.join(self.d, f'liste{n}.csv')))):
                    a, b = float(row[1]), float(row[2])
                    if j == 0 and b - a > 2 * SEG:
                        a = b - SEG
                    if son is None or b > son[1]:
                        son = (a, b)
            except (OSError, ValueError, IndexError):
                continue
        return son

    def temizle(self):
        """Tam kayıtta parça silinmez; boş yer DISK_MIN'in altına inerse tam kayıt bırakılır (maç sonu
        YouTube'dan) ve yalnız son KEEP saklanır."""
        if TAM_KAYIT and not self.eksik:
            if time.time() - self._disk_t < 60:
                return
            self._disk_t = time.time()
            try:
                bos = shutil.disk_usage(self.d).free
            except OSError:
                return
            if bos >= DISK_MIN:
                return
            self.eksik = f'disk doldu ({bos / 1e9:.1f} GB boş)'
            log('tam kayıt bırakıldı:', self.eksik)
            _bildir(f"💾 {self.ad}\nCanlı kaydın tamamı saklanamıyor ({self.eksik}); canlı gol videoları sürer, "
                    "maç sonu tam yayın YouTube'dan indirilecek.")
        son = self.tam_son()
        if son is None:
            return
        son = son[1]
        for f, a, b in [(os.path.join(self.d, r[0]), float(r[1]), float(r[2]))
                        for n in self._listeler()
                        for r in csv.reader(open(os.path.join(self.d, f'liste{n}.csv')))]:
            if b < son - KEEP and os.path.exists(f):
                try:
                    os.remove(f)
                except OSError:
                    pass

    def birlestir(self, dakika, out, giris=None):
        """`dakika` dakikalık bölüm tek dosyada: giris (golün girildiği duvar saati) verilirse girişten
        `dakika` dk önce .. GIRIS_SONRA sn sonrası (gol geç işlense de aranan yer kaymaz: 23.12 Albatros
        43' 14 dk geç işlenince son 6 dk'da gol yoktu), yoksa son `dakika` dk.
        Dönen: (dosyanın akış başlangıcı, saat eşlemesi, bölüm canlı uca kadar mı) ya da None."""
        ps = self.parcalar()
        if len(ps) < 6:
            return None
        son = ps[-1][2]
        # Akış saniyesi → duvar saati: son parça yazıldığında (canlı uca yetişmiş) içeriği az önceydi.
        duvar_son = ps[-1][3] - LAT
        uc = son if giris is None else min(son, son - duvar_son + giris + GIRIS_SONRA)
        sec = [p for p in ps if uc - dakika * 60 <= p[1] < uc]
        if len(sec) < 6:
            return None
        lst = out + '.txt'
        with open(lst, 'w') as f:
            f.write('ffconcat version 1.0\n')
            for i, p in enumerate(sec):
                # süre = sonraki parçanın başına kadar: atlanan parça olsa da saniyeler kaymaz
                nxt = sec[i + 1][1] if i + 1 < len(sec) else p[2]
                f.write(f"file '{p[0]}'\nduration {max(p[2], nxt) - p[1]:.6f}\n")
        subprocess.run([f'{g.BREW}/ffmpeg', '-v', 'error', '-y', '-f', 'concat', '-safe', '0', '-i', lst,
                        '-c', 'copy', out], check=True, capture_output=True)
        return sec[0][1], (lambda akis: duvar_son - (son - akis)), uc >= son

    def durdur(self):
        if self.spk and self.spk.poll() is None:
            self.spk.terminate()
        if self.proc and self.proc.poll() is None:
            self.proc.send_signal(signal.SIGINT)
            try:
                self.proc.wait(10)
            except subprocess.TimeoutExpired:
                self.proc.kill()


_KILIT = threading.Lock()      # paralel gol işleme: kopya denetimi + satır ekleme + pencere dosyası
PARALEL = 2                   # aynı anda işlenen gol
_SONRAKI = {}                 # gol id → kesin değildi, yeniden bakılacağı an (duvar saati)


def _saat(ts):
    return time.strftime('%H:%M:%S', time.localtime(ts))


def _sure(sn):
    sn = max(0, round(sn))
    return f'{sn // 60} dk {sn % 60} sn' if sn >= 60 else f'{sn} sn'


def _bildir(metin, dugmeler=None):
    """Adminlere Telegram; dugmeler: [[{'text', 'url'}]] (telegram_notify p_buttons)."""
    try:
        g.psql("select public.telegram_notify(array(select user_id from public.admins where user_id is not null), "
               f"{g.q(metin)}, {g.q(json.dumps(dugmeler or []))}::jsonb)")
    except Exception as e:
        log('Telegram gönderilemedi:', str(e)[-200:])


def _mod():
    """app_settings.live_goal_mode: 'gizli' (varsayılan: video hazırlanır, admin uygulamada onaylayınca
    yayına girer) ya da 'yayin' (kesin bulunan gol doğrudan yayına)."""
    try:
        v = g.psql("select value #>> '{}' from public.app_settings where key = 'live_goal_mode'").strip()
    except Exception:
        v = ''
    return 'yayin' if v == 'yayin' else 'gizli'


def _beklenen(gl, goller, m):
    """Bu golle gelen skor (ev, dep): giriş sırasına göre (GOAL_SQL sırası)."""
    ev = dep = 0
    for x in sorted(goller, key=lambda x: (int(x['minute']), int(x['added'] or 0), x['at'])):
        if (x['team_id'] == m['home_team_id']) != bool(x['own']):
            ev += 1
        else:
            dep += 1
        if x['id'] == gl['id']:
            return ev, dep
    return None


_HARF = {'S': 'spiker', 'Y': 'GOAL yazısı', 'T': 'tekrar', 'N': 'santra', 'K': 'skorbord', 'C': 'yakın çekim'}


def _isaret_metni(ev):
    if not ev:
        return 'işaret yok'
    isr = ev.get('isaret') or {}
    parca = [f"{_HARF[h]} ✓" + (f" ({isr[h]})" if h in ('S',) else '') for h in 'SYTNKC' if h in isr]
    eksik = [_HARF[h] for h in 'SYTNK' if h not in isr]
    return ((' · '.join(parca) or 'yok') + (f" | yok: {', '.join(eksik)}" if eksik else '') + f" | puan {ev['puan']:g}"
            + (f" | ELENDİ: {'; '.join(ev['veto'])}" if ev.get('veto') else ''))


def _isaret_karari(mac, res, src, sk, dur, kel, beklenen, taraf, giris_x, dakika, gl=None, diger=()):
    """Gol anı adayları (model tekrarı/sesi, spiker sözü, GOAL yazısı) işaretlerle puanlanır.
    Dönen: (r, ev) en yüksek puanlı aday (r: {'t', 'kanit', ...}) ya da None (aday yok)."""
    from gol_bulma_modeli import isaretler as I
    if mac is None:
        return None                                   # sinyaller okunamadı: sonra yeniden
    r0 = res[0] if res else {}
    try:
        ad = I.adaylar(mac, r0, kel, beklenen, a=max(0.0, giris_x - dakika * 60), b=dur)
    except Exception as e:
        log('aday çıkarılamadı:', str(e)[-150:])
        ad = [(r0['t'], r0.get('kanit'))] if r0.get('t') is not None else []
    # Birlikte aranan diğer gollerin bulunan anları (±20 sn) bu gole verilmez.
    baska = [x['t'] for x in res[1:] if x.get('t') is not None]
    # gol95 v6 (r): bul_hepsi tekrarı gole UYGULAMA DAKİKASIYLA atar; dakika yayın saatinden kayıksa (8. hafta
    # 6gCg 2. yarı ~9 dk, 7. hafta Qg2 ~5 dk) golün tekrarı bu gole verilmiyor, canlıda T işareti kayboluyordu.
    # Girişe göre aranan penceredeki her doğrulanmış tekrarın gösterdiği an da aday; T en yakın tekrara göre.
    a0 = max(0.0, giris_x - dakika * 60)
    tekrarlar = []
    for e in getattr(mac, 'eslesme', ()):
        if e[3] - e[2] > 30:
            continue
        x = e[2] + 7 if (e[0] - e[3] <= 2 and e[3] - e[2] > 12) else e[3] - 2
        if a0 <= x <= giris_x + GIRIS_PAY and all(abs(x - u) > 20 for u in baska):
            tekrarlar.append(float(x))
    ad = list(ad) + [(x, 'tekrar') for x in tekrarlar]
    ad = sorted((t, kay) for t, kay in ad if all(abs(t - u) > 20 for u in baska))
    if not ad:
        return None
    kume = []                                         # ±8 sn içindeki adaylar tek an
    for t, kay in ad:
        if kume and t - kume[-1][-1][0] <= 8 and t - kume[-1][0][0] <= 15:
            kume[-1].append((t, kay))
        else:
            kume.append([(t, kay)])
    temsil = []
    for kk in kume:
        tk = [x for x in kk if x[1] == 'tekrar']
        sp = [x for x in kk if x[1] in ('spiker', 'goal yazısı')]     # gol95 v1: en erken spiker / GOAL yazısı
        temsil.append((tk or sp or kk)[0] + (sorted({x[1] for x in kk}),))
    try:
        yakin = I.yakin_cekim(sk)
    except Exception:
        yakin = None
    tekrar_t = r0['t'] if r0.get('kanit') == 'tekrar' else None
    adp = I.ad_parcalari((gl or {}).get('ad'))
    digerleri = set()
    for x in diger:
        if gl and x['id'] != gl['id'] and x.get('player_id') != gl.get('player_id'):
            digerleri |= I.ad_parcalari(x.get('ad'))
    digerleri -= adp
    en = None
    for t, kay, kaynaklar in temsil:
        tt = tekrar_t if (tekrar_t is not None and abs(t - tekrar_t) <= 6) else \
            min((x for x in tekrarlar if abs(t - x) <= 6), key=lambda x: abs(t - x), default=None)
        ev = I.degerlendir(mac, t, kel, beklenen, taraf, tt, yakin, ad=adp, digerleri=digerleri)
        ev['t'], ev['kaynak'] = round(t, 1), kaynaklar
        if t > giris_x + GIRIS_PAY:
            # Gol girilmeden önce olur; girişten çok sonraki an başka bir olaydır (giriş saati koşul
            # değil, yalnız bu fiziksel sınır; YouTube gecikmesi tahmini için geniş pay).
            ev['veto'].append('an golün girişinden sonra')
            ev['kesin'] = False
        sira = ev['puan'] - (100 if ev['veto'] else 0)
        if en is None or sira > en[1]['puan'] - (100 if en[1]['veto'] else 0):
            r = dict(r0) if (tekrar_t is not None and abs(t - tekrar_t) < 0.5) else {'t': t, 'kanit': kay}
            en = (r, ev)
    return en


KARNE = os.path.join(ROOT, 'karne.jsonl')


def _karne(m, gl, ev, t, kesin, **ek):
    """Canlı kararın kaydı (karne.py doğruluğu uygulamadaki onay/ret ile hesaplar)."""
    try:
        os.makedirs(ROOT, exist_ok=True)
        with open(KARNE, 'a') as f:
            f.write(json.dumps({'zaman': time.time(), 'match_id': m['id'], 'event_id': gl['id'],
                                'dk': gl['minute'], 'mac': f"{m['home']} - {m['away']}", 'kesin': kesin, 't': t,
                                'puan': (ev or {}).get('puan'), 'isaret': (ev or {}).get('isaret'), **ek},
                               ensure_ascii=False) + '\n')
    except Exception as e:
        log('karne yazılamadı:', str(e)[-120:])


GIZLI = os.path.join(ROOT, 'gizli.json')


def _gizli_oku():
    try:
        return json.load(open(GIZLI))
    except (OSError, ValueError):
        return {}


def _gizli_ekle(hid, m, gl, wu, su, st, en):
    with _KILIT:
        d = _gizli_oku()
        d[hid] = {'match_id': m['id'], 'mac': f"{m['home']} - {m['away']}", 'dk': gl['minute'],
                  'clip': wu, 'story': su, 'start': st, 'end': en, 'zaman': time.time()}
        json.dump(d, open(GIZLI + '.tmp', 'w'))
        os.replace(GIZLI + '.tmp', GIZLI)


def gizli_yayinla():
    """Gizli modda hazırlanan videolardan admin'in uygulamada onayladıkları yayına girer: clip_url /
    story_url yazılır (gol videosu bildirimi bu güncellemeyle gider). Reddedilen, silinen ya da kesiti
    uygulamada değiştirilen (yeni kesit maç sonu yoluyla hazırlanır) kayıt listeden çıkar."""
    with _KILIT:
        d = _gizli_oku()
        if not d:
            return
        try:
            rows = {r['id']: r for r in json.loads(g.psql(
                "select coalesce(json_agg(json_build_object('id', id, 'status', status, 'start', start_sec, "
                "'end', end_sec, 'story', story_url, 'staged', staged_story_url)), '[]') "
                f"from public.match_highlights where id in ({', '.join(g.q(h) for h in d)})") or '[]')}
        except Exception as e:
            log('gizli videolar okunamadı:', str(e)[-150:])
            return
        degisti = False
        for hid, v in list(d.items()):
            r = rows.get(hid)
            if not r or r['status'] == 'rejected' or r['story'] or r['staged'] \
                    or (r['start'], r['end']) != (v['start'], v['end']):
                if r and r['status'] == 'pending' and (r['start'], r['end']) != (v['start'], v['end']):
                    log(f"gizli video: {v['dk']}' kesiti uygulamada değiştirildi; video maç sonu yoluyla")
                del d[hid]
                degisti = True
                continue
            if r['status'] == 'approved':
                g.psql(f"update public.match_highlights set clip_url = {g.q(v['clip'])}, story_url = {g.q(v['story'])}, "
                       f"clip_error = null, clip_released_at = now() where id = {g.q(hid)} and story_url is null")
                log(f"ONAYLANDI → YAYINDA: {v['dk']}' {v['mac']} (hazırlıktan {round(time.time() - v['zaman'])} sn sonra)")
                del d[hid]
                degisti = True
            elif time.time() - v['zaman'] > 3 * 86400:
                del d[hid]
                degisti = True
        if degisti:
            json.dump(d, open(GIZLI + '.tmp', 'w'))
            os.replace(GIZLI + '.tmp', GIZLI)


GOAL_SQL = """
select coalesce(json_agg(x order by x.minute, x.added, x.at), '[]') from (
  select e.id, e.minute, coalesce(e.added_minute, 0) as added, e.team_id, e.player_id,
         coalesce(e.is_own_goal, false) as own,
         (select trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')) from public.players p
           where p.id = e.player_id) as ad,
         -- uygulama created_at'i yerel saatle (+3) yazıyor: gelecekteyse düzelt
         extract(epoch from case when e.created_at > now() + interval '2 minutes'
                                 then e.created_at - interval '3 hours' else e.created_at end) as at
    from public.match_events e where e.match_id = {mid} and e.event_type = 'goal') x
"""
MATCH_SQL = """
select row_to_json(x) from (
  select m.id, m.status, m.home_team_id, m.away_team_id, th.name as home, ta.name as away,
         s.ai_clips_auto_publish is not false as auto_publish,
         extract(epoch from m.kickoff_at)::bigint as ko,
         extract(epoch from """ + _PLAN.replace('{', '{{').replace('}', '}}') + """)::bigint as plan
    from public.matches m join public.seasons s on s.id = m.season_id
    join public.teams th on th.id = m.home_team_id join public.teams ta on ta.id = m.away_team_id
   where m.id = {mid}) x
"""


def golu_isle(k, m, gl, log=log, kuru=None, diger=()):
    """Tek gol: bul → satır → MP4 → yayın. Dönen: True (bitti) / False (sonra yeniden dene).
    diger: maçın diğer golleri; ±15 dk içindekiler modele birlikte verilir (her tekrar tek
    gole: 23.12 Albatros 12'/14' aynı anı almıştı). Arama girişe göre (Kayit.birlestir giris);
    video yalnız işaretlerle kesin bulunan gol için hazırlanır (_isaret_karari), değilse _SONRAKI ile
    yeniden bakılır."""
    import gol_bulma_modeli as gbm
    from gol_bulma_modeli import sinyal
    from gol_bulma_modeli.model import Mac
    if g.psql(f"select count(*) from public.match_highlights where match_event_id = {g.q(gl['id'])} "
              "and status <> 'rejected'").strip() not in ('', '0'):
        return True                                  # bu gole kesit zaten var
    home = (gl['team_id'] == m['home_team_id']) != bool(gl['own'])
    girdi = [{'dk': int(gl['minute']) + int(gl['added'] or 0), 'taraf': 'ev' if home else 'dep'}]
    for x in diger:
        if x['id'] != gl['id'] and abs(int(x['minute']) - int(gl['minute'])) <= 15:
            xh = (x['team_id'] == m['home_team_id']) != bool(x['own'])
            girdi.append({'dk': int(x['minute']) + int(x['added'] or 0), 'taraf': 'ev' if xh else 'dep'})
    neden, ilk, son_ev = 'gol bulunamadı', gl['id'] not in _SONRAKI, None
    for dakika in (6, 15):
        if dakika > 6 and not ilk:
            break                                    # uzun pencere yalnız ilk denemede (girişe göre sabit)
        with tempfile.TemporaryDirectory() as tmp:
            src = os.path.join(tmp, 'son.mp4')
            b = k.birlestir(dakika, src, giris=gl['at'])
            if not b:
                if time.time() - gl['at'] > KEEP - 120:
                    break                            # kayıt artık golü kapsamıyor: maç sonrası yolu
                return False
            bas, duvar, uc = b
            # Otomatik skorbord (tanınmayan yayın): maçta bir kez öğrenilen profil sonraki
            # pencerelerde yeniden aranmaz (gol başına ~25 sn kazanç).
            sk = sinyal.hazirla(src, os.path.join(tmp, 'sinyal'), oto=getattr(k, 'oto', None))
            if sinyal.profil(sk) == 'oto':
                try:
                    from gol_bulma_modeli import skorbord_oto as SO
                    k.oto = SO.OtoProfil.yukle(os.path.join(sk[0], sk[1] + 'oto_profil.npz'))
                except Exception as e:
                    log('skorbord profili saklanamadı:', str(e)[-120:])
            mac = None
            try:
                mac = Mac(sk)
                res = mac.bul_hepsi(girdi)
            except Exception as e:
                log('model çalışmadı:', str(e)[-150:])
                res = [{}]
            dur = float(subprocess.run([f'{g.BREW}/ffprobe', '-v', 'error', '-show_entries', 'format=duration',
                                        '-of', 'csv=p=0', src], capture_output=True, text=True).stdout.strip() or 0)
            # İşaretlerle karar (gol_bulma_modeli/isaretler.py): spiker, GOAL yazısı, tekrar, santra,
            # skorbord, yakın çekim. Giriş saati yalnız aranan yer; skorbord tek başına belirleyici değil.
            kel = [[a - bas, b_ - bas, w] for a, b_, w in k.kelimeler(bas, bas + dur)] \
                if hasattr(k, 'kelimeler') else []
            karar = _isaret_karari(mac, res, src, sk, dur, kel, _beklenen(gl, diger, m), 'ev' if home else 'dep',
                                   giris_x=gl['at'] - duvar(bas), dakika=dakika, gl=gl, diger=diger)
            if karar is None:
                neden = 'gol anı adayı yok'
                continue                             # uzun pencere (gol geç girilmiş olabilir)
            r, ev = karar
            neden, son_ev = 'işaretler yetersiz: ' + _isaret_metni(ev), ev
            if not ev['kesin']:
                break
            # Birlikte aranan diğer gollerden bulunamayanın ('t' yok) penceresi açılmaz;
            # yoksa sıralama hata verir (2026-12-24 Albatros 29'/42'/43' denemesi).
            gbm.pencereler(mac, [r] + [x for x in res[1:] if x.get('t') is not None], src, log)
            if r['e'] > dur - 1 or r['s'] + 22 > dur:
                if uc:
                    return False                     # golün sonrası henüz gelmedi: biraz sonra
                neden = 'kesit kayıt aralığının dışında'
                break
            if getattr(k, 'mutlak', False):          # akış sn = yayın sn (-copyts): birebir
                vod = lambda t: bas + t
            else:
                vod = lambda t: duvar(bas + t) - (k.rel or 0)
            st, en = max(0, int(vod(r['s']))), int(math.ceil(vod(r['e'])))
            if en <= st:
                en = st + 20
            # aynı an başka bir gole verilmişse kopya kesit açılmaz (maç sonrası yol bulur)
            if not kuru:
                _KILIT.acquire()                     # bırakılması: aşağıda satır eklenince
                try:
                    kopya = g.psql(
                        f"select count(*) from public.match_highlights where match_id = {g.q(m['id'])} "
                        f"and kind = 'goal' and status <> 'rejected' and video_id = {g.q(k.vid)} "
                        f"and abs(start_sec - {st}) < 12").strip() not in ('', '0')
                except Exception:
                    _KILIT.release()
                    raise
                if kopya:
                    _KILIT.release()
                    log(f"{gl['minute']}' golü için bulunan an başka gole ait; video maç sonrası hazırlanacak")
                    return True
            if kuru:                                 # deneme: veritabanına yazmadan önizleme kesiti
                g.run([f'{g.BREW}/ffmpeg', '-v', 'error', '-y', '-ss', f"{r['s']:.2f}", '-i', src,
                       '-t', f"{r['e'] - r['s']:.2f}", '-c:v', 'h264_videotoolbox', '-b:v', '8M', '-c:a', 'aac', kuru])
                log(f"KURU: gol {r['t']:.1f} (kaynak sn, {r.get('kanit')}), kesit {r['s']}-{r['e']}, yayın sn {st}-{en} "
                    f"| {_isaret_metni(son_ev)}")
                return True
            row = {'match_id': m['id'], 'kind': 'goal', 'match_event_id': gl['id'],
                   'team_id': m['home_team_id'] if home else m['away_team_id'], 'player_id': gl['player_id'],
                   'minute': gl['minute'], 'added_minute': gl['added'] or None, 'video_id': k.vid,
                   'start_sec': st, 'end_sec': en, 'description': None,
                   'confidence': 'high',
                   # MP4 hazır olana kadar 'pending' (uygulamada görünmez): onaylı ama videosuz satır
                   # uygulamada YouTube'a tahmini saniyeyle gidiyordu. Yayın, MP4 ile birlikte onaylanır.
                   # Gizli modda (live_goal_mode) satır onay bekler; admin uygulamada onaylayınca
                   # gizli_yayinla MP4'ü yazar (bildirim o an gider).
                   'status': 'pending', 'source': 'ai'}
            gizli = _mod() == 'gizli'
            yayinla = gizli or bool(m['auto_publish'])
            try:
                hid = g.psql(f"""
    insert into public.match_highlights (match_id, kind, match_event_id, team_id, player_id, minute,
      added_minute, video_id, start_sec, end_sec, description, confidence, status, source)
    select match_id, kind, match_event_id, team_id, player_id, minute, added_minute, video_id,
           start_sec, end_sec, description, confidence, status, source
      from json_populate_record(null::public.match_highlights, {g.q(json.dumps(row))}::json)
    returning id""").strip().splitlines()[0]
            finally:
                _KILIT.release()
            t_satir = time.time()                    # süre raporu: bulma bitti, video hazırlanıyor
            # Golün kayda (YouTube gecikmesiyle) geldiği duvar saati (parça süresi kadar yaklaşık)
            gol_geldi = duvar(bas + r['t']) + LAT
            # Yedek parça (tam yayın yerine) + model penceresi: goal_clips.cut_source buradan keser.
            ys, ye = max(0.0, r['s'] - g.RESERVE_PAD), min(dur, r['s'] + 30 + g.RESERVE_PAD)
            mp4, info = g._reserve_paths(hid)
            os.makedirs(g.RESERVE_DIR, exist_ok=True)
            g.run([f'{g.BREW}/ffmpeg', '-v', 'error', '-y', '-ss', f'{ys:.2f}', '-i', src, '-t', f'{ye - ys:.2f}',
                   '-c:v', 'h264_videotoolbox', '-b:v', '12M', '-c:a', 'aac', '-b:a', '192k',
                   '-movflags', '+faststart', mp4])
            fark = vod(0) - 0                        # kaynak saniyesi → yayın saniyesi
            json.dump({'video_id': k.vid, 'match_id': m['id'], 'start': ys + fark, 'end': ye + fark,
                       'created': time.time(), 'canli': True}, open(info, 'w'))
            kp = gbm.kayit_yolu(m['id'])
            with _KILIT:
                try:
                    pen = json.load(open(kp))
                except (OSError, ValueError):
                    pen = {}
                pen[str(st)] = [r['s'] + fark, r['e'] + fark]
                json.dump(pen, open(kp, 'w'))
            if not yayinla:
                log('gol satırı onay bekliyor (sezon ayarı); video maç sonrası')
                return True
            q = g.QUERY.replace("and m.status = 'finished'", '').replace(
                "h.status = 'approved'", "h.status in ('approved', 'pending')").format(
                tries=g.MAX_TRIES, extra=f'and h.id = {g.q(hid)}', limit=1)
            c = (json.loads(g.psql(q) or '[]') or [None])[0]
            if not c:
                log('kesit kaydı okunamadı', hid)
                return True
            g.apply_style(c)
            with tempfile.TemporaryDirectory() as t2:
                wide, story = g.make(c, t2)
                key = f"goals/{m['id']}/{hid}"
                wu, su = g.upload(wide, f'{key}.mp4'), g.upload(story, f'{key}_story.mp4')
                if gizli:
                    _gizli_ekle(hid, m, gl, wu, su, st, en)
                else:
                    # Video ve onay tek güncellemede: gol videosu bildirimi (story_url ilk kez dolunca,
                    # onaylıysa) bir kez gider. Atan bilinmiyorsa match_clips_guard onayı geri alır.
                    g.psql(f"update public.match_highlights set status = 'approved', clip_url = {g.q(wu)}, "
                           f"story_url = {g.q(su)}, clip_error = null, clip_released_at = now() "
                           f"where id = {g.q(hid)}")
                try:
                    g.archive(c, wide, story)
                except Exception as e:
                    log('arşiv kopyası yazılamadı:', e)
            if not gizli and g.psql(f"select status from public.match_highlights where id = {g.q(hid)}").strip() != 'approved':
                log(f"{gl['minute']}' videosu hazır; atan bilinmediği için onay bekliyor")
                return True
            simdi = time.time()
            gecikme = round(simdi - gl['at'])
            yayin_fark = gol_geldi - gl['at']        # + : yayın girişin gerisinde
            _karne(m, gl, son_ev, r['t'], True, hid=hid, st=st, en=en, gol_geldi=gol_geldi, giris=gl['at'],
                   hazir=simdi, gizli=gizli)
            log(f"{'GİZLİ HAZIR' if gizli else 'YAYINDA'}: {gl['minute']}' {g.short(m['home'])}-{g.short(m['away'])} "
                f"(girişten {gecikme} sn, golden {round(simdi - gol_geldi)} sn; bulma {round(t_satir - gol_geldi)}, "
                f"video {round(simdi - t_satir)}; yayın−giriş {round(yayin_fark)} sn) | {_isaret_metni(son_ev)}")
            sure = (f"Gol yayında: ~{_saat(gol_geldi)} · giriş: {_saat(gl['at'])} "
                    f"({'yayın girişten ' + _sure(yayin_fark) + ' geride' if yayin_fark >= 0 else 'giriş yayından ' + _sure(-yayin_fark) + ' sonra'})\n")
            if gizli:
                _bildir(
                    f"⚽ {m['home']} - {m['away']}\n{gl['minute']}' gol videosu hazır (GİZLİ: kullanıcılar görmüyor).\n"
                    f"Onaylarsanız hemen yayına girer: uygulamada maçın Gol Kesitleri.\n{sure}"
                    f"Hazır: {_saat(simdi)} → golden {_sure(simdi - gol_geldi)} sonra "
                    f"(bulma {_sure(t_satir - gol_geldi)} · video {_sure(simdi - t_satir)})\n"
                    f"İşaretler: {_isaret_metni(son_ev)}",
                    [[{'text': 'Videoyu İzle', 'url': wu}]])
            else:
                g.notify_admins(
                    f"⚽ {m['home']} - {m['away']}\n{gl['minute']}' gol videosu uygulamada.\n{sure}"
                    f"Uygulamada: {_saat(simdi)} → golden {_sure(simdi - gol_geldi)} sonra\n"
                    f"(bulma {_sure(t_satir - gol_geldi)} · video {_sure(simdi - t_satir)})\n"
                    f"İşaretler: {_isaret_metni(son_ev)}")
            return True
    # Kesin değil: skor değişimi / gol tekrarı henüz gelmemiş olabilir; girişten CANLI_SURE boyunca
    # YENIDEN sn'de bir yeniden bakılır, sonra video maç sonuna kalır (yanlış video yayına girmez).
    if not kuru and time.time() - gl['at'] < CANLI_SURE:
        _SONRAKI[gl['id']] = time.time() + YENIDEN
        log(f"{gl['minute']}' golü henüz kesin değil ({neden}); {YENIDEN} sn sonra yeniden bakılacak")
        return False
    log(f"{gl['minute']}' golü canlıda kesin bulunamadı ({neden}); video maç sonrası hazırlanacak")
    if not kuru:
        _karne(m, gl, son_ev, (son_ev or {}).get('t'), False, neden=neden)
        g.notify_admins(f"⚽ {m['home']} - {m['away']}\n{gl['minute']}' golü canlıda kesin bulunamadı "
                        f"({neden}); video maç sonunda hazırlanacak.")
    return True


def _is_baslat(etiket):
    """launchd işini hemen çalıştırır (com.ligmasasi.goal-clips / mac-ozeti); çalışıyorsa bir şey yapmaz."""
    try:
        subprocess.run(['launchctl', 'kickstart', f'gui/{os.getuid()}/{etiket}'], capture_output=True, timeout=20)
    except Exception as e:
        log('iş başlatılamadı:', etiket, str(e)[-120:])


def _erken_tam(k, m, d, mid):
    """Maç bitince tam yayın (kayıt röportaj için sürer) + maç sonu işi hemen. Dönen: tam_yayin özeti."""
    try:
        oz = tam_yayin(k, m)
    except Exception as e:
        oz = {'eksik': f'hata: {str(e)[-200:]}'}
        log('erken tam yayın hazırlanamadı:', str(e)[-300:])
    d['erken_tam'] = oz
    _kaydet_durum(mid, d)
    if oz.get('eksik'):
        log('erken tam yayın yok:', oz['eksik'], '(kayıt bitince yeniden denenir)')
    else:
        log('tam yayın maç bitince hazır; maç sonu işi başlatıldı (kayıt röportaj için sürüyor)')
        _is_baslat('com.ligmasasi.goal-clips')
    return oz


class AnTarayici:
    """Canlı önemli an taraması (onemli_anlar_bul_model/canli.py) — ayrı süreç, nice 10: kayıt ve canlı
    gol etkilenmez. Çekirdek [an_son, hedef) bölümleri sırayla; başarıda an_son ilerler. Hata: Telegram
    (her denemede), AN_DENEME'de bölüm atlanır (maç sonu taraması kapsar)."""

    def __init__(self, k, d, mid):
        self.k, self.d, self.mid = k, d, mid
        self.p, self.hedef, self.son_mu, self.deneme, self.sonraki = None, None, False, 0, 0
        self.acik = None

    def _acik_mi(self):
        if self.acik is None:
            if os.environ.get('LIVE_MOMENTS', '1') == '0':
                self.acik = False
            else:
                try:
                    self.acik = g.psql("select coalesce(s.ai_moments_enabled, false) from public.matches m "
                                       "join public.seasons s on s.id = m.season_id "
                                       f"where m.id = {g.q(self.mid)}").strip() == 't'
                except Exception as e:
                    log('önemli an ayarı okunamadı:', str(e)[-120:])
                    return False
        return self.acik

    def _bitti_mi(self):
        """Süren tarama bittiyse sonucunu işler. Dönen: süreç hâlâ sürüyor mu."""
        if self.p is None:
            return False
        if self.p.poll() is None:
            return True
        rc, self.p = self.p.returncode, None
        self.d['an_pid'] = None
        if rc == 0:
            self.d['an_son'], self.deneme = self.hedef, 0
            if self.son_mu:
                self.d['an_final'] = True
        else:
            self.deneme += 1
            hata = ''
            try:
                hata = open(os.path.join(self.k.d, 'an_hata.txt')).read().strip()[-160:]
            except OSError:
                pass
            log(f'canlı önemli an taraması hata verdi (deneme {self.deneme}/{AN_DENEME}):', hata)
            atla = self.deneme >= AN_DENEME
            _bildir(f"⚠️ {self.k.ad}\nCanlı önemli an taraması hata verdi "
                    f"(deneme {self.deneme}/{AN_DENEME}): {hata or 'bilinmeyen hata'}\n"
                    + ("Bu bölüm atlandı; maç sonu taraması kapsar." if atla else "1 dk sonra yeniden denenecek."))
            if atla:
                self.d['an_son'], self.deneme = self.hedef, 0
                if self.son_mu:
                    self.d['an_final'] = True
            self.sonraki = time.time() + 60
        _kaydet_durum(self.mid, self.d)
        return False

    def adim(self, m, bitis, zorla=False):
        if not self._acik_mi() or self._bitti_mi() or self.d.get('an_final') or time.time() < self.sonraki:
            return
        if not self.k.rel:
            return
        son = self.k.tam_son()
        if not son:
            return
        uc = son[1]
        an_son = self.d.get('an_son')
        if an_son is None:
            ps = self.k.tum_parcalar()
            if len(ps) < 6:
                return
            an_son = ps[0][1]
            if self.k.ko:
                an_son = max(an_son, self.k.ko - self.k.rel - 60)
        son_mu = bool(bitis) and (zorla or time.time() - bitis > AN_SON)
        if son_mu:
            hedef = uc
        elif uc - AN_UC - an_son >= AN_ADIM:
            hedef = uc - AN_UC
        else:
            return
        if hedef - an_son < 20:
            self.d['an_son'], self.d['an_final'] = an_son, son_mu
            return
        bas = max(0.0, an_son - 150)
        self.hedef, self.son_mu = hedef, son_mu
        hp = os.path.join(self.k.d, 'an_hata.txt')
        try:
            os.remove(hp)
        except OSError:
            pass
        cmd = ['/usr/bin/nice', '-n', '10', PY, '-W', 'ignore', '-c',
               'import sys, traceback\n'
               'from onemli_anlar_bul_model import canli\n'
               'try:\n'
               f'    canli.bolum_tara({self.mid!r}, {self.k.vid!r}, {float(self.k.rel)!r}, {bas!r}, {uc!r}, '
               f'{float(an_son)!r}, {float(hedef)!r})\n'
               'except Exception as e:\n'
               '    traceback.print_exc()\n'
               f'    open({hp!r}, "w").write(f"{{type(e).__name__}}: {{e}}")\n'
               '    sys.exit(1)\n']
        self.p = subprocess.Popen(cmd, cwd=os.path.dirname(os.path.abspath(__file__)))
        self.d['an_pid'] = self.p.pid
        _kaydet_durum(self.mid, self.d)
        log(f"canlı önemli an taraması: {int(an_son)}-{int(hedef)} sn{' (son bölüm)' if son_mu else ''}")

    def son(self, m, bitis, bekle=15 * 60):
        """Kayıt biterken: süren tarama beklenir; son bölüm taranmadıysa taranır (parçalar silinmeden)."""
        t = time.time()
        for _ in range(2):
            while self._bitti_mi() and time.time() - t < bekle:
                time.sleep(5)
            if self.d.get('an_final') or not bitis or time.time() - t > bekle:
                break
            self.sonraki = 0
            self.adim(m, bitis, zorla=True)
            if self.p is None:
                break
        while self._bitti_mi() and time.time() - t < bekle:
            time.sleep(5)
        if self.p is not None and self.p.poll() is None:
            self.p.terminate()


def kaydedici(mid):
    m = json.loads(g.psql(MATCH_SQL.format(mid=g.q(mid))) or 'null')
    url = g.psql(f"select url from public.match_media where match_id = {g.q(mid)} and media_type = 'Maç Yayın Linki' "
                 "order by created_at desc limit 1").strip()
    vid = fs.youtube_id(url)
    d = _durum(mid)
    d['pid'] = os.getpid()
    _kaydet_durum(mid, d)
    # Başlama saati: uygulamadaki başlama düdüğü (kayıt BAS_PAY öncesinden alır); yoksa maç saati.
    ref = (m or {}).get('ko') or (m or {}).get('plan')
    k = Kayit(mid, vid, ko=ref, ad=f"{(m or {}).get('home')} - {(m or {}).get('away')}")
    d['klasor'] = k.d
    if not k.baslat():
        # Düdükten sonra yayın bulunamadı: YAYIN_ARALIK'ta bir, en çok YAYIN_DENEME kez (engel sayılmaz:
        # engelde dagit zaten beklemez, baslat istek atmadan döner).
        if not fs.youtube_blocked():
            d['deneme'] = d.get('deneme', 0) + 1
        if d.get('deneme', 0) >= YAYIN_DENEME:
            d.update(pid=None, vazgec=True)
            _kaydet_durum(mid, d)
            log('kayıt bırakıldı', mid[:8], f'(YouTube yayını {YAYIN_DENEME} denemede bulunamadı)')
            _bildir(f"⏹️ {k.ad}\nYouTube yayını {YAYIN_DENEME} denemede bulunamadı: canlı kayıt yok. "
                    "Goller maç sonunda tam yayından bulunur.")
            return
        d.update(pid=None, sonraki=time.time() + YAYIN_ARALIK)
        _kaydet_durum(mid, d)
        return
    d.pop('deneme', None)
    islenen = set(d.get('islenen', []))
    isleniyor, havuz = {}, ThreadPoolExecutor(max_workers=PARALEL)
    bas = time.time()
    son_deneme, bitis = 0, None
    an = AnTarayici(k, d, mid)
    erken = None                                     # maç bitince hazırlanan tam yayın (ERKEN_TAM)
    while time.time() - bas < 3 * 3600:
        time.sleep(10)
        k.temizle()
        try:
            gizli_yayinla()                          # onaylanan gizli videolar hemen yayına
        except Exception as e:
            log('gizli yayın hatası:', str(e)[-150:])
        if k.proc.poll() is not None:                # bağlantı koptu / yayın bitti
            if bitis or k.sorgu >= 6:
                break
            if time.time() - son_deneme >= 180:      # YouTube'a en çok 3 dk'da bir
                son_deneme = time.time()
                k.baslat()
        try:
            m = json.loads(g.psql(MATCH_SQL.format(mid=g.q(mid))) or 'null') or m
            goller = json.loads(g.psql(GOAL_SQL.format(mid=g.q(mid))) or '[]')
        except Exception as e:
            log('veritabanı okunamadı:', str(e)[-150:])
            continue
        # Maç saatiyle başlayan kayıt: maç ertelendi / iptal ya da PLAN_BIRAK'ta hâlâ başlatılmadıysa bırakılır
        # (bitti yazılmaz: maç sonradan başlatılırsa kayıt yeniden başlar).
        if m.get('status') in ('postponed', 'cancelled') or (
                m.get('status') == 'notStarted' and m.get('plan') and time.time() > int(m['plan']) + PLAN_BIRAK):
            havuz.shutdown(wait=False)
            k.durdur()
            shutil.rmtree(k.d, ignore_errors=True)
            d.update(pid=None, sonraki=time.time() + 60)
            _kaydet_durum(mid, d)
            neden = 'maç ertelendi / iptal' if m.get('status') != 'notStarted' else \
                f'maç saatinden {PLAN_BIRAK // 60} dk sonra uygulamada hâlâ başlatılmadı'
            log('kayıt bırakıldı', mid[:8], f'({neden}); parçalar silindi')
            _bildir(f"⏹️ {k.ad}\nKayıt durduruldu: {neden}. Maç uygulamada başlatılırsa kayıt yeniden başlar.")
            return
        # Goller paralel işlenir (en çok PARALEL): art arda girilen gol öncekini beklemez.
        for gl in goller:
            if gl['id'] in islenen or gl['id'] in isleniyor or time.time() - gl['at'] < 20:
                continue
            if time.time() < _SONRAKI.get(gl['id'], 0):  # kesin değildi: yeniden bakma zamanı gelmedi
                continue
            if gl['at'] < bas - 15 * 60:             # kayıttan çok önce girilmiş gol: maç sonrası yolu
                islenen.add(gl['id'])
                continue
            if len(isleniyor) >= PARALEL:
                break
            isleniyor[gl['id']] = havuz.submit(golu_isle, k, m, gl, log, None, list(goller))
        for gid, fut in list(isleniyor.items()):
            if not fut.done():
                continue
            del isleniyor[gid]
            try:
                if fut.result():
                    islenen.add(gid)
            except Exception as e:
                log('gol işlenemedi:', str(e)[-300:])
                gl_try = d.setdefault('hata', {})
                gl_try[gid] = gl_try.get(gid, 0) + 1
                if gl_try[gid] >= 3:
                    islenen.add(gid)
            d['islenen'] = sorted(islenen)
            _kaydet_durum(mid, d)
        if m.get('status') == 'finished' and not bitis:
            bitis = time.time()
        try:
            an.adim(m, bitis)
        except Exception as e:
            log('canlı önemli an zamanlayıcı hatası:', str(e)[-200:])
        if TAM_KAYIT and bitis and erken is None and time.time() - bitis > ERKEN_TAM:
            erken = _erken_tam(k, m, d, mid)
        if bitis and time.time() - bitis > (BITIS_SONRA if TAM_KAYIT else 240) \
                and all(gl['id'] in islenen for gl in goller):
            break
    havuz.shutdown(wait=True)                        # süren gol işleri biter
    for gid, fut in isleniyor.items():
        try:
            if fut.result():
                islenen.add(gid)
        except Exception as e:
            log('gol işlenemedi:', str(e)[-300:])
    k.durdur()
    try:
        an.son(m, bitis)                             # son bölüm (yayın erken kapandıysa) + süren tarama
    except Exception as e:
        log('canlı önemli an son bölüm hatası:', str(e)[-200:])
    tam = None
    if TAM_KAYIT:
        # pid durumda kalır: fast_scan (maç sonu) tam yayın hazırlanırken YouTube'a gitmez, bekler.
        yenile = bool(erken) and not erken.get('eksik')
        d.update(islenen=sorted(islenen), tam='hazırlanıyor')
        _kaydet_durum(mid, d)
        try:
            tam = tam_yayin(k, m, yenile=yenile)
        except Exception as e:
            tam = {'eksik': f'hata: {str(e)[-200:]}'}
            log('tam yayın hazırlanamadı:', str(e)[-300:])
        if tam.get('eksik') and yenile:
            log('tam yayın röportajla yenilenemedi (maç bitince hazırlanan kalır):', tam['eksik'])
            tam = dict(erken, yenilenemedi=tam['eksik'])
        elif tam.get('eksik'):
            _bildir(f"⚠️ {k.ad}\nCanlı kayıttan tam yayın hazırlanamadı ({tam['eksik']}); "
                    "maç sonu tam yayın YouTube'dan indirilecek.")
    d.update(pid=None, bitti=True, islenen=sorted(islenen), tam=tam)
    _kaydet_durum(mid, d)
    for f in os.listdir(k.d):                        # parçalar silinir (tam yayın / yedek parçalar ayrı yerde)
        if f.endswith('.ts'):
            try:
                os.remove(os.path.join(k.d, f))
            except OSError:
                pass
    log('kayıt bitti', mid[:8], f'{len(islenen)} gol', f'| tam yayın: {tam}' if TAM_KAYIT else '')


def _kacan_goller(sec, m, rel):
    """Kaydın kaçırdığı goller (2026-12-26 kullanıcı kuralı: kayıt yalnız gol dakikasını kaçırdıysa atılır,
    başka boşluk kaydı bozmaz; boşlukta son kare durur). Gol penceresi = maç sonu taramasının ilk baktığı yer:
    uygulamadaki dakika ±fs.NARROW (fs._windows, yayın saniyesi). Pencerede 1 sn'den uzun kayıtsız yer varsa
    gol kaçmış sayılır. Dönen: ["3'", ...]; başlama saati / dakika yoksa nedeni (eski yol: YouTube)."""
    if not (m and m.get('ko') and rel):
        return ['başlama saati bilinmiyor']
    ek = json.loads(g.psql(
        "select row_to_json(x) from (select extract(epoch from m.second_half_at)::bigint as sh, "
        "coalesce(nullif(s.match_period_duration, 0), 45) as period from public.matches m "
        f"join public.seasons s on s.id = m.season_id where m.id = {g.q(m['id'])}) x") or 'null') or {}
    goller = json.loads(g.psql(GOAL_SQL.format(mid=g.q(m['id']))) or '[]')
    if any(gl.get('minute') is None for gl in goller):
        return ['dakikasız gol']
    period = int(ek.get('period') or 45)
    ko = int(m['ko'])
    sh = ek.get('sh') or ko + (period + 10) * 60     # 2. yarı saati yoksa tahmin (devre arası ~10 dk)
    kacan = []
    for w in fs._windows(goller, period, ko, sh, fs.NARROW):
        a, b = max(0.0, w['start'] - rel), w['end'] - rel
        acik, t = 0.0, a
        for _, x, y in sec:                          # sec yayın saniyesine göre sıralı, örtüşmesiz
            if y <= t:
                continue
            if x >= b:
                break
            if x > t + 0.5:
                acik += x - t
            t = max(t, y)
        if t < b - 0.5:
            acik += b - t
        if acik > 1:
            kacan += [f"{gl['minute']}'" for gl in w['goals'] if f"{gl['minute']}'" not in kacan]
    return kacan


def tam_yayin(k, m, yenile=False):
    """Faz D (2026-12-25): maç boyunca tutulan canlı kayıttan maçın tam yayını streams/<video>/full.mp4;
    maç sonu taraması, MP4'ler, önemli anlar, özet ve Kesit Al YouTube'a gitmeden buradan çalışır.
    Parçalar yayın saniyesiyle kayıtlı (-copyts; YouTube HLS damgası = parça no × 5 sn): dosyanın saniyesi
    YouTube'daki video saniyesiyle aynıdır (uygulamada kesit düzenleme YouTube oynatıcısıyla yapılır).
    Bağlantılar arası örtüşen parça atılır; boşlukta son kare durur, yayın başından kayda kadar ilk kare
    durur (saniye hizası korunur, ölçüm 2026-12-25: 1 kare sapma). Maç içinde (başlama − 1 dk .. kayıt
    sonu) kayıt bir golün aranacağı yeri kaçırdıysa (_kacan_goller), disk dolduysa ya da maç bitmeden kayıt durduysa
    yazılmaz: maç sonu eski yoldan YouTube'dan iner. Dönen: özet (eksik: neden).
    yenile: maç bitince erken hazırlanan tam yayın (ERKEN_TAM) röportajla birlikte uzun haliyle yenilenir
    (maç sonu işleri bu arada dosyayı kullanıyor olabilir: açık dosya etkilenmez, saniyeler aynı)."""
    t0 = time.time()
    if k.eksik:
        return {'eksik': k.eksik}
    if not k.vid:
        return {'eksik': 'yayın yok'}
    rows = k.tum_parcalar()
    if not rows:
        return {'eksik': 'kayıt yok'}
    sec = []
    for f, a, b in rows:
        if sec and b <= sec[-1][2] + 0.5:
            continue                                 # öncekilerce kapsanıyor (yeniden bağlantı)
        if sec and a <= sec[-1][1] + 0.5:
            sec[-1] = (f, a, b)                      # aynı yerden başlayan daha uzun parça (yarım kalanın yerine)
            continue
        if sec and a < sec[-1][2] - 0.5:
            continue                                 # kısmi örtüşme (nadir): atlanır, boşluk sayılır
        sec.append((f, a, b))
    ko_s = (int(m['ko']) - k.rel) if (m and m.get('ko') and k.rel) else None
    bas0 = max(0.0, ko_s - 60) if ko_s is not None else sec[0][1]
    bosluk = [(bas0, sec[0][1])] if sec[0][1] > bas0 + 1 else []
    bosluk += [(x[2], y[1]) for x, y in zip(sec, sec[1:]) if y[1] - x[2] > 0.5]
    en_uzun = max((y - x for x, y in bosluk), default=0.0)
    toplam = sum(y - x for x, y in bosluk)
    boyut = sum(os.path.getsize(f) for f, _, _ in sec)
    ozet = {'bas': round(sec[0][1], 1), 'son': round(sec[-1][2], 1), 'parca': len(sec),
            'bosluk': round(toplam, 1), 'en_uzun': round(en_uzun, 1), 'gb': round(boyut / 1e9, 2)}
    if (m or {}).get('status') != 'finished' and not k.yayin_bitti:
        ozet['eksik'] = 'maç bitmeden kayıt durdu'
    else:
        kacan = _kacan_goller(sec, m, k.rel)
        if kacan:
            ozet['eksik'] = f"kayıt gol anını kaçırdı ({', '.join(kacan)}); boşluk en uzun {round(en_uzun)} sn"
    hedef = fs._dir(k.vid)
    meta = fs._meta(k.vid)
    if not ozet.get('eksik'):
        if fs.local_source(k.vid) and not yenile:
            ozet['eksik'] = 'tam yayın zaten var'
        elif meta.get('match_id') not in (None, m['id']):
            ozet['eksik'] = 'yayın başka maçla paylaşılıyor'
        else:
            try:
                bos = shutil.disk_usage(k.d).free
            except OSError:
                bos = 0
            if bos < boyut + 2e9:
                ozet['eksik'] = f'disk dolu ({bos / 1e9:.1f} GB boş)'
    if ozet.get('eksik'):
        return ozet
    os.makedirs(hedef, exist_ok=True)
    lst = os.path.join(k.d, 'tam.txt')
    with open(lst, 'w') as f:
        f.write('ffconcat version 1.0\n')
        if sec[0][1] > 0.5:
            # Yayının başından kayda kadar ilk kare durur: dosya 0. saniyeden başlar, saniyeler YouTube'la aynı.
            ilk = float(subprocess.run([f'{g.BREW}/ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_entries',
                                        'stream=start_time', '-of', 'csv=p=0', sec[0][0]],
                                       capture_output=True, text=True).stdout.strip().splitlines()[0])
            f.write(f"file '{sec[0][0]}'\noutpoint {ilk + 0.04:.3f}\nduration {sec[0][1]:.6f}\n")
        for i, (p, a, b) in enumerate(sec):
            nxt = sec[i + 1][1] if i + 1 < len(sec) else b
            f.write(f"file '{p}'\nduration {max(b, nxt) - a:.6f}\n")
    gecici = os.path.join(hedef, 'full.canli.mp4')
    subprocess.run([f'{g.BREW}/ffmpeg', '-v', 'error', '-y', '-f', 'concat', '-safe', '0', '-i', lst,
                    '-c', 'copy', gecici], check=True, capture_output=True, timeout=3600)
    sure = float(subprocess.run([f'{g.BREW}/ffprobe', '-v', 'error', '-show_entries', 'format=duration',
                                 '-of', 'csv=p=0', gecici], capture_output=True, text=True).stdout.strip() or 0)
    if abs(sure - sec[-1][2]) > 5:
        os.remove(gecici)
        ozet['eksik'] = f'birleştirilen dosya {round(sure)} sn, beklenen {round(sec[-1][2])} sn'
        return ozet
    os.replace(gecici, os.path.join(hedef, 'full.mp4'))
    ozet['hazirlama'] = round(time.time() - t0)
    meta = fs._meta(k.vid)          # taze: maç sonu işi (erken tam yayından) bu arada yazmış olabilir
    info = dict(meta.get('info') or {})
    info.update(release_timestamp=k.rel, timestamp=k.ts, duration=int(sec[-1][2]))
    meta.update(match_id=m['id'], ko=int(m['ko']) if m.get('ko') else None, info=info, canli_kayit=ozet)
    fs._save_meta(k.vid, meta)
    log(f"tam yayın canlı kayıttan hazır: {k.ad} {round(sure / 60)} dk, {ozet['gb']} GB, "
        f"boşluk {ozet['bosluk']} sn, {ozet['hazirlama']} sn")
    return ozet


def karne(gun=14):
    """Canlı gol karnesi (son `gun` gün): canlıda hazırlanan videoların uygulamadaki sonucu.
    doğru = admin onayladı (ya da maç sonu kesitiyle >= 8 sn örtüşüyor), yanlış = reddedildi /
    örtüşmüyor, düzeltildi = admin kesiti değiştirdi. Kullanım: canli_gol.py --karne [gün]"""
    try:
        kay = [json.loads(x) for x in open(KARNE) if x.strip()]
    except OSError:
        print('karne boş')
        return
    kay = [k for k in kay if k['zaman'] > time.time() - gun * 86400]
    hids = [k['hid'] for k in kay if k.get('hid')]
    evs = list({k['event_id'] for k in kay})
    db = json.loads(g.psql(
        "select json_build_object("
        "'h', (select coalesce(json_object_agg(id, json_build_object('s', status, 'r', reviewed_by is not null, "
        "'a', start_sec, 'b', end_sec)), '{}') from public.match_highlights where id in ("
        + (', '.join(g.q(h) for h in hids) or 'null') + ")), "
        "'e', (select coalesce(json_object_agg(match_event_id, json_build_array(start_sec, end_sec)), '{}') "
        "from public.match_highlights where kind = 'goal' and status = 'approved' and match_event_id in ("
        + (', '.join(g.q(e) for e in evs) or 'null') + ")))") or '{}')
    sat, top = {}, {'gol': 0, 'hazir': 0, 'dogru': 0, 'yanlis': 0, 'duzelt': 0, 'bekliyor': 0, 'sure': []}
    for k in kay:
        mc = sat.setdefault(k['mac'], {x: (0 if x != 'sure' else []) for x in top})
        for d in (mc, top):
            d['gol'] += 1
        if not k.get('kesin') or not k.get('hid'):
            continue
        h, son = db['h'].get(k['hid']), db['e'].get(k['event_id'])
        if h and h['s'] == 'approved' and h['r']:
            sonuc = 'duzelt' if (h['a'], h['b']) != (k.get('st'), k.get('en')) else 'dogru'
        elif h and h['s'] == 'rejected':
            sonuc = 'yanlis'
        elif h and h['s'] == 'pending':
            sonuc = 'bekliyor'
        elif son and k.get('st') is not None:
            sonuc = 'dogru' if min(son[1], k['en']) - max(son[0], k['st']) >= 8 else 'yanlis'
        else:
            sonuc = 'bekliyor'
        for d in (mc, top):
            d['hazir'] += 1
            d[sonuc] += 1
            if k.get('hazir') and k.get('gol_geldi'):
                d['sure'].append(k['hazir'] - k['gol_geldi'])
    for ad, d in list(sat.items()) + [('TOPLAM', top)]:
        sr = sorted(d['sure'])
        print(f"{ad}: {d['gol']} gol, canlıda hazır {d['hazir']} | doğru {d['dogru']} · yanlış {d['yanlis']} · "
              f"düzeltildi {d['duzelt']} · bekliyor {d['bekliyor']}"
              + (f" | golden hazır: medyan {_sure(sr[len(sr) // 2])}, en uzun {_sure(sr[-1])}" if sr else ''))


if __name__ == '__main__':
    if len(sys.argv) > 2 and sys.argv[1] == '--mac':
        kaydedici(sys.argv[2])
    elif len(sys.argv) > 1 and sys.argv[1] == '--karne':
        karne(int(sys.argv[2]) if len(sys.argv) > 2 else 14)
    else:
        dagit()
