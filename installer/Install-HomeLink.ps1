[CmdletBinding()]
param([string]$Launcher, [switch]$Resume)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$state = Join-Path $env:ProgramData 'HomeLinkInstaller'
$log = Join-Path $state 'install.log'
New-Item -ItemType Directory -Path $state -Force | Out-Null
Start-Transcript -LiteralPath $log -Append | Out-Null

function Invoke-Checked {
    param([string]$File, [string[]]$Arguments, [int]$SuccessCode = 0)
    Write-Host "Running $File $($Arguments -join ' ')"
    & $File @Arguments
    if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne $SuccessCode) {
        throw "$File failed with exit code $LASTEXITCODE."
    }
    return $LASTEXITCODE
}

function Get-LanInfo {
    $config = Get-NetIPConfiguration | Where-Object {
        $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' -and
        $_.NetAdapter.InterfaceDescription -notmatch 'Virtual|VPN|Hyper-V|WireGuard|Docker'
    } | Select-Object -First 1
    if (-not $config) {
        $config = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } | Select-Object -First 1
    }
    if (-not $config) { throw 'No active LAN adapter with an IPv4 default gateway was found.' }
    $ip = $config.IPv4Address.IPAddress
    $prefix = [int]$config.IPv4Address.PrefixLength
    $bytes = [Net.IPAddress]::Parse($ip).GetAddressBytes(); [Array]::Reverse($bytes)
    $value = [BitConverter]::ToUInt32($bytes, 0)
    $mask = if ($prefix -eq 0) { [uint32]0 } else { [uint32]::MaxValue -shl (32 - $prefix) }
    $broadcastValue = ($value -band $mask) -bor ([uint32]::MaxValue -bxor $mask)
    $broadcastBytes = [BitConverter]::GetBytes([uint32]$broadcastValue); [Array]::Reverse($broadcastBytes)
    $mac = ($config.NetAdapter.MacAddress -replace '-', ':').ToUpperInvariant()
    [pscustomobject]@{ IP=$ip; Broadcast=([Net.IPAddress]::new($broadcastBytes)).IPAddressToString; Mac=$mac }
}

function Test-DockerReady {
    try { docker info *> $null; return ($LASTEXITCODE -eq 0) } catch { return $false }
}

function Schedule-Resume {
    $saved = Join-Path $state 'HomeLinkSetup.exe'
    Copy-Item -LiteralPath $Launcher -Destination $saved -Force
    New-ItemProperty -Path 'HKLM:\Software\Microsoft\Windows\CurrentVersion\RunOnce' -Name 'HomeLinkSetup' -Value ('"' + $saved + '" --resume') -PropertyType String -Force | Out-Null
}

function Enable-RequiredFeature {
    param([string]$Name)
    $feature = Get-WindowsOptionalFeature -Online -FeatureName $Name
    if ($feature.State -ne 'Enabled') {
        Write-Host "Enabling $Name..."
        Enable-WindowsOptionalFeature -Online -FeatureName $Name -All -NoRestart | Out-Null
        return $true
    }
    return $false
}

