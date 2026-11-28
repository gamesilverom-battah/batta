# يسوي مفتاح رفع تطبيق أندرويد لمتجر جوجل (مرة وحدة بس)، ويحفظه بـ %USERPROFILE%\battah-keys
# شغّله أنت بنفسك: كلمة السر تكتبها هنا وما تطلع لأحد.
# بعده: انسخ مجلد battah-keys لمكان آمن ثاني (فلاش أو درايف). لو ضاع المفتاح أو كلمة السر، ما تقدر ترفع تحديثات إلا بطلب من جوجل.
$ErrorActionPreference = 'Stop'
$dir = Join-Path $env:USERPROFILE 'battah-keys'
$jks = Join-Path $dir 'upload-keystore.jks'
$props = Join-Path $dir 'key.properties'
if (Test-Path $jks) { throw "فيه مفتاح من قبل: $jks (ما نكتب فوقه)" }
$keytool = Get-ChildItem 'C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe', 'C:\Program Files\Microsoft\jdk*\bin\keytool.exe', 'C:\Program Files\Java\*\bin\keytool.exe', 'C:\Program Files\Eclipse Adoptium\*\bin\keytool.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $keytool) { throw 'ما لقيت keytool (يجي مع Android Studio أو Java)' }
New-Item -ItemType Directory -Force $dir | Out-Null

Write-Host "`nاختر كلمة سر قوية (8 أحرف أو أكثر)، واكتبها بمكان آمن." -ForegroundColor Yellow
$p1 = Read-Host 'كلمة السر' -AsSecureString
$p2 = Read-Host 'كررها' -AsSecureString
$plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($p1))
$again = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($p2))
if ($plain -ne $again) { throw 'كلمتين السر مو نفس الشي' }
if ($plain.Length -lt 8) { throw 'كلمة السر قصيرة' }
$name = Read-Host 'اسمك أو اسم المطوّر (يطلع داخل الشهادة)'

# المفتاح: RSA 2048، صالح 27 سنة (جوجل تطلب لين 2033 وفوق)
$env:BATTAH_KEY_PASS = $plain
& $keytool.FullName -genkeypair -v -keystore $jks -storetype PKCS12 -alias upload -keyalg RSA -keysize 2048 -validity 10000 `
  -dname "CN=$name, O=Battah, C=OM" -storepass:env BATTAH_KEY_PASS -keypass:env BATTAH_KEY_PASS | Out-Null
if ($LASTEXITCODE -ne 0) { Remove-Item Env:BATTAH_KEY_PASS; throw 'ما انسوى المفتاح' }

# البناء يقرا هالملف (ما ينرفع لـ GitHub لأنه برا المشروع)
@"
storeFile=$($jks -replace '\\', '/')
storePassword=$plain
keyAlias=upload
keyPassword=$plain
"@ | Set-Content -Encoding ascii $props

# بصمة SHA-1: تحطها بمعرّف Android ثاني في Google Cloud (عشان الدخول بـ Google يشتغل بالنسخ الموقّعة)
$sha = & $keytool.FullName -list -v -keystore $jks -alias upload -storepass:env BATTAH_KEY_PASS | Select-String 'SHA1:'
Remove-Item Env:BATTAH_KEY_PASS
$plain = $null; $again = $null
Write-Host "`nخلص. المفتاح: $jks" -ForegroundColor Green
Write-Host "بصمة SHA-1 (ارسلها لي، مو سرية):" -ForegroundColor Green
Write-Host ($sha.Line.Trim())
Write-Host "`nلا تنسى: انسخ مجلد $dir لمكان آمن ثاني." -ForegroundColor Yellow
