"""CANLI SPİKER: canlı kaydın sesini kayıt sürdükçe yazıya döker (yerel Whisper, mlx; 0 TL).

Ayrı Python ortamında çalışır (mlx_whisper; onemli_anlar_bul_model/spiker_yazi.py ile aynı model):
    python spiker_canli.py <kayıt klasörü> <kaydedici pid>
canli_gol.Kayit.baslat başlatır. Kayıt klasöründeki en yeni liste<n>.csv'nin (10 sn'lik parçalar,
yayın saniyesi) yeni parçalarını ~30 sn'de bir, önceki parçadan 8 sn bağlamla yazıya döker;
kelimeler spiker<n>.jsonl'e [akış_baş, akış_son, kelime] satırları olarak eklenir. Böylece gol
girildiğinde spikerin sözleri hazırdır (gol modeli bekletilmez). Kaydedici ölünce kendisi de çıkar.
Kayıt başında geride kalan en çok GERI sn yazıya dökülür (20 dk'nın hepsi gerekmez).
"""
import csv
import json
import os
import subprocess
import sys
import time

import numpy as np
import mlx_whisper

MODEL = 'mlx-community/whisper-large-v3-turbo'
FFMPEG = '/opt/homebrew/bin/ffmpeg'
PARCA = 30          # bir seferde yazıya dökülen yeni ses (sn)
BAGLAM = 8          # önceki sesten bağlam (sn): kelime parça sınırında bölünmesin
SON_PAY = 3         # parçanın son SON_PAY sn'sindeki kelimeler sonraki turda yeniden yazılır
GERI = 8 * 60       # kayıt başında geriye en çok bu kadar
GERIDE = 150        # canlının bu kadar gerisinde kalınırsa aradaki ses atlanır (gol anı geç kalmasın)
# Whisper'ın sessizlikte uydurduğu kalıp cümleler
UYDURMA = ('izlediğiniz için', 'altyazı', 'abone ol', 'teşekkür ederim')


def canli(pid):
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def liste(d):
    ns = [int(f[5:-4]) for f in os.listdir(d) if f.startswith('liste') and f.endswith('.csv') and f[5:-4].isdigit()]
    if not ns:
        return None, []
    n = max(ns)
    out = []
    for j, row in enumerate(csv.reader(open(os.path.join(d, f'liste{n}.csv')))):
        f = os.path.join(d, row[0])
        # Kayıt yayın saniyesiyle (-copyts, 2026-12-25): bağlantının ilk parçası csv'de 0'dan başlar;
        # yayının ilk 20 sn'si değilse atlanır (canli_gol.Kayit.parcalar ile aynı).
        if j == 0 and float(row[2]) - float(row[1]) > 20:
            continue
        if os.path.exists(f):
            out.append((f, float(row[1]), float(row[2])))
    return n, out


def ses(dosyalar, ofset, sure):
    raw = subprocess.run([FFMPEG, '-v', 'error', '-i', 'concat:' + '|'.join(dosyalar), '-ss', f'{ofset:.2f}',
                          '-t', f'{sure:.2f}', '-vn', '-ac', '1', '-ar', '16000', '-f', 's16le', '-'],
                         capture_output=True).stdout
    return np.frombuffer(raw, np.int16).astype(np.float32) / 32768


def main():
    d, pid = sys.argv[1], int(sys.argv[2])
    n_aktif, islenen = None, None
    while canli(pid):
        n, ps = liste(d)
        if not ps:
            time.sleep(5)
            continue
        if n != n_aktif:                              # yeni bağlantı: akış saati sıfırdan
            n_aktif, islenen = n, max(0.0, ps[-1][2] - GERI)
        son = ps[-1][2]
        if son - islenen > GERIDE:                    # makine yavaş (çok maç / ısınma): en yeni sese atla
            print(f'spiker_canli: {round(son - islenen)} sn geride, {round(son - islenen - PARCA)} sn atlandı', flush=True)
            islenen = son - PARCA
        if son - islenen < PARCA and not (son - islenen > 5 and time.time() - os.path.getmtime(ps[-1][0]) > 25):
            time.sleep(4)
            continue
        bas = max(0.0, islenen - BAGLAM)
        bit = min(son, islenen + 2 * PARCA)           # geride kaldıysa iki parça birden
        sec = [p for p in ps if p[2] > bas and p[1] < bit]
        if not sec:
            islenen = bit
            continue
        x = ses([p[0] for p in sec], bas - sec[0][1], bit - bas)
        kel = []
        if len(x) > 16000:
            try:
                r = mlx_whisper.transcribe(x, path_or_hf_repo=MODEL, language='tr',
                                           condition_on_previous_text=False, word_timestamps=True)
                for sg in r['segments']:
                    if any(u in sg.get('text', '').lower() for u in UYDURMA):
                        continue
                    for w in sg.get('words', []):
                        a = bas + w['start']
                        kel.append([round(a, 2), round(bas + w['end'], 2), w['word'].strip()])
            except Exception as e:
                print('spiker_canli: yazıya dökülemedi:', str(e)[-150:], flush=True)
        sinir = bit - SON_PAY                         # son 3 sn: kelime kesilmiş olabilir, sonra yeniden
        yeni = [k for k in kel if islenen <= k[0] < sinir]
        if yeni:
            with open(os.path.join(d, f'spiker{n_aktif}.jsonl'), 'a') as f:
                for k in yeni:
                    f.write(json.dumps(k, ensure_ascii=False) + '\n')
        # Yazıya dökülen aralık (2026-12-26): önemli an taraması bu aralıklarda Whisper'ı yeniden
        # çalıştırmaz (onemli_anlar_bul_model/canli.py); atlanan ses kapsamda olmaz.
        if sinir > islenen:
            with open(os.path.join(d, f'spiker{n_aktif}.kapsam'), 'a') as f:
                f.write(json.dumps([round(islenen, 2), round(sinir, 2)]) + '\n')
        islenen = max(islenen + 1, sinir)


if __name__ == '__main__':
    main()
