param (
    [ValidateSet("patch", "minor", "major", "custom")]
    [string]$BumpType = "patch",

    [string]$CustomVersion = "",
    [string]$ReleaseTitle = "",
    [string]$ReleaseNotes = "",
    [switch]$DryRun,
    [switch]$SkipPush,
    [switch]$SkipTest,
    [switch]$BuildLocalApk
)

$ErrorActionPreference = "Stop"
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..\..")).Path
$mobileDir = Join-Path -Path $repoRoot -ChildPath "mobile-app"
$pubspecPath = Join-Path -Path $mobileDir -ChildPath "pubspec.yaml"

if (-not (Test-Path $pubspecPath)) {
    Write-Error "Không tìm thấy mobile-app/pubspec.yaml tại: $pubspecPath"
    exit 1
}

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "   QUY TRÌNH PHÁT HÀNH PHIÊN BẢN MỚI      " -ForegroundColor Cyan
Write-Host "   MI ROUTER AX3000 - LIQUID GLASS        " -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan

# 1. Đọc version từ mobile-app/pubspec.yaml (dạng version: X.Y.Z+BUILD)
$pubspecContent = [System.IO.File]::ReadAllText($pubspecPath, [System.Text.Encoding]::UTF8)
$verMatch = [regex]::Match($pubspecContent, '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)(?:\+(\d+))?\s*$')

if (-not $verMatch.Success) {
    Write-Error "Không thể trích xuất trường 'version:' từ mobile-app/pubspec.yaml"
    exit 1
}

$currentVersion = $verMatch.Groups[1].Value
$currentBuild = if ($verMatch.Groups[2].Success) { [int]$verMatch.Groups[2].Value } else { 1 }
$newBuild = $currentBuild + 1

# 2. Tính phiên bản mới theo SemVer
$parts = $currentVersion.Split('.')
$major = [int]$parts[0]
$minor = [int]$parts[1]
$patch = [int]$parts[2]

switch ($BumpType) {
    "patch"  { $patch++; $newVersion = "$major.$minor.$patch" }
    "minor"  { $minor++; $patch = 0; $newVersion = "$major.$minor.$patch" }
    "major"  { $major++; $minor = 0; $patch = 0; $newVersion = "$major.$minor.$patch" }
    "custom" {
        if ([string]::IsNullOrWhiteSpace($CustomVersion)) {
            Write-Error "Vui lòng cung cấp -CustomVersion khi chọn BumpType = custom"
            exit 1
        }
        $newVersion = $CustomVersion.TrimStart('v', 'V')
    }
}

$newPubspecVersion = "${newVersion}+${newBuild}"
$tag = "v$newVersion"
Write-Host "Phiên bản hiện tại : ${currentVersion}+${currentBuild}" -ForegroundColor Gray
Write-Host "Phiên bản mới      : $newPubspecVersion" -ForegroundColor Green
Write-Host "Git Tag phát hành  : $tag" -ForegroundColor Green

# 3. Kiểm tra Web App (Python) & Mobile App (Flutter)
if (-not $SkipTest) {
    Write-Host "`n[1/6] Kiểm tra cú pháp Web App (Python)..." -ForegroundColor Yellow
    Push-Location $repoRoot
    try {
        python -m py_compile web-app/router_client.py web-app/server.py web-app/tools/probe.py web-app/tools/scan.py
        if ($LASTEXITCODE -ne 0) { throw "Lỗi cú pháp Python trong web-app!" }
    } finally { Pop-Location }

    Write-Host "Kiểm tra Flutter analyze & test..." -ForegroundColor Yellow
    Push-Location $mobileDir
    try {
        flutter pub get
        if ($LASTEXITCODE -ne 0) { throw "flutter pub get thất bại!" }
        flutter analyze --no-fatal-infos
        if ($LASTEXITCODE -ne 0) { throw "flutter analyze phát hiện lỗi!" }
        flutter test
        if ($LASTEXITCODE -ne 0) { throw "flutter test thất bại!" }
    } finally { Pop-Location }
    Write-Host "Kiểm tra thành công! (ALL CHECKS PASSED)" -ForegroundColor Green
} else {
    Write-Host "`n[1/6] Bỏ qua bước kiểm tra theo yêu cầu (-SkipTest)." -ForegroundColor Gray
}

# 4. Trích xuất Release Notes nếu chưa cung cấp
if ([string]::IsNullOrWhiteSpace($ReleaseNotes)) {
    Write-Host "`n[2/6] Trích xuất changelog từ git log..." -ForegroundColor Yellow
    Push-Location $repoRoot
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $lastTag = git describe --tags --abbrev=0 2>$null
        $rawLog = if ($LASTEXITCODE -eq 0 -and $lastTag) {
            git log "${lastTag}..HEAD" --oneline --no-merges 2>$null
        } else {
            git log -n 10 --oneline --no-merges 2>$null
        }
        if ($LASTEXITCODE -ne 0) { $rawLog = $null }
    } finally {
        $ErrorActionPreference = $prevEap
        Pop-Location
    }

    if ($rawLog) {
        $ReleaseNotes = ($rawLog | ForEach-Object { "- $_" }) -join "`n"
    } else {
        $ReleaseNotes = "- Nâng cấp quản lý Router Xiaomi AX3000`n- Tối ưu giao diện Liquid Glass"
    }
}

if ([string]::IsNullOrWhiteSpace($ReleaseTitle)) {
    $ReleaseTitle = "Phiên bản $newVersion - Mi Router AX3000"
}
Write-Host "Release Title: $ReleaseTitle" -ForegroundColor Gray

