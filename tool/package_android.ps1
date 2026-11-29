# Sestaví Android verzi do složky dist\: univerzální APK (všechny procesory) a menší APK pro běžné telefony (arm64).
# Použití: powershell -ExecutionPolicy Bypass -File tool\package_android.ps1
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
if (-not $env:JAVA_HOME) { $env:JAVA_HOME = (Get-ChildItem "C:\Program Files\Microsoft" -Directory -Filter "jdk-17*" | Select-Object -First 1).FullName }
if (-not $env:ANDROID_HOME) { $env:ANDROID_HOME = "$env:LOCALAPPDATA\Android\Sdk" }

$version = ((Select-String -Path pubspec.yaml -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value)
# verze i do aplikace (porovnává se s vydáními na GitHubu kvůli aktualizacím)
Set-Content -Path lib/app/version.g.dart -Encoding utf8 -Value @(
  '// Vygenerováno z pubspec.yaml (tool/package_*.ps1 ho přepíše před sestavením). Neupravovat ručně.',
  "const appVersion = '$version';"
)
New-Item -ItemType Directory -Force dist | Out-Null

flutter build apk --release
if ($LASTEXITCODE -ne 0) { throw "flutter build apk selhal" }
Copy-Item build\app\outputs\flutter-apk\app-release.apk "dist\Classmate-$version-android.apk" -Force

flutter build apk --release --target-platform android-arm64
if ($LASTEXITCODE -ne 0) { throw "flutter build apk (arm64) selhal" }
Copy-Item build\app\outputs\flutter-apk\app-release.apk "dist\Classmate-$version-android-arm64.apk" -Force

Get-ChildItem dist -Filter *.apk | ForEach-Object { "{0,-45} {1,8:N1} MB" -f $_.Name, ($_.Length / 1MB) }
