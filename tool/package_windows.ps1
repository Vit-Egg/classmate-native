# Zabalí Windows verzi: instalátor (Inno Setup) a přenosný ZIP do složky dist\.
# Použití: powershell -ExecutionPolicy Bypass -File tool\package_windows.ps1 [-SkipBuild]
param([switch]$SkipBuild)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

# verze z pubspec.yaml (2.0.0+100 → 2.0.0)
$version = ((Select-String -Path pubspec.yaml -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value)
# verze i do aplikace (porovnává se s vydáními na GitHubu kvůli aktualizacím)
Set-Content -Path lib/app/version.g.dart -Encoding utf8 -Value @(
  '// Vygenerováno z pubspec.yaml (tool/package_*.ps1 ho přepíše před sestavením). Neupravovat ručně.',
  "const appVersion = '$version';"
)

if (-not $SkipBuild) {
  flutter build windows --release
  if ($LASTEXITCODE -ne 0) { throw "flutter build windows selhal" }
}

$release = Join-Path $root "build\windows\x64\runner\Release"
if (-not (Test-Path "$release\classmate.exe")) { throw "Chybí $release\classmate.exe" }
# s -SkipBuild se balí hotová binárka: její vnitřní verze musí odpovídat verzi z pubspec.yaml, jinak by se zabalil starý build
$builtVersion = (Get-Item "$release\classmate.exe").VersionInfo.ProductVersion
if ($builtVersion -notlike "$version*") { throw "classmate.exe má verzi '$builtVersion', ale pubspec.yaml má $version. Sestav znovu bez -SkipBuild." }

New-Item -ItemType Directory -Force dist | Out-Null

# přenosná verze: rozbalit kamkoli a spustit classmate.exe
$zip = Join-Path $root "dist\Classmate-$version-windows-portable.zip"
if (Test-Path $zip) { Remove-Item $zip }
Compress-Archive -Path "$release\*" -DestinationPath $zip
Write-Host "ZIP: $zip"

# instalátor
$iscc = @(
  "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
  "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
  "$env:ProgramFiles\Inno Setup 6\ISCC.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw "Inno Setup 6 není nainstalovaný (winget install JRSoftware.InnoSetup)" }
& $iscc "/DAppVersion=$version" "windows\installer\classmate.iss"
if ($LASTEXITCODE -ne 0) { throw "ISCC selhal" }
Write-Host "Instalátor: $(Join-Path $root "dist\Classmate-Setup-$version.exe")"

Get-ChildItem dist | ForEach-Object { "{0,-45} {1,8:N1} MB" -f $_.Name, ($_.Length / 1MB) }