# 5. Cập nhật mobile-app/pubspec.yaml
Write-Host "`n[3/6] Cập nhật mobile-app/pubspec.yaml..." -ForegroundColor Yellow
$newPubspecContent = [regex]::Replace(
    $pubspecContent,
    '(?m)^version:\s*[^\r\n]+',
    "version: $newPubspecVersion",
    1
)

if ($DryRun) {
    Write-Host "[DRY RUN] Đã mô phỏng nâng cấp lên $newPubspecVersion (tag $tag), không ghi đĩa." -ForegroundColor Magenta
    Write-Host "Nội dung Release Notes dự kiến:`n$ReleaseNotes" -ForegroundColor Gray
    exit 0
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($pubspecPath, $newPubspecContent, $utf8NoBom)
Write-Host "Đã cập nhật version: $newPubspecVersion" -ForegroundColor Green

# 6. Tùy chọn đóng gói APK Release cục bộ
$targetApkPath = ""
if ($BuildLocalApk) {
    $keyPropsPath = Join-Path -Path $mobileDir -ChildPath "android\key.properties"
    if (-not (Test-Path $keyPropsPath)) {
        throw "Thiếu mobile-app/android/key.properties! Không cho phép phát hành APK ký debug để tránh xung đột cập nhật OTA."
    }
    Write-Host "`n[4/6] Đóng gói Android Release APK cục bộ..." -ForegroundColor Yellow
    Push-Location $mobileDir
    try {
        flutter build apk --release
        if ($LASTEXITCODE -ne 0) { throw "Lỗi khi build Flutter Release APK!" }
    } finally { Pop-Location }

    $releaseApkPath = Join-Path -Path $mobileDir -ChildPath "build\app\outputs\flutter-apk\app-release.apk"
    $apkSigner = Get-ChildItem "$env:LOCALAPPDATA\Android\Sdk\build-tools\*\apksigner.bat" -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1
    if ($apkSigner) {
        $certInfo = & $apkSigner.FullName verify --print-certs $releaseApkPath 2>&1 | Out-String
        if ($LASTEXITCODE -ne 0) { throw "Xác minh chữ ký APK thất bại!`n$certInfo" }
        if ($certInfo -match "CN=Android Debug") {
            throw "Phát hiện APK bị ký bằng Android Debug keystore! Đã huỷ để tránh xung đột cập nhật."
        }
    }
    $artifactsDir = Join-Path -Path $repoRoot -ChildPath "release-artifacts"
    if (-not (Test-Path $artifactsDir)) { New-Item -ItemType Directory -Path $artifactsDir -Force | Out-Null }
    $targetApkPath = Join-Path -Path $artifactsDir -ChildPath "MiRouter-$tag.apk"
    Copy-Item -Path $releaseApkPath -Destination $targetApkPath -Force
    Write-Host "Đã tạo file APK: $targetApkPath" -ForegroundColor Green
} else {
    Write-Host "`n[4/6] Bỏ qua build APK cục bộ (GitHub Actions sẽ tự build Android APK + iOS IPA khi push tag)." -ForegroundColor Gray
}

# 7. Tạo Git Commit & Annotated Tag
Write-Host "`n[5/6] Tạo Git Commit và Annotated Tag $tag..." -ForegroundColor Yellow
Push-Location $repoRoot
try {
    git add mobile-app/pubspec.yaml
    $commitMsg = "chore(release): bump version to $tag`n`n$ReleaseTitle`n`n$ReleaseNotes"
    git commit -m $commitMsg
    $tagAnnotation = "$ReleaseTitle`n`n$ReleaseNotes"
    git tag -a $tag -m $tagAnnotation -f
    Write-Host "Đã tạo commit và tag $tag thành công!" -ForegroundColor Green

    # 8. Đẩy lên GitHub
    if (-not $SkipPush) {
        Write-Host "`n[6/6] Đẩy Commit và Tag lên GitHub origin..." -ForegroundColor Yellow
        git push origin HEAD
        git push origin $tag --force
        Write-Host "Đã đẩy tag $tag lên GitHub! GitHub Actions sẽ tự động build Android + iOS và tạo Release." -ForegroundColor Green

        if ($BuildLocalApk -and $targetApkPath -and (Get-Command gh -ErrorAction SilentlyContinue)) {
            Write-Host "Đang tải APK cục bộ lên GitHub Release qua gh CLI..." -ForegroundColor Yellow
            gh release create $tag $targetApkPath --title $ReleaseTitle --notes $ReleaseNotes 2>$null
            if ($LASTEXITCODE -ne 0) {
                gh release upload $tag $targetApkPath --clobber
                gh release edit $tag --title $ReleaseTitle --notes $ReleaseNotes
            }
        }

        Write-Host "`n🎉 Bản phát hành sẽ xuất hiện tại:" -ForegroundColor Cyan
        Write-Host "👉 https://github.com/khuongnv/router-xiaomi-ax3000/releases/tag/$tag" -ForegroundColor Cyan
    } else {
        Write-Host "`n[6/6] Bỏ qua bước đẩy lên GitHub theo yêu cầu (-SkipPush)." -ForegroundColor Yellow
        Write-Host "Đẩy thủ công: git push origin HEAD; git push origin $tag" -ForegroundColor Gray
    }
} finally { Pop-Location }

Write-Host "`n==========================================" -ForegroundColor Green
Write-Host "   PHÁT HÀNH $tag HOÀN TẤT THÀNH CÔNG!     " -ForegroundColor Green
Write-Host "==========================================" -ForegroundColor Green
