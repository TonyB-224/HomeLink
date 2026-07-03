#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

# 1. Detect the primary WSL2 IPv4 address.
WSL_IP="$(ip -o -4 addr show eth0 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n 1 || true)"
if [[ -z "$WSL_IP" ]]; then
    WSL_IP="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
fi

if [[ -z "$WSL_IP" ]]; then
    echo "Unable to detect a WSL2 IPv4 address." >&2
    exit 1
fi

# 2. Read the interface broadcast address, with a /24 fallback.
BROADCAST_IP="$(ip -o -4 addr show eth0 2>/dev/null | awk '{for (i=1; i<=NF; i++) if ($i == "brd") {print $(i+1); exit}}' || true)"
if [[ -z "$BROADCAST_IP" ]]; then
    IFS='.' read -r a b c _ <<< "$WSL_IP"
    BROADCAST_IP="$a.$b.$c.255"
fi
HOST_MAC="$(cat /sys/class/net/eth0/address 2>/dev/null | tr '[:lower:]' '[:upper:]' || true)"

# 3. Ask for the public endpoint and initial wg-easy credentials.
PUBLIC_IP="$(curl -fsS --max-time 10 'https://api.ipify.org?format=text' || true)"
if [[ -n "$PUBLIC_IP" ]]; then
    FREE_DNS_HOST="${PUBLIC_IP//./-}.sslip.io"
    read -r -p "Enter your Public IP or DDNS Hostname [$FREE_DNS_HOST]: " WG_HOST
    WG_HOST="${WG_HOST:-$FREE_DNS_HOST}"
else
    read -r -p "Enter your Public IP or DDNS Hostname: " WG_HOST
fi
read -r -p "Enter the wg-easy admin username [admin]: " WG_USERNAME
WG_USERNAME="${WG_USERNAME:-admin}"
read -r -s -p "Enter a strong password for wg-easy: " WG_PASSWORD
echo

if [[ -z "$WG_HOST" || -z "$WG_PASSWORD" ]]; then
    echo "WG_HOST and WG_PASSWORD cannot be empty." >&2
    exit 1
fi

# 4. Create the environment file with restricted permissions.
umask 077
cat > .env <<EOF
# Domain or public IP clients use to reach WireGuard
WG_HOST=$WG_HOST

# Initial wg-easy administrator
WG_USERNAME=$WG_USERNAME
WG_PASSWORD=$WG_PASSWORD

# WireGuard settings
WG_PORT=51820
WG_DEFAULT_DNS=9.9.9.9,149.112.112.112
WG_ALLOWED_IPS=0.0.0.0/0

# Local web UI ports
WG_UI_PORT=51821
DASHBOARD_PORT=8000

# Wake-on-LAN broadcast IP
WOL_BROADCAST=$BROADCAST_IP
HOST_LAN_IP=$WSL_IP
HOST_MAC=$HOST_MAC
DEFAULT_DEVICE_NAME=Main PC
EOF

echo ".env created with WG_HOST=$WG_HOST and WOL_BROADCAST=$BROADCAST_IP"

# 5. Make deploy.sh executable if present.
if [[ -f deploy.sh ]]; then
    chmod +x deploy.sh
fi

# 6. Select the available Compose command and deploy in detached mode.
if command -v docker-compose >/dev/null 2>&1; then
    COMPOSE=(docker-compose)
elif docker compose version >/dev/null 2>&1; then
    COMPOSE=(docker compose)
else
    echo "Docker Compose was not found." >&2
    exit 1
fi

echo "Building and starting containers; this can take several minutes..."
"${COMPOSE[@]}" up -d --build

# 7. Show status and local URLs.
echo
echo "Deployment complete. Services are running in the background."
echo "-----------------------------------------------------------"
echo "Dashboard: http://$WSL_IP:8000"
echo "wg-easy:   http://$WSL_IP:51821"
echo "Phone setup: open wg-easy on your LAN, create a client, and scan its QR code."
echo
echo "Check status: ${COMPOSE[*]} ps"
echo "Follow logs:  ${COMPOSE[*]} logs -f"
echo "Stop:         ${COMPOSE[*]} down"
echo
echo "Router: forward UDP 51820 only. Do not forward ports 51821 or 8000."
