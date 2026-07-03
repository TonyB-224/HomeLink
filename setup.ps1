[CmdletBinding()]
param(
    [string]$WGHost,
    [string]$WGUsername = 'admin'
)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot

$network = Get-NetIPConfiguration |
    Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } |
    Select-Object -First 1

if (-not $network) {
    throw 'No active Windows LAN adapter with an IPv4 default gateway was found.'
}

$lanIp = $network.IPv4Address.IPAddress
$hostMac = ($network.NetAdapter.MacAddress -replace '-', ':').ToUpperInvariant()
$prefixLength = [int]$network.IPv4Address.PrefixLength
$ipBytes = [Net.IPAddress]::Parse($lanIp).GetAddressBytes()
[Array]::Reverse($ipBytes)
$ipValue = [BitConverter]::ToUInt32($ipBytes, 0)
$mask = if ($prefixLength -eq 0) { [uint32]0 } else { [uint32]::MaxValue -shl (32 - $prefixLength) }
$broadcastValue = ($ipValue -band $mask) -bor ([uint32]::MaxValue -bxor $mask)
$broadcastBytes = [BitConverter]::GetBytes([uint32]$broadcastValue)
[Array]::Reverse($broadcastBytes)
$broadcastIp = ([Net.IPAddress]::new($broadcastBytes)).IPAddressToString

if (-not $WGHost) {
    $detectedPublicIp = (Invoke-RestMethod -Uri 'https://api.ipify.org?format=text' -TimeoutSec 10).Trim()
    $freeDnsHost = ($detectedPublicIp -replace '\.', '-') + '.sslip.io'
    $enteredHost = Read-Host "Public IP or DDNS hostname [$freeDnsHost]"
    $WGHost = if ($enteredHost) { $enteredHost } else { $freeDnsHost }
}

$securePassword = Read-Host 'Initial wg-easy password' -AsSecureString
$passwordPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword)
try {
    $plainPassword = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($passwordPointer)
} finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($passwordPointer)
}

if ([string]::IsNullOrWhiteSpace($plainPassword)) {
    throw 'The wg-easy password cannot be empty.'
}

$envContent = @"
WG_HOST=$WGHost
WG_USERNAME=$WGUsername
WG_PASSWORD=$plainPassword
WG_PORT=51820
WG_DEFAULT_DNS=9.9.9.9,149.112.112.112
WG_ALLOWED_IPS=0.0.0.0/0
WG_UI_PORT=51821
DASHBOARD_PORT=8000
WOL_BROADCAST=$broadcastIp
HOST_LAN_IP=$lanIp
HOST_MAC=$hostMac
DEFAULT_DEVICE_NAME=Main PC
"@

Set-Content -LiteralPath '.env' -Value $envContent -Encoding ascii

Write-Host "Starting HomeLink on $lanIp..."
docker compose up -d --build
if ($LASTEXITCODE -ne 0) {
    throw "Docker Compose failed with exit code $LASTEXITCODE."
}

Write-Host ''
Write-Host 'HomeLink is running:' -ForegroundColor Green
Write-Host "Dashboard: http://${lanIp}:8000"
Write-Host "wg-easy:   http://${lanIp}:51821"
Write-Host 'Forward UDP 51820 only; keep TCP 51821 and 8000 LAN/VPN-only.'
