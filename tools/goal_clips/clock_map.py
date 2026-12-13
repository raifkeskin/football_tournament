"""Skorbord saati ↔ yayın saniyesi eşlemesi (kullanıcı kesiti için).

Tam yayından dakikada bir kare alınır, üst şerit Apple Vision ile okunur
(yerel, ücretsiz), "58:45" gibi saat yakalanır. Sonuç [[video_sn, saat_sn], ...]
listesi: uygulama kullanıcının yazdığı dk:sn'yi bununla yayın saniyesine,
"Şu An"daki yayın saniyesini dk:sn'ye çevirir. Saat bulunamayan yayında
liste boş kalır (uygulama yayın süresini kullanır).
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import tempfile

BREW = '/opt/homebrew/bin'
BIN_DIR = os.path.expanduser('~/Library/Caches/LigMasasi/bin')
OCR_BIN = os.path.join(BIN_DIR, 'clock_ocr')
CLOCK_RE = re.compile(r'(?<!\d)(\d{1,3})\s*[:.]\s*(\d{2})(?!\d)')
STEP = 60          # kaç saniyede bir kare
CROP_H = 0.22      # üst şeridin yüksekliği (kare oranı)
MAX_CLOCK = 130 * 60

_SWIFT = r"""import Foundation
import Vision
import AppKit

func ocr(_ path: String) -> [String] {
    guard let img = NSImage(contentsOf: URL(fileURLWithPath: path)),
          let tiff = img.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let cg = rep.cgImage else { return [] }
    var lines: [String] = []
    let req = VNRecognizeTextRequest { r, _ in
        for o in (r.results as? [VNRecognizedTextObservation]) ?? [] {
            if let t = o.topCandidates(1).first { lines.append(t.string) }
        }
    }
    req.recognitionLevel = .accurate
    req.usesLanguageCorrection = false
    try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
    return lines
}

var out: [String: [String]] = [:]
for p in CommandLine.arguments.dropFirst() { out[p] = ocr(p) }
let d = try! JSONSerialization.data(withJSONObject: out, options: [])
print(String(data: d, encoding: .utf8)!)
"""


def _ocr_bin():
    if os.path.exists(OCR_BIN):
        return OCR_BIN
    os.makedirs(BIN_DIR, exist_ok=True)
    src = OCR_BIN + '.swift'
    with open(src, 'w') as f:
        f.write(_SWIFT)
    cache = os.path.join(tempfile.gettempdir(), 'ligmasasi_swift_cache')
    os.makedirs(cache, exist_ok=True)
    r = subprocess.run(['/usr/bin/swiftc', '-O', '-module-cache-path', cache, src, '-o', OCR_BIN],
                       capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError('clock_ocr derlenemedi: ' + (r.stderr or '')[-300:])
    return OCR_BIN


def _duration(path):
    r = subprocess.run([f'{BREW}/ffprobe', '-v', 'error', '-show_entries', 'format=duration',
                        '-of', 'csv=p=0', path], capture_output=True, text=True)
    return float(r.stdout.strip() or 0)


def _clock(lines):
    """Satırlardaki maç saati (sn) ya da None. Birden çok adayda en büyüğü
    değil, ilk geçerli olan (skorbordun saati genelde tek)."""
    for ln in lines:
        for m in CLOCK_RE.finditer(ln):
            mm, ss = int(m.group(1)), int(m.group(2))
            if ss < 60 and mm * 60 + ss <= MAX_CLOCK:
                return mm * 60 + ss
    return None


def _clean(samples):
    """Okuma hatalarını atar: komşu örneklerle aynı farkı (video - saat)
    tutmayan örnek düşer. Devre arası ve uzatmalarda fark değişebilir; bu
    yüzden küresel değil, komşu karşılaştırması."""
    out = []
    for i, (v, c) in enumerate(samples):
        d = v - c
        near = [samples[j] for j in (i - 2, i - 1, i + 1, i + 2) if 0 <= j < len(samples)]
        if sum(1 for (v2, c2) in near if abs((v2 - c2) - d) <= 4) >= 1:
            out.append([int(v), int(c)])
    return out


def build(path, step=STEP, log=print):
    """Tam yayın için [[video_sn, saat_sn], ...] (artan video saniyesi)."""
    dur = _duration(path)
    if dur <= 0:
        return []
    binp = _ocr_bin()
    samples = []
    with tempfile.TemporaryDirectory() as tmp:
        times = list(range(30, int(dur) - 5, step))
        pngs = []
        for t in times:
            png = os.path.join(tmp, f'{t}.png')
            subprocess.run([f'{BREW}/ffmpeg', '-v', 'error', '-y', '-ss', str(t), '-i', path,
                            '-frames:v', '1', '-vf', f'crop=iw:ih*{CROP_H}:0:0,scale=1280:-2', png],
                           capture_output=True)
            if os.path.exists(png):
                pngs.append((t, png))
        for i in range(0, len(pngs), 40):
            part = pngs[i:i + 40]
            r = subprocess.run([binp] + [p for _, p in part], capture_output=True, text=True,
                               timeout=300)
            res = json.loads(r.stdout or '{}')
            for t, p in part:
                c = _clock(res.get(p) or [])
                if c is not None:
                    samples.append((t, c))
    clean = _clean(samples)
    log(f'saat eşlemesi: {len(times)} kare, {len(samples)} okundu, {len(clean)} kullanıldı')
    return clean


if __name__ == '__main__':
    import sys
    print(json.dumps(build(sys.argv[1])))
