# Builds the Windows release and the Inno Setup installer:
#   powershell -File tool/build_installer.ps1 [-SkipBuild]
# Output: build/installer/Flutteryx-Setup-<version>.exe
param([switch]$SkipBuild)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$iscc = @(
  "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
  "$env:ProgramFiles\Inno Setup 6\ISCC.exe",
  "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw 'Inno Setup 6 (ISCC.exe) não encontrado.' }

# pubspec 1.2.3+4: the app version is 1.2.3, the file version 1.2.3.4.
$line = Select-String -Path pubspec.yaml -Pattern '^version:\s*(\S+)' | Select-Object -First 1
$full = $line.Matches[0].Groups[1].Value
$version = ($full -split '\+')[0]
$fileVersion = if ($full -match '\+') { $full -replace '\+', '.' } else { "$version.0" }

# Always built with the base Flutter: the canvas runs on it.
$base = (Select-String -Path lib\core\flutter_cli\flutter_versions.dart `
  -Pattern "recommendedFlutterVersion = '([^']+)'" | Select-Object -First 1).Matches[0].Groups[1].Value
$baseSdk = "C:\src\flutter-versions\$base\flutter"
if (Test-Path "$baseSdk\bin\flutter.bat") {
  $env:FLUTTER_ROOT = $baseSdk
  $env:PATH = "$baseSdk\bin;$env:PATH"
}
$machine = (flutter --version --machine | Out-String)
if ($machine -notmatch '"frameworkVersion":\s*"([^"]+)"' -or $Matches[1] -ne $base) {
  throw "O instalador precisa do Flutter $base (a versão base). Instale em $baseSdk."
}

if (-not $SkipBuild) {
  Get-Process flutteryx -ErrorAction SilentlyContinue | Stop-Process -Force
  flutter build windows --release "--dart-define=FLUTTERYX_VERSION=$full"
  if ($LASTEXITCODE -ne 0) { throw 'flutter build windows falhou.' }
}
$release = Join-Path $root 'build\windows\x64\runner\Release'
if (-not (Test-Path "$release\flutteryx.exe")) { throw "Build não encontrado em $release." }

# flutteryx-check.exe: console checker the AI guide tells assistants to run.
dart build cli --target bin/flutteryx_check.dart -o build/check
if ($LASTEXITCODE -ne 0) { throw 'dart build cli (flutteryx-check) falhou.' }
Copy-Item (Join-Path $root 'build\check\bundle\bin\flutteryx_check.exe') `
  (Join-Path $release 'flutteryx-check.exe') -Force

# Visual C++ runtime the Flutter engine needs (copied next to the exe).
$runtime = Join-Path $root 'build\installer\runtime'
New-Item -ItemType Directory -Force $runtime | Out-Null
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
  Copy-Item "$env:SystemRoot\System32\$dll" $runtime -Force
}

& $iscc "/DAppVersion=$version" "/DFileVersion=$fileVersion" "/DReleaseDir=$release" "/DRuntimeDir=$runtime" `
  (Join-Path $root 'installer\flutteryx.iss')
if ($LASTEXITCODE -ne 0) { throw 'ISCC falhou.' }
Write-Host "Instalador: build\installer\Flutteryx-Setup-$version.exe"
