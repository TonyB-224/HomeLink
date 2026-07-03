[CmdletBinding()]
param([string]$Output = (Join-Path $env:USERPROFILE 'Downloads\HomeLinkSetup.exe'))
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$build = Join-Path $PSScriptRoot 'build'
$payload = Join-Path $build 'payload'
$zip = Join-Path $build 'HomeLinkPayload.zip'
Remove-Item -LiteralPath $build -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path $payload -Force | Out-Null
foreach ($file in @('.env.example','.gitignore','docker-compose.yml','README.md','setup.ps1','setup.sh','deploy.sh','install-sunshine.ps1')) {
    Copy-Item -LiteralPath (Join-Path $root $file) -Destination $payload
}
Copy-Item -LiteralPath (Join-Path $root 'backend') -Destination $payload -Recurse
Copy-Item -LiteralPath (Join-Path $root 'frontend') -Destination $payload -Recurse
New-Item -ItemType Directory -Path (Join-Path $payload 'project') -Force | Out-Null
Get-ChildItem -LiteralPath $payload -Force | Where-Object { $_.Name -notin 'project','Install-HomeLink.ps1' } | ForEach-Object {
    Move-Item -LiteralPath $_.FullName -Destination (Join-Path $payload 'project')
}
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Install-HomeLink.ps1') -Destination $payload
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($payload, $zip, [IO.Compression.CompressionLevel]::Optimal, $false)
$compiler = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (-not (Test-Path -LiteralPath $compiler)) { throw 'The Windows .NET Framework C# compiler was not found.' }
New-Item -ItemType Directory -Path (Split-Path -Parent $Output) -Force | Out-Null
& $compiler /nologo /optimize+ /target:exe "/out:$Output" "/win32manifest:$PSScriptRoot\app.manifest" "/resource:$zip,HomeLinkPayload.zip" /reference:System.dll /reference:System.Core.dll /reference:System.IO.Compression.dll /reference:System.IO.Compression.FileSystem.dll (Join-Path $PSScriptRoot 'HomeLinkInstaller.cs')
if ($LASTEXITCODE -ne 0) { throw "Compiler failed with exit code $LASTEXITCODE." }
$hash = (Get-FileHash -LiteralPath $Output -Algorithm SHA256).Hash
Set-Content -LiteralPath "$Output.sha256.txt" -Value "$hash  $(Split-Path -Leaf $Output)" -Encoding ascii
Write-Host "Built: $Output"
Write-Host "SHA256: $hash"
