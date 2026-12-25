"""Spiker sesini kelime zamanlarıyla yazıya döker (yerel Whisper, mlx). Ayrı Python ortamında
çalışır (mlx_whisper): python spiker_yazi.py <video> <pencereler.json> <çıktı.json>
pencereler: [[a, b], ...] video saniyesi -> çıktı: [[[baş, son, kelime], ...], ...]"""
import json, subprocess, sys
import numpy as np
import mlx_whisper

MODEL = 'mlx-community/whisper-large-v3-turbo'
src, pj, oj = sys.argv[1:4]
out = []
for a, b in json.load(open(pj)):
    raw = subprocess.run(['/opt/homebrew/bin/ffmpeg', '-v', 'error', '-ss', f'{a:.2f}', '-t', f'{b - a:.2f}', '-i', src,
                          '-vn', '-ac', '1', '-ar', '16000', '-f', 's16le', '-'], capture_output=True, check=True).stdout
    x = np.frombuffer(raw, np.int16).astype(np.float32) / 32768
    kel = []
    if len(x) > 16000:
        r = mlx_whisper.transcribe(x, path_or_hf_repo=MODEL, language='tr', condition_on_previous_text=False,
                                   word_timestamps=True)
        for sg in r['segments']:
            for w in sg.get('words', []):
                kel.append([round(a + w['start'], 2), round(a + w['end'], 2), w['word'].strip()])
    out.append(kel)
    json.dump(out, open(oj, 'w'), ensure_ascii=False)
