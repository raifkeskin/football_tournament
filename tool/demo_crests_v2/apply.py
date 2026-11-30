#!/usr/bin/env python3
"""Demo Masterlar (+40) takımlarına figürlü armaları yükler (2026-11-30).

Armalar Gemini ile üretildi, zemin temizlenip 512 px WebP yapıldı.
Kullanım: python3 tool/demo_crests_v2/apply.py <webp klasörü>
Her dosya storage media/teams/demo/arma-<slug>.webp olarak yüklenir ve
aynı adlı demo takımın logo_url'i güncellenir. Geri alma: rollback.sql.
"""
import json
import os
import sys
import urllib.parse

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, 'scripts'))
from migrate_imgbb_to_storage import BUCKET, read_config, request  # noqa: E402

SEASON = 'adb691d4-3aed-45b7-b895-22d458375986'  # Demo Masterlar · 2026 +40
SLUGS = {
    'Ataşehir Yıldızları': 'atasehir-yildizlari', 'Bakırköy Dostluk': 'bakirkoy-dostluk',
    'Beykoz Efsaneleri': 'beykoz-efsaneleri', 'Beylikdüzü Masterlar': 'beylikduzu-masterlar',
    'Çekmeköy Kurtları': 'cekmekoy-kurtlari', 'Eyüp Sultanlar': 'eyup-sultanlar',
    'Florya Kartalları': 'florya-kartallari', 'Galata Veteranlar': 'galata-veteranlar',
    'Haliç Spor': 'halic-spor', 'Kartal Veteranlar': 'kartal-veteranlar',
    'Kuzey Yıldızları': 'kuzey-yildizlari', 'Maltepe Sahil': 'maltepe-sahil',
    'Moda Masterlar': 'moda-masterlar', 'Pendik Denizciler': 'pendik-denizciler',
    'Şişli Efsaneler': 'sisli-efsaneler', 'Üsküdar Dostlar': 'uskudar-dostlar',
}


def main():
    src = sys.argv[1]
    base, anon, email, password = read_config()
    _, data = request('POST', f'{base}/auth/v1/token?grant_type=password',
                      {'apikey': anon, 'Content-Type': 'application/json'},
                      json.dumps({'email': email, 'password': password}).encode())
    auth = {'apikey': anon, 'Authorization': f"Bearer {json.loads(data)['access_token']}"}
    _, data = request('GET', f'{base}/rest/v1/season_teams?select=team_id,teams(id,name)'
                      f'&season_id=eq.{SEASON}', auth)
    teams = {r['teams']['name']: r['teams']['id'] for r in json.loads(data)}
    for name, slug in SLUGS.items():
        tid = teams[name]
        path = f'teams/demo/arma-{slug}.webp'
        request('POST', f'{base}/storage/v1/object/{BUCKET}/{path}',
                {**auth, 'Content-Type': 'image/webp', 'Cache-Control': 'max-age=31536000',
                 'x-upsert': 'true'},
                open(os.path.join(src, slug + '.webp'), 'rb').read())
        url = f'{base}/storage/v1/object/public/{BUCKET}/{path}'
        request('PATCH', f'{base}/rest/v1/teams?id=eq.{urllib.parse.quote(tid)}',
                {**auth, 'Content-Type': 'application/json', 'Prefer': 'return=minimal'},
                json.dumps({'logo_url': url}).encode())
        print(f'{name}: {url}')


if __name__ == '__main__':
    main()
