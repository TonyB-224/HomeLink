#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

if [[ ! -f .env ]]; then
  cp .env.example .env
  echo "Created .env from .env.example."
  echo "WARNING: Edit WG_HOST in .env with your public IP or DDNS hostname before deploying."
  exit 1
fi

if grep -Eq '^WG_HOST=(vpn\.yourdomain\.com)?$' .env; then
  echo "WARNING: WG_HOST is still a placeholder. Edit .env before deploying."
  exit 1
fi

docker-compose up -d --build

HOST_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
HOST_IP="${HOST_IP:-localhost}"
DASHBOARD_PORT="$(sed -n 's/^DASHBOARD_PORT=//p' .env | tail -n 1)"
WG_UI_PORT="$(sed -n 's/^WG_UI_PORT=//p' .env | tail -n 1)"
DASHBOARD_PORT="${DASHBOARD_PORT:-8000}"
WG_UI_PORT="${WG_UI_PORT:-51821}"

echo
echo "HomeLink is starting."
echo "Dashboard: http://${HOST_IP}:${DASHBOARD_PORT}"
echo "wg-easy:   http://${HOST_IP}:${WG_UI_PORT}"

