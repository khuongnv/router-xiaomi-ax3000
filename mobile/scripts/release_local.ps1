<#
.SYNOPSIS
    Build Signed Release APK cục bộ và đẩy trực tiếp lên GitHub Releases bằng gh CLI (~60 giây).
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File mobile/scripts/release_local.ps1 -Notes "Tinh chỉnh UI Liquid Glass"
#>
param(
    [string]$Tag = "",
    [string]$Notes = "",
    [switch]$SkipTest,
    [switch]$SkipBuild
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path "$PSScriptRoot\..\..").Path
$MobileDir = Join-Path $RepoRoot "mobile"
$PubspecPath = Join-Path $MobileDir "pubspec.yaml"

# Đọc phiên bản hiện tại từ mobile/pubspec.yaml
$pubContent = Get-Content $PubspecPath -Raw
if ($pubContent -notmatch "(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)") {
    throw "Không đọc được version từ $PubspecPath"
}
$verName = $Matches[1]
if ([string]::IsNullOrWhiteSpace($Tag)) {
    $Tag = "v$verName"
}

Write-Host "==> Phát hành cục bộ Mi Wi-Fi Guard $Tag" -ForegroundColor Cyan

# Kiểm tra key.properties tồn tại để đảm bảo không ký bằng Debug keystore
$keyProps = Join-Path $MobileDir "android\key.properties"
if (-not (Test-Path $keyProps)) {
    throw "Thiếu mobile/android/key.properties — huỷ phát hành để tránh ký nhầm Debug keystore!"
}

$flutter = "D:\Tools\flutter\bin\flutter.bat"
if (-not (Test-Path $flutter)) { $flutter = "flutter" }

Push-Location $MobileDir
try {
    if (-not $SkipTest) {
        Write-Host "[1/4] Chạy flutter test..." -ForegroundColor Yellow
        & $flutter test
        if ($LASTEXITCODE -ne 0) { throw "flutter test thất bại!" }
    }

    if (-not $SkipBuild) {
        Write-Host "[2/4] Build Signed Release APK (--split-per-abi)..." -ForegroundColor Yellow
        & $flutter build apk --release --split-per-abi
        if ($LASTEXITCODE -ne 0) { throw "flutter build apk thất bại!" }
    }
} finally {
    Pop-Location
}

$apkDir = Join-Path $MobileDir "build\app\outputs\flutter-apk"
$arm64Apk = Join-Path $apkDir "app-arm64-v8a-release.apk"
$arm32Apk = Join-Path $apkDir "app-armeabi-v7a-release.apk"
$x64Apk   = Join-Path $apkDir "app-x86_64-release.apk"

if (-not (Test-Path $arm64Apk)) { throw "Không tìm thấy $arm64Apk" }

# Xác minh chữ ký Release (cấm Debug keystore)
$apksigner = Get-ChildItem "$env:LOCALAPPDATA\Android\Sdk\build-tools" -Recurse -Filter "apksigner.bat" -ErrorAction SilentlyContinue | Sort-Object FullName | Select-Object -Last 1
if ($apksigner) {
    Write-Host "[3/4] Xác minh chữ ký Release APK..." -ForegroundColor Yellow
    $certOut = (& $apksigner.FullName verify --print-certs $arm64Apk) -join "`n"
    if ($certOut -match "CN=Android Debug") {
        throw "APK đang bị ký bằng Android Debug keystore! Huỷ phát hành."
    }
    Write-Host ($certOut -split "`n" | Select-String "DN:|SHA-256" | Out-String).Trim() -ForegroundColor Green
}

# Stage tệp tên chuẩn cho In-App OTA (UpdateService chọn theo ABI)
$stageDir = Join-Path $RepoRoot "release-artifacts\$Tag"
New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
$stagedFiles = @()
$pairs = @(
    @($arm64Apk, "MiWifiGuard-$Tag-arm64-v8a.apk"),
    @($arm32Apk, "MiWifiGuard-$Tag-armeabi-v7a.apk"),
    @($x64Apk,   "MiWifiGuard-$Tag-x86_64.apk")
)
foreach ($p in $pairs) {
    if (Test-Path $p[0]) {
        $dst = Join-Path $stageDir $p[1]
        Copy-Item -Force $p[0] $dst
        $stagedFiles += $dst
    }
}

Write-Host "[4/4] Đẩy trực tiếp $($stagedFiles.Count) APK lên GitHub Release $Tag..." -ForegroundColor Yellow
Push-Location $RepoRoot
try {
    $relExists = $false
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    & gh release view $Tag --json tagName *> $null
    if ($LASTEXITCODE -eq 0) { $relExists = $true }
    $ErrorActionPreference = $prevEap

    if ($relExists) {
        & gh release upload $Tag @stagedFiles --clobber
    } else {
        if ([string]::IsNullOrWhiteSpace($Notes)) {
            & gh release create $Tag @stagedFiles --title "Mi Wi-Fi Guard $Tag" --generate-notes
        } else {
            & gh release create $Tag @stagedFiles --title "Mi Wi-Fi Guard $Tag" --notes $Notes
        }
    }
    if ($LASTEXITCODE -ne 0) { throw "Đẩy GitHub Release thất bại!" }
    gh release view $Tag --json url,tagName
} finally {
    Pop-Location
}
Write-Host "==> Hoàn tất phát hành $Tag!" -ForegroundColor Green
