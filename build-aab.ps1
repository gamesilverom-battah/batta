# يبني نسخة متجر جوجل (AAB) موقّعة بمفتاح الرفع، ويحطها في app/build/battah.aab
# الاستخدام: .\build-aab.ps1 -Server wss://battah.app
# يحتاج المفتاح من .\make-upload-key.ps1 (أو BATTAH_KEY_PROPERTIES يأشر على key.properties)
param([Parameter(Mandatory = $true)][string]$Server)
$ErrorActionPreference = 'Stop'
$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
$props = if ($env:BATTAH_KEY_PROPERTIES) { $env:BATTAH_KEY_PROPERTIES } else { Join-Path $env:USERPROFILE 'battah-keys\key.properties' }
if (-not (Test-Path $props)) { throw "ما فيه مفتاح توقيع ($props). شغّل .\make-upload-key.ps1 أول" }
if ($Server -notmatch '^wss://') { throw 'نسخة المتجر لازم تتصل بـ wss:// (اتصال مشفّر)' }
$src = Join-Path $PSScriptRoot 'app'
# معرّفات الإعلانات الحقيقية لازم تكون موجودة (مو معرّفات Google التجريبية)
$ids = Get-Content (Join-Path $src 'client-ids.json') -Raw | ConvertFrom-Json
foreach ($k in 'ADMOB_ANDROID_APP_ID', 'ADMOB_ANDROID_REWARDED') { if ($ids.$k -like 'ca-app-pub-3940256099942544*') { throw "$k للحين تجريبي" } }
# البناء من مسار قصير لأن Gradle و Flutter يفشلون مع مسارات ويندوز الطويلة
$tmp = Join-Path $env:USERPROFILE 'flutter-download\kb-aab'
if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp -Confirm:$false }
New-Item -ItemType Directory $tmp | Out-Null
foreach ($i in 'lib', 'android', 'assets', 'pubspec.yaml', 'pubspec.lock', 'analysis_options.yaml', 'client-ids.json') { Copy-Item (Join-Path $src $i) -Destination $tmp -Recurse }
Push-Location $tmp
$ErrorActionPreference = 'Continue' # flutter يكتب ملاحظات على stderr
$env:BATTAH_KEY_PROPERTIES = $props
try {
  flutter pub get | Out-Null
  # الإعلانات الحقيقية بنسخة المتجر بس
  flutter build appbundle --release --dart-define-from-file=client-ids.json --dart-define=REAL_ADS=true "--dart-define=SERVER_URL=$Server"
  if ($LASTEXITCODE -ne 0) { throw 'flutter build appbundle failed' }
} finally { Pop-Location }
$out = Join-Path $src 'build\battah.aab'
New-Item -ItemType Directory -Force (Split-Path $out) | Out-Null
Copy-Item (Join-Path $tmp 'build\app\outputs\bundle\release\app-release.aab') $out -Force
Remove-Item -Recurse -Force $tmp -Confirm:$false
"AAB -> $out"
