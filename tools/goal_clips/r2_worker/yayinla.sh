#!/bin/zsh
# Worker'ı yayınlar (anahtarlar ~/.config/football_tournament/r2.env'den; ekrana yazılmaz).
set -e
cd "$(dirname "$0")"
set -a; . ~/.config/football_tournament/r2.env; set +a
CLOUDFLARE_API_TOKEN="$CF_API_TOKEN" CLOUDFLARE_ACCOUNT_ID="$R2_ACCOUNT_ID" npx --yes wrangler@4 deploy
