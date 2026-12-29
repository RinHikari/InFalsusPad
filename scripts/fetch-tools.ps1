<#
.SYNOPSIS
    一键拉取 InFalsusPad v2.027 Windows 端有线 USB 工具链（adb.exe + libimobiledevice iproxy/idevice_id）。
.EXAMPLE
    .\fetch-tools.ps1
    .\fetch-tools.ps1 -TargetDir ".\Releases\InFalsusPad-v2.027-win-x64\tools"
#>
param(
    [string]$TargetDir = ""
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$ScriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $ScriptRoot

if ([string]::IsNullOrWhiteSpace($TargetDir)) {
    $winPortableDir = Join-Path $RepoRoot "Releases\InFalsusPad-v2.027-win-x64"
    if (Test-Path (Join-Path $ScriptRoot "InFalsusPad.exe")) {
        $TargetDir = Join-Path $ScriptRoot "tools"
    } elseif (Test-Path $winPortableDir) {
        $TargetDir = Join-Path $winPortableDir "tools"
    } else {
        $TargetDir = Join-Path $RepoRoot "desktop\tools"
    }
}

Write-Host "=====================================================" -ForegroundColor Cyan
Write-Host "  InFalsusPad v2.027 有线 USB 工具链拉取脚本" -ForegroundColor Cyan
Write-Host "  目标目录: $TargetDir" -ForegroundColor Gray
Write-Host "=====================================================" -ForegroundColor Cyan

New-Item -ItemType Directory -Force -Path "$TargetDir" | Out-Null
$TempDir = Join-Path $env:TEMP ("infalsuspad_v2_tools_" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path "$TempDir" | Out-Null

$adbOk = $false
$iosOk = $false

try {
    # 1. Android platform-tools (adb.exe)
    Write-Host "`n[1/2] 正在下载 Google 官方 platform-tools (adb.exe)..." -ForegroundColor Yellow
    $adbZip = Join-Path $TempDir "platform-tools.zip"
    $adbExtract = Join-Path $TempDir "platform-tools"
    try {
        Invoke-WebRequest -Uri "https://dl.google.com/android/repository/platform-tools-latest-windows.zip" -OutFile "$adbZip" -UseBasicParsing -TimeoutSec 120
        Expand-Archive -Path "$adbZip" -DestinationPath "$adbExtract" -Force
        $ptRoot = Join-Path $adbExtract "platform-tools"
        foreach ($f in @("adb.exe", "AdbWinApi.dll", "AdbWinUsbApi.dll", "libwinpthread-1.dll")) {
            $src = Join-Path $ptRoot $f
            if (Test-Path "$src") {
                Copy-Item "$src" -Destination (Join-Path $TargetDir $f) -Force
            }
        }
        if (Test-Path (Join-Path $TargetDir "adb.exe")) {
            $adbOk = $true
            Write-Host "  [OK] Android ADB 工具已就绪。" -ForegroundColor Green
        }
    } catch {
        Write-Host "  [WARN] Android platform-tools 下载失败: $($_.Exception.Message)" -ForegroundColor Red
    }

    # 2. Windows x64 libimobiledevice (iproxy.exe / idevice_id.exe)
    Write-Host "`n[2/2] 正在获取 Windows x64 版 libimobiledevice..." -ForegroundColor Yellow
    $iosZip = Join-Path $TempDir "libimobiledevice.zip"
    $iosExtract = Join-Path $TempDir "libimobiledevice"
    $headers = @{ "User-Agent" = "InFalsusPad-v2-ToolsFetcher" }
    $downloadUrl = $null

    foreach ($api in @(
        "https://api.github.com/repos/libimobiledevice-win32/imobiledevice-net/releases/latest",
        "https://api.github.com/repos/L1ghtmann/libimobiledevice/releases/latest"
    )) {
        try {
            $release = Invoke-RestMethod -Uri $api -Headers $headers -TimeoutSec 30
            $asset = $release.assets | Where-Object {
                ($_.name -match "(win-x64|win64|windows.*x64).*\.zip$") -and ($_.name -notmatch "(osx|macos|linux)")
            } | Select-Object -First 1

            if ($null -ne $asset -and -not [string]::IsNullOrWhiteSpace($asset.browser_download_url)) {
                $downloadUrl = $asset.browser_download_url
                Write-Host "  发现版本: $($release.tag_name) ($($asset.name))" -ForegroundColor Gray
                break
            }
        } catch {
            Write-Host "  源不可达 ($api)，尝试备用源..." -ForegroundColor DarkGray
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($downloadUrl)) {
        try {
            Invoke-WebRequest -Uri $downloadUrl -OutFile "$iosZip" -Headers $headers -UseBasicParsing -TimeoutSec 120
            Expand-Archive -Path "$iosZip" -DestinationPath "$iosExtract" -Force
            $iproxyFound = Get-ChildItem -Path "$iosExtract" -Recurse -Filter "iproxy.exe" | Select-Object -First 1
            if ($null -ne $iproxyFound) {
                Get-ChildItem -Path "$($iproxyFound.DirectoryName)" -File | Where-Object {
                    $_.Extension -eq ".dll" -or
                    $_.Name -in @("iproxy.exe", "idevice_id.exe", "ideviceinfo.exe", "idevicepair.exe")
                } | ForEach-Object {
                    Copy-Item "$($_.FullName)" -Destination (Join-Path $TargetDir $_.Name) -Force
                }
            }
            if ((Test-Path (Join-Path $TargetDir "iproxy.exe")) -and (Test-Path (Join-Path $TargetDir "idevice_id.exe"))) {
                $iosOk = $true
                Write-Host "  [OK] iOS / iPadOS libimobiledevice 工具已就绪。" -ForegroundColor Green
            }
        } catch {
            Write-Host "  [WARN] libimobiledevice 下载或解压失败: $($_.Exception.Message)" -ForegroundColor Red
        }
    }
} finally {
    Remove-Item -Path "$TempDir" -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "`n==================== 组件校验结果 ====================" -ForegroundColor Cyan
foreach ($item in @("adb.exe", "AdbWinApi.dll", "AdbWinUsbApi.dll", "iproxy.exe", "idevice_id.exe")) {
    $exists = Test-Path (Join-Path $TargetDir $item)
    if ($exists) {
        Write-Host ("  [OK]      {0}" -f $item) -ForegroundColor Green
    } else {
        Write-Host ("  [MISSING] {0}" -f $item) -ForegroundColor Red
    }
}

if (-not $adbOk -or -not $iosOk) {
    Write-Host "`n若网络受限，请手动下载并放入: $TargetDir" -ForegroundColor Yellow
    Write-Host "  - Android ADB: https://dl.google.com/android/repository/platform-tools-latest-windows.zip" -ForegroundColor Cyan
    Write-Host "  - iOS Tools:   https://github.com/libimobiledevice-win32/imobiledevice-net/releases" -ForegroundColor Cyan
    Write-Host "  - Apple 驱动:  Microsoft Store 搜索安装“Apple Devices”并启动一次" -ForegroundColor Gray
}
