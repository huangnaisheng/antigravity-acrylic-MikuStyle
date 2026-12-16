<#
.SYNOPSIS
  一键更新 Antigravity 并在更新完成后自动重新应用初音未来赛博亚克力美化主题。

.PARAMETER SkipUpdate
  跳过 winget 更新步骤（适合你已从官网手动覆盖安装新版后，直接一键刷新备份并重打美化补丁）。

.PARAMETER Force
  无需交互确认，直接关闭正在运行的 Antigravity 并开始更新。

.PARAMETER NoLaunch
  更新并打完补丁后不自动启动 Antigravity。
#>
param(
    [switch]$SkipUpdate,
    [switch]$Force,
    [switch]$NoLaunch
)

$ErrorActionPreference = "Stop"

$teal  = "$([char]27)[38;2;57;230;194m"
$pink  = "$([char]27)[38;2;255;92;138m"
$blue  = "$([char]27)[38;2;101;184;255m"
$amber = "$([char]27)[38;2;245;158;11m"
$dim   = "$([char]27)[38;2;125;150;171m"
$reset = "$([char]27)[0m"

$appDir       = "$env:LOCALAPPDATA\Programs\antigravity"
$appExe       = Join-Path $appDir "Antigravity.exe"
$resourcesDir = Join-Path $appDir "resources"
$asarFile     = Join-Path $resourcesDir "app.asar"
$backupFile   = Join-Path $resourcesDir "app.asar.bak"
$patchScript  = Join-Path $PSScriptRoot "Install-MikuThemePatch.ps1"

Write-Host ""
Write-Host "$teal  ╔═══════════════════════════════════════════════════════════╗$reset"
Write-Host "$teal  ║    ANTIGRAVITY 一键更新 + MIKU 美化自动恢复脚本           ║$reset"
Write-Host "$teal  ╚═══════════════════════════════════════════════════════════╝$reset"
Write-Host ""

if (-not (Test-Path $patchScript)) {
    Write-Host "$pink[!] 未找到美化脚本: $patchScript$reset"
    exit 1
}

function Get-AntigravityVersion {
    if (Test-Path $appExe) {
        try {
            return (Get-Item $appExe).VersionInfo.ProductVersion
        } catch {
            return "unknown"
        }
    }
    return "not-installed"
}

$oldVer = Get-AntigravityVersion
Write-Host "$dim  当前已安装版本: $oldVer$reset"

# 1. 关闭正在运行的 Antigravity 进程（释放 app.asar 文件锁）
$running = Get-Process -Name "Antigravity" -ErrorAction SilentlyContinue
if ($running) {
    if (-not $Force) {
        Write-Host "$amber[1/4] 检测到 Antigravity 正在运行（更新和注入补丁前需要先关闭）。$reset"
        $ans = Read-Host "      按回车关闭 Antigravity 并继续，输入 n 取消"
        if ($ans -match "^[nN]") {
            Write-Host "$dim  已取消操作。$reset"
            exit 0
        }
    } else {
        Write-Host "$blue[1/4] 正在关闭 Antigravity 进程...$reset"
    }

    # 先尝试优雅关闭，再强制清理残留进程
    $running | ForEach-Object { $_.CloseMainWindow() | Out-Null }
    Start-Sleep -Seconds 2
    Get-Process -Name "Antigravity" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

    # 等待文件锁完全释放
    $waited = 0
    while ((Get-Process -Name "Antigravity" -ErrorAction SilentlyContinue) -and $waited -lt 10) {
        Start-Sleep -Milliseconds 500
        $waited++
    }
    Start-Sleep -Milliseconds 800
    Write-Host "$teal      Antigravity 已关闭。$reset"
} else {
    Write-Host "$dim[1/4] Antigravity 当前未运行，继续...$reset"
}

# 2. 更新 Antigravity
if (-not $SkipUpdate) {
    Write-Host "$blue[2/4] 正在检查并更新 Antigravity...$reset"
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    $wingetOk = $false

    if ($winget) {
        & winget upgrade --id Google.Antigravity --accept-source-agreements --accept-package-agreements
        $exitCode = $LASTEXITCODE
        # 0 = 成功更新；-1978335189 (0x8A15002B) = 已是最新版本无需更新
        if ($exitCode -eq 0 -or $exitCode -eq -1978335189) {
            $wingetOk = $true
        } else {
            Write-Host "$amber      winget 返回退出码 $exitCode（可能未通过 winget 安装或源暂未同步新版）。$reset"
        }
    } else {
        Write-Host "$amber      未检测到 winget 命令。$reset"
    }

    if (-not $wingetOk) {
        Write-Host ""
        Write-Host "$amber      你可以现在从官网下载最新安装包覆盖安装：$reset"
        Write-Host "$blue      https://antigravity.google$reset"
        $openChoice = Read-Host "      输入 o 用浏览器打开官网并等待你安装完，直接按回车则跳过更新直接重打美化补丁"
        if ($openChoice -match "^[oO]") {
            Start-Process "https://antigravity.google"
            Read-Host "      请完成覆盖安装并关闭自动弹出的 Antigravity，然后按回车继续打美化补丁"
            Get-Process -Name "Antigravity" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 1
        }
    }
} else {
    Write-Host "$dim[2/4] 已指定 -SkipUpdate，跳过客户端更新步骤。$reset"
}

$newVer = Get-AntigravityVersion
Write-Host "$teal      更新后版本: $newVer$reset"

# 3. 如果 app.asar 是未注入补丁的官方新版，刷新 app.asar.bak 备份
Write-Host "$blue[3/4] 正在检查官方备份 app.asar.bak...$reset"
if (Test-Path $asarFile) {
    $isPatched = $false
    try {
        # 只读取前 4MB 或检索是否已有注入标记（使用字节流快速判断）
        $bytes = [System.IO.File]::ReadAllBytes($asarFile)
        $marker = [System.Text.Encoding]::ASCII.GetBytes("ANTIGRAVITY SELF-CONTAINED CYBER ACRYLIC THEME ENGINE")
        $textSample = [System.Text.Encoding]::ASCII.GetString($bytes)
        if ($textSample.Contains("ANTIGRAVITY SELF-CONTAINED CYBER ACRYLIC THEME ENGINE")) {
            $isPatched = $true
        }
    } catch {
        $isPatched = $false
    }

    if (-not $isPatched) {
        Copy-Item -Path $asarFile -Destination $backupFile -Force
        Write-Host "$teal      检测到全新官方 app.asar，已刷新出厂备份 app.asar.bak！$reset"
    } else {
        Write-Host "$dim      当前 app.asar 已包含美化补丁，保留现有出厂备份 app.asar.bak。$reset"
    }
} else {
    Write-Host "$pink[!] 未找到 $asarFile，无法继续注入美化。$reset"
    exit 1
}

# 4. 重新运行美化注入脚本
Write-Host "$blue[4/4] 正在重新注入初音赛博亚克力美化主题...$reset"
& $patchScript

# 5. 重新启动 Antigravity
if (-not $NoLaunch -and (Test-Path $appExe)) {
    Write-Host "$teal[√] 全部完成！正在重新启动 Antigravity...$reset"
    Start-Process -FilePath $appExe
} else {
    Write-Host "$teal[√] 全部完成！手动启动 Antigravity 即可生效。$reset"
}
Write-Host ""