try {
    $os = Get-CimInstance Win32_OperatingSystem
    if ([Environment]::OSVersion.Version.Major -lt 10 -or -not [Environment]::Is64BitOperatingSystem) {
        throw 'Windows 10/11 64-bit is required.'
    }
    Write-Host "Windows: $($os.Caption) build $($os.BuildNumber)"
    if ([int64]$os.TotalVisibleMemorySize * 1KB -lt 8GB) { Write-Warning 'Docker Desktop recommends at least 8 GB of RAM.' }

    if (-not $Resume) {
        Write-Host 'This setup installs Microsoft WSL/Ubuntu, Docker Desktop, and Sunshine when needed.' -ForegroundColor Cyan
        Write-Host "Installing Docker Desktop accepts Docker's license terms."
        $answer = Read-Host 'Continue? [Y/n]'
        if ($answer -and $answer -notmatch '^[Yy]') { exit 2 }
    }

    $needsRestart = (Enable-RequiredFeature 'Microsoft-Windows-Subsystem-Linux')
    $needsRestart = (Enable-RequiredFeature 'VirtualMachinePlatform') -or $needsRestart

    $wslOk = $false
    try { wsl.exe --status *> $null; $wslOk = ($LASTEXITCODE -eq 0) } catch {}
    if (-not $wslOk) {
        Write-Host 'Installing WSL 2 and Ubuntu...'
        wsl.exe --install -d Ubuntu --no-launch --web-download
        if ($LASTEXITCODE -notin 0,3010) { throw "WSL installation failed with exit code $LASTEXITCODE." }
        $needsRestart = $true
    } else {
        wsl.exe --update --web-download
        $distros = (wsl.exe --list --quiet) -replace "`0",''
        if ($distros -notmatch 'Ubuntu') {
            wsl.exe --install -d Ubuntu --no-launch --web-download
            if ($LASTEXITCODE -notin 0,3010) { throw "Ubuntu installation failed with exit code $LASTEXITCODE." }
        }
    }

    if ($needsRestart) {
        Schedule-Resume
        Write-Host "`nWindows must restart to finish WSL. Setup will resume after sign-in." -ForegroundColor Yellow
        $answer = Read-Host 'Restart now? [Y/n]'
        if (-not $answer -or $answer -match '^[Yy]') { shutdown.exe /r /t 10 /c 'HomeLink setup will resume after restart' }
        exit 0
    }
    Remove-ItemProperty -Path 'HKLM:\Software\Microsoft\Windows\CurrentVersion\RunOnce' -Name 'HomeLinkSetup' -ErrorAction SilentlyContinue

    $dockerCli = Join-Path $env:ProgramFiles 'Docker\Docker\resources\bin\docker.exe'
    if (-not (Test-Path -LiteralPath $dockerCli)) {
        $arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'amd64' }
        $uri = "https://desktop.docker.com/win/main/$arch/Docker%20Desktop%20Installer.exe"
        $dockerInstaller = Join-Path $env:TEMP 'DockerDesktopInstaller.exe'
        Write-Host 'Downloading Docker Desktop from Docker...'
        Invoke-WebRequest -Uri $uri -OutFile $dockerInstaller -UseBasicParsing
        $signature = Get-AuthenticodeSignature -LiteralPath $dockerInstaller
        if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'Docker') {
            throw "Docker installer signature validation failed: $($signature.Status)."
        }
        Write-Host 'Installing Docker Desktop...'
        & $dockerInstaller install --quiet --accept-license --backend=wsl-2 --always-run-service --no-windows-containers
        if ($LASTEXITCODE -notin 0,3010) { throw "Docker Desktop installation failed with exit code $LASTEXITCODE." }
    }
    $env:Path = (Split-Path -Parent $dockerCli) + ';' + $env:Path
    if (-not (Test-DockerReady)) {
        $desktop = Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe'
        if (Test-Path -LiteralPath $desktop) { Start-Process -FilePath $desktop }
        Write-Host 'Waiting for Docker Desktop to start...'
        $deadline = (Get-Date).AddMinutes(6)
        while ((Get-Date) -lt $deadline -and -not (Test-DockerReady)) { Start-Sleep -Seconds 5 }
        if (-not (Test-DockerReady)) { throw 'Docker Desktop did not become ready. Open it, complete any first-run prompt, and rerun HomeLinkSetup.exe.' }
    }

    $lan = Get-LanInfo
    & (Join-Path $PSScriptRoot 'project\install-sunshine.ps1') -Quiet -LanIP $lan.IP

    $source = Join-Path $state 'package\project'
    $install = Join-Path $env:USERPROFILE 'HomeLink'
    New-Item -ItemType Directory -Path $install -Force | Out-Null
    Get-ChildItem -LiteralPath $source -Force | ForEach-Object {
        if ($_.Name -notin '.env','config') { Copy-Item -LiteralPath $_.FullName -Destination $install -Recurse -Force }
    }
    $publicIp = (Invoke-RestMethod -Uri 'https://api.ipify.org?format=text' -TimeoutSec 20).Trim()
    if ($publicIp -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { throw 'Could not detect a public IPv4 address.' }
    $endpoint = ($publicIp -replace '\.','-') + '.sslip.io'
    $alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%'.ToCharArray()
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create(); $bytes = New-Object byte[] 24; $rng.GetBytes($bytes); $rng.Dispose()
    $password = -join ($bytes | ForEach-Object { $alphabet[$_ % $alphabet.Length] })
    $envText = @"
WG_HOST=$endpoint
WG_USERNAME=admin
WG_PASSWORD=$password
WG_PORT=51820
WG_DEFAULT_DNS=9.9.9.9,149.112.112.112
WG_ALLOWED_IPS=0.0.0.0/0
WG_UI_PORT=51821
DASHBOARD_PORT=8000
WOL_BROADCAST=$($lan.Broadcast)
HOST_LAN_IP=$($lan.IP)
HOST_MAC=$($lan.Mac)
DEFAULT_DEVICE_NAME=Main PC
"@
    $envPath = Join-Path $install '.env'
    if (Test-Path -LiteralPath $envPath) { Copy-Item $envPath "$envPath.backup-$(Get-Date -Format yyyyMMdd-HHmmss)" }
    Set-Content -LiteralPath $envPath -Value $envText -Encoding ascii

    foreach ($rule in 'HomeLink WireGuard UDP','HomeLink LAN Dashboard') { Remove-NetFirewallRule -DisplayName $rule -ErrorAction SilentlyContinue }
    New-NetFirewallRule -DisplayName 'HomeLink WireGuard UDP' -Direction Inbound -Action Allow -Protocol UDP -LocalPort 51820 -Profile Any | Out-Null
    New-NetFirewallRule -DisplayName 'HomeLink LAN Dashboard' -Direction Inbound -Action Allow -Protocol TCP -LocalPort 8000,51821 -RemoteAddress LocalSubnet -Profile Any | Out-Null

    Write-Host "`nBuilding and starting HomeLink. The first run can take several minutes..."
    docker compose --project-directory $install up -d --build
    if ($LASTEXITCODE -ne 0) { throw "Docker Compose failed with exit code $LASTEXITCODE." }
    $deadline = (Get-Date).AddMinutes(3)
    do {
        try { $health = Invoke-RestMethod -Uri "http://$($lan.IP):8000/api/devices" -TimeoutSec 5; $ready = $true } catch { Start-Sleep -Seconds 3 }
    } while (-not $ready -and (Get-Date) -lt $deadline)
    if (-not $ready) { throw 'Containers started, but the HomeLink dashboard health check timed out.' }

    $access = @"
HomeLink Access
===============

Dashboard: http://$($lan.IP):8000
wg-easy:   http://$($lan.IP):51821
Sunshine:  https://$($lan.IP):47990
Username:  admin
Password:  $password
VPN host:  ${endpoint}:51820

Keep this file private. Admin pages are LAN/VPN-only.
"@
    Set-Content -LiteralPath (Join-Path $install 'HomeLink Access.txt') -Value $access -Encoding utf8
    $router = @"
Router port assignment
======================

Reserve device IP: $($lan.IP)
External port: 51820
Internal port: 51820
Protocol: UDP
Destination: $($lan.IP)

Do NOT expose TCP 51821 or TCP 8000 to the internet.
"@
    Set-Content -LiteralPath (Join-Path $install 'Router Setup.txt') -Value $router -Encoding utf8
    $desktop = [Environment]::GetFolderPath('Desktop')
    Set-Content -LiteralPath (Join-Path $desktop 'HomeLink Dashboard.url') -Value "[InternetShortcut]`r`nURL=http://$($lan.IP):8000" -Encoding ascii
    Set-Content -LiteralPath (Join-Path $desktop 'HomeLink VPN Admin.url') -Value "[InternetShortcut]`r`nURL=http://$($lan.IP):51821" -Encoding ascii
    Set-Content -LiteralPath (Join-Path $desktop 'Sunshine Game Stream Host.url') -Value "[InternetShortcut]`r`nURL=https://$($lan.IP):47990" -Encoding ascii

    Write-Host "`nHomeLink is ready and starts automatically with Docker Desktop." -ForegroundColor Green
    Write-Host "Dashboard: http://$($lan.IP):8000"
    Write-Host "wg-easy:   http://$($lan.IP):51821"
    Write-Host "Sunshine:  https://$($lan.IP):47990"
    Write-Host 'Username:  admin'
    Write-Host "Password:  $password"
    Write-Host "Router: external 51820 -> internal 51820, UDP, to $($lan.IP)"
    Start-Process "http://$($lan.IP):8000"; Start-Process "http://$($lan.IP):51821"; Start-Process "https://$($lan.IP):47990"
    Read-Host 'Press Enter to close'
}
catch {
    Write-Host "`nSetup stopped: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Log: $log"
    Read-Host 'Press Enter to close'
    exit 1
}
finally { Stop-Transcript -ErrorAction SilentlyContinue | Out-Null }
