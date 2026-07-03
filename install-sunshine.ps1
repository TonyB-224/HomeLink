[CmdletBinding()]
param(
    [switch]$Quiet,
    [string]$LanIP
)

$ErrorActionPreference = 'Stop'
$serviceNames = @('SunshineService', 'SunshineSvc')
$service = Get-Service -Name $serviceNames -ErrorAction SilentlyContinue | Select-Object -First 1

if (-not $service) {
    $arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'ARM64' } else { 'AMD64' }
    $uri = "https://github.com/LizardByte/Sunshine/releases/latest/download/Sunshine-Windows-$arch-installer.msi"
    $installer = Join-Path $env:TEMP "Sunshine-Windows-$arch-installer.msi"
    Write-Host 'Downloading the official Sunshine Windows installer...'
    Invoke-WebRequest -Uri $uri -OutFile $installer -UseBasicParsing

    $signature = Get-AuthenticodeSignature -LiteralPath $installer
    if ($signature.Status -ne 'Valid') {
        throw "Sunshine installer signature validation failed: $($signature.Status)."
    }

    $arguments = @('/i', $installer, '/norestart')
    if ($Quiet) { $arguments += '/qn' }
    $process = Start-Process -FilePath 'msiexec.exe' -ArgumentList $arguments -Wait -PassThru
    if ($process.ExitCode -notin 0, 3010, 1641) {
        throw "Sunshine installation failed with exit code $($process.ExitCode)."
    }
    $service = Get-Service -Name $serviceNames -ErrorAction SilentlyContinue | Select-Object -First 1
}

if ($service) {
    Set-Service -Name $service.Name -StartupType Automatic
    if ($service.Status -ne 'Running') { Start-Service -Name $service.Name }
    Write-Host "Sunshine host service is running ($($service.Name))." -ForegroundColor Green
} else {
    Write-Warning 'Sunshine installed, but its Windows service was not found. Open Sunshine once from the Start menu.'
}

if ($LanIP) {
    $configPath = Join-Path $env:ProgramFiles 'Sunshine\config\sunshine.conf'
    New-Item -ItemType Directory -Path (Split-Path -Parent $configPath) -Force | Out-Null
    $lines = if (Test-Path -LiteralPath $configPath) { @(Get-Content -LiteralPath $configPath) } else { @() }
    $setting = "csrf_allowed_origins = https://${LanIP}:47990"
    if ($lines -match '^\s*csrf_allowed_origins\s*=') {
        $lines = $lines | ForEach-Object { if ($_ -match '^\s*csrf_allowed_origins\s*=') { $setting } else { $_ } }
    } else {
        $lines += $setting
    }
    # Sunshine's line-based parser treats a UTF-8 BOM as part of the first key.
    # ASCII is sufficient for these settings and guarantees a BOM-free file.
    Set-Content -LiteralPath $configPath -Value $lines -Encoding ascii
    if ($service) { Restart-Service -Name $service.Name }
}

Write-Host 'Sunshine setup: https://localhost:47990'
Write-Host 'Create the initial login, then pair this host from Moonlight.'
