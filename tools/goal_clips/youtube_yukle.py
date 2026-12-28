"""Lig Masası YouTube kanalına video yükleme.

İlk kurulum (bir kez, tarayıcı açılır; Lig Masası hesabıyla giriş):
    python youtube_yukle.py --yetki
Sonra:
    python youtube_yukle.py --kanal
    python youtube_yukle.py --yukle video.mp4 "Başlık" [unlisted|private|public]

Anahtar: ~/.config/football_tournament/youtube_client.json (Desktop OAuth istemcisi)
Belirteç: ~/.config/football_tournament/youtube_token.json (600 izinli)
"""
import os
import sys
import warnings

warnings.filterwarnings('ignore')

CFG = os.path.expanduser('~/.config/football_tournament')
ISTEMCI = os.path.join(CFG, 'youtube_client.json')
BELIRTEC = os.path.join(CFG, 'youtube_token.json')
KAPSAM = ['https://www.googleapis.com/auth/youtube.upload',
          'https://www.googleapis.com/auth/youtube.readonly',
          'https://www.googleapis.com/auth/youtube']


def _kaydet(cred):
    with open(BELIRTEC, 'w') as f:
        f.write(cred.to_json())
    os.chmod(BELIRTEC, 0o600)


def yetki():
    from google_auth_oauthlib.flow import InstalledAppFlow
    flow = InstalledAppFlow.from_client_secrets_file(ISTEMCI, KAPSAM)
    cred = flow.run_local_server(port=0, prompt='consent',
                                 access_type='offline', open_browser=True)
    _kaydet(cred)
    return cred


def kimlik():
    from google.oauth2.credentials import Credentials
    from google.auth.transport.requests import Request
    if not os.path.exists(BELIRTEC):
        raise RuntimeError('YouTube yetkisi yok: youtube_yukle.py --yetki')
    cred = Credentials.from_authorized_user_file(BELIRTEC, KAPSAM)
    if not cred.valid:
        cred.refresh(Request())
        _kaydet(cred)
    return cred


def servis():
    from googleapiclient.discovery import build
    return build('youtube', 'v3', credentials=kimlik(), cache_discovery=False)


def kanal():
    r = servis().channels().list(part='snippet,status', mine=True).execute()
    return [(i['id'], i['snippet']['title']) for i in r.get('items', [])]


def yukle(yol, baslik, aciklama='', gizlilik='unlisted', etiketler=None):
    """Videoyu yükler; (video_id, gerçek gizlilik durumu) döner."""
    from googleapiclient.http import MediaFileUpload
    yt = servis()
    govde = {
        'snippet': {'title': baslik[:100], 'description': aciklama[:4900],
                    'tags': etiketler or [], 'categoryId': '17'},
        'status': {'privacyStatus': gizlilik, 'selfDeclaredMadeForKids': False},
    }
    istek = yt.videos().insert(part='snippet,status', body=govde,
                               media_body=MediaFileUpload(yol, chunksize=8 << 20,
                                                          resumable=True))
    yanit = None
    while yanit is None:
        _, yanit = istek.next_chunk()
    vid = yanit['id']
    durum = yt.videos().list(part='status', id=vid).execute()['items'][0]['status']
    return vid, durum.get('privacyStatus')


if __name__ == '__main__':
    a = sys.argv[1:]
    if a[:1] == ['--yetki']:
        yetki()
        print('yetki alındı; kanal:', kanal())
    elif a[:1] == ['--kanal']:
        print(kanal())
    elif a[:1] == ['--yukle'] and len(a) >= 3:
        print(yukle(a[1], a[2], gizlilik=a[3] if len(a) > 3 else 'unlisted'))
    else:
        print(__doc__)
