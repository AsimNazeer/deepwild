# Deepwild: make the Google Play bundle (.aab) on Windows.
#
# Put this file in a folder together with Deepwild-<version>.apk, then
# right-click it and choose "Run with PowerShell". It needs Java (a JDK,
# for example Eclipse Temurin 21 from https://adoptium.net) and an internet
# connection the first time.
#
# What it does:
#   1. Downloads Google's bundletool and aapt2 (once, into .\aab-tools).
#   2. The first time only: makes your upload key, deepwild-upload.p12.
#      You choose its password. BACK THIS FILE AND ITS PASSWORD UP.
#   3. Turns the APK into Deepwild-<version>.aab and signs it with the key.

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Step($text) { Write-Host ""; Write-Host "== $text" -ForegroundColor Cyan }
function Fail($text) {
    Write-Host ""
    Write-Host "STOPPED: $text" -ForegroundColor Red
    Read-Host "Press Enter to close"
    exit 1
}

try {
    $here = Split-Path -Parent $MyInvocation.MyCommand.Path
    Set-Location $here

    Step "Looking for the APK"
    $apk = Get-ChildItem -Path $here -Filter 'Deepwild-*.apk' | Sort-Object LastWriteTime | Select-Object -Last 1
    if ($null -eq $apk) { Fail "No Deepwild-<version>.apk in $here. Put the APK next to this script." }
    Write-Host "Using $($apk.Name)"
    $version = $apk.BaseName -replace '^Deepwild-', ''

    Step "Checking Java"
    foreach ($tool in 'java', 'keytool', 'jarsigner') {
        if ($null -eq (Get-Command $tool -ErrorAction SilentlyContinue)) {
            Fail "'$tool' was not found. Install a JDK (https://adoptium.net, Temurin 21, tick 'Add to PATH'), then run this again."
        }
    }

    $tools = Join-Path $here 'aab-tools'
    New-Item -ItemType Directory -Force -Path $tools | Out-Null

    Step "Getting bundletool"
    $bundletool = Join-Path $tools 'bundletool.jar'
    if (-not (Test-Path $bundletool)) {
        Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/google/bundletool/releases/download/1.17.2/bundletool-all-1.17.2.jar' -OutFile $bundletool
    }

    Step "Getting aapt2"
    $aapt2 = Join-Path $tools 'aapt2.exe'
    if (-not (Test-Path $aapt2)) {
        $base = 'https://dl.google.com/android/maven2/com/android/tools/build/aapt2'
        [xml]$meta = (Invoke-WebRequest -UseBasicParsing -Uri "$base/maven-metadata.xml").Content
        $ver = $meta.metadata.versioning.release
        $jar = Join-Path $tools 'aapt2.zip'
        Invoke-WebRequest -UseBasicParsing -Uri "$base/$ver/aapt2-$ver-windows.jar" -OutFile $jar
        $unz = Join-Path $tools 'aapt2'
        if (Test-Path $unz) { Remove-Item -Recurse -Force $unz }
        [IO.Compression.ZipFile]::ExtractToDirectory($jar, $unz)
        Copy-Item (Join-Path $unz 'aapt2.exe') $aapt2
    }

    Step "Upload key"
    $key = Join-Path $here 'deepwild-upload.p12'
    if (-not (Test-Path $key)) {
        Write-Host "Making your upload key. Choose a password (at least 6 characters) and write it down."
        & keytool -genkeypair -keystore $key -storetype PKCS12 -alias deepwild -keyalg RSA -keysize 4096 -validity 10000 -dname 'CN=Deepwild'
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path $key)) { Fail "The key was not made." }
        Write-Host "Made deepwild-upload.p12. Back it up now (USB stick and a cloud drive), with its password." -ForegroundColor Yellow
    }
    $secure = Read-Host -AsSecureString "Password of deepwild-upload.p12"
    $pw = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))

    Step "Building the bundle"
    $work = Join-Path $env:TEMP ("deepwild-aab-" + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $work | Out-Null
    $in = Join-Path $work 'in.apk'
    Copy-Item $apk.FullName $in

    # Godot's APK names a themed icon file it leaves out; add it so aapt2 is happy.
    $zip = [IO.Compression.ZipFile]::Open($in, 'Update')
    try {
        if ($null -eq $zip.GetEntry('res/mipmap-anydpi-v26/themed_icon.xml')) {
            $src = $zip.GetEntry('res/mipmap-anydpi-v26/icon.xml')
            if ($null -ne $src) {
                $ms = New-Object IO.MemoryStream
                $s = $src.Open(); $s.CopyTo($ms); $s.Close()
                $dst = $zip.CreateEntry('res/mipmap-anydpi-v26/themed_icon.xml')
                $d = $dst.Open(); $ms.Position = 0; $ms.CopyTo($d); $d.Close()
            }
        }
    } finally { $zip.Dispose() }

    $proto = Join-Path $work 'proto.apk'
    & $aapt2 convert --output-format proto -o $proto $in
    if ($LASTEXITCODE -ne 0) { Fail "aapt2 could not convert the APK." }

    $mod = Join-Path $work 'mod'
    [IO.Compression.ZipFile]::ExtractToDirectory($proto, $mod)
    $b = Join-Path $work 'base'
    foreach ($sub in 'manifest', 'dex', 'root') { New-Item -ItemType Directory -Force -Path (Join-Path $b $sub) | Out-Null }
    Move-Item (Join-Path $mod 'AndroidManifest.xml') (Join-Path $b 'manifest')
    Move-Item (Join-Path $mod 'resources.pb') $b
    foreach ($dir in 'res', 'assets', 'lib') {
        if (Test-Path (Join-Path $mod $dir)) { Move-Item (Join-Path $mod $dir) $b }
    }
    Get-ChildItem -Path $mod -Filter 'classes*.dex' | Move-Item -Destination (Join-Path $b 'dex')
    if (Test-Path (Join-Path $mod 'META-INF')) { Remove-Item -Recurse -Force (Join-Path $mod 'META-INF') }
    Get-ChildItem -Path $mod -Force | Move-Item -Destination (Join-Path $b 'root')

    $baseZip = Join-Path $work 'base.zip'
    [IO.Compression.ZipFile]::CreateFromDirectory($b, $baseZip)
    $aab = Join-Path $work 'app.aab'
    & java -jar $bundletool build-bundle "--modules=$baseZip" "--output=$aab"
    if ($LASTEXITCODE -ne 0) { Fail "bundletool could not build the bundle." }

    Step "Signing"
    & jarsigner -keystore $key -storepass $pw -keypass $pw -sigalg SHA256withRSA -digestalg SHA-256 $aab deepwild
    if ($LASTEXITCODE -ne 0) { Fail "Signing failed (wrong password?)." }

    $out = Join-Path $here "Deepwild-$version.aab"
    Copy-Item $aab $out -Force
    Remove-Item -Recurse -Force $work
    Write-Host ""
    Write-Host "Done: $out" -ForegroundColor Green
    Write-Host "Upload this file in Google Play Console."
    Read-Host "Press Enter to close"
} catch {
    Fail $_.Exception.Message
}
