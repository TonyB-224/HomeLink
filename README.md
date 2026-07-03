# HomeLink Control Room

Self-hosted WireGuard VPN plus a phone-first dashboard for device status, Wake-on-LAN, Sunshine/Moonlight game streaming, and remote-access commands.

## Windows automatic setup

Build and run `HomeLinkSetup.exe` as an administrator. It can enable WSL 2, install Ubuntu and Docker Desktop, detect the host network, generate a secure wg-easy login, build HomeLink, and create desktop links. A restart may be required while Windows enables WSL.

```powershell
.\installer\build-installer.ps1 -Output .\dist\HomeLinkSetup.exe
Get-FileHash .\dist\HomeLinkSetup.exe -Algorithm SHA256
```

The build also writes `HomeLinkSetup.exe.sha256.txt`. Installer binaries belong in GitHub Releases rather than source control; verify the checksum before running an unsigned development build.

For source-based setup with Docker Desktop already installed:

```powershell
powershell -ExecutionPolicy Bypass -File .\setup.ps1
```

## Router assignment

Reserve the Docker host's detected LAN IP, then create one port-forwarding rule:

- External port: `51820`
- Internal port: `51820`
- Protocol: `UDP`
- Destination: the detected HomeLink host LAN IP

Do not expose TCP `51821`, TCP `8000`, SSH, or RDP to the internet.

## DNS and phone setup

The automatic installer detects the public IPv4 address and creates a free no-account `sslip.io` hostname. VPN clients use Quad9 Secure DNS (`9.9.9.9` and `149.112.112.112`). If the public IP changes, rerun setup or update `WG_HOST` and the wg-easy Admin Panel configuration.

Open `http://<host-lan-ip>:51821` while on home Wi-Fi, sign in, create a WireGuard client, and scan its QR code. Disconnect Wi-Fi for the first external test.

The dashboard is at `http://<host-lan-ip>:8000`. The installer detects the host LAN IP, MAC address, and broadcast address so Main PC status and Wake-on-LAN match the installed machine.

## Sunshine game-stream host

HomeLink installs Sunshine natively on Windows so it can use the host GPU, display, audio, and input devices. Open Sunshine from the Main PC card or browse to `https://<host-lan-ip>:47990`, create the initial Sunshine login, then pair the host in Moonlight. The browser warning on the local Sunshine page is expected because Sunshine uses a self-signed certificate.

Moonlight traffic travels through WireGuard; do not add Sunshine ports to the internet-facing router. Only UDP `51820` should be forwarded.

## Service behavior

Both containers use `restart: unless-stopped`, so they restart with Docker Desktop and Windows. They keep running independently of the setup program or a terminal window.

```powershell
docker compose ps
docker compose logs --tail=100
docker compose down
```

The web UIs intentionally use HTTP because they remain inside the trusted LAN/VPN boundary.

## Repository layout

- `backend/` contains the FastAPI dashboard service.
- `frontend/` contains the React/Vite interface.
- `installer/` contains the C# launcher, PowerShell provisioning logic, and reproducible build script.
- `docker-compose.yml` runs wg-easy and the HomeLink dashboard.

Local credentials in `.env`, runtime state in `config/`, operational status notes, and generated installers are intentionally ignored.
