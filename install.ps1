<#
.SYNOPSIS
    SketchUp MCP v2.3.0（mm 單位）一鍵安裝：複製 Ruby 外掛、檢查 Node、產生客戶端設定檔。

.DESCRIPTION
    给初学者的安装脚本。做的事：
      1. 把 sketchup-mcp-v230-beginner.zip 解开（或复用已解开的文件夹）
      2. 找到你这台电脑实际的 SketchUp 插件目录（自动判断版本），复制 ruby-plugin 进去
      3. 检查 Node.js 在不在（bridge 需要它）
      4. 产生一份 Claude Desktop 的 mcp 设定，bridge 路径指向「真实的解开位置」，不再硬编到别人的路径

    复制插件到 AppData\Roaming 通常不需要管理员；如果你装 SketchUp 装在 ProgramData 或系统目录，脚本会提示你先开管理员 PowerShell。

.EXAMPLE
    # 放在 sketchup-mcp-v230-beginner.zip 旁边，直接跑：
    .\install.ps1

    # 指定 zip 位置：
    .\install.ps1 -ZipPath "D:\download\sketchup-mcp-v230-beginner.zip"
#>

[CmdletBinding()]
param(
    [string]$ZipPath
)

$ErrorActionPreference = "Stop"
# Fallback when $PSScriptRoot is empty (script run in a copied/temp context);
# a caller can always override with -ZipPath.
$ScriptDir = $PSScriptRoot
if (-not $ScriptDir) { $ScriptDir = (Get-Location).Path }
$ScriptDir = [string]$ScriptDir
if (-not $ZipPath) { $ZipPath = Join-Path $ScriptDir "sketchup-mcp-v230-beginner.zip" }

function Write-Step($msg)  { Write-Host "  [step] $msg" -ForegroundColor DarkGray }
function Write-Ok($msg)    { Write-Host "  [OK]   $msg" -ForegroundColor Green }
function Write-Warn($msg)  { Write-Host "  [WARN] $msg" -ForegroundColor Yellow }

$isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

Write-Host ""
Write-Host "SketchUp MCP v2.3.0 安装" -ForegroundColor Cyan
Write-Host ""

# ---------- 1. 解开 zip ----------
$ExtractRoot = Join-Path $ScriptDir "sketchup-mcp-reference"
if (Test-Path (Join-Path $ExtractRoot "ruby-plugin")) {
    Write-Step "已存在解开的文件夹，直接复用：$ExtractRoot"
} else {
    if (-not (Test-Path $ZipPath)) {
        Write-Host "[FAIL] 找不到 zip：$ZipPath" -ForegroundColor Red
        Write-Host "用 -ZipPath 指定正确位置，例如： .\install.ps1 -ZipPath D:\download\sketchup-mcp-v230-beginner.zip" -ForegroundColor Yellow
        exit 1
    }
    Write-Step "解开 $ZipPath -> $ExtractRoot"
    if (Test-Path $ExtractRoot) { Remove-Item $ExtractRoot -Recurse -Force }
    New-Item -ItemType Directory -Path $ExtractRoot -Force | Out-Null
    Expand-Archive -Path $ZipPath -DestinationPath $ExtractRoot -Force
}

# zip 裡顶层是 sketchup-mcp-reference/，找真正的 ruby-plugin
$RubyPluginDir = Get-ChildItem -Path $ExtractRoot -Recurse -Directory -Filter "ruby-plugin" -ErrorAction SilentlyContinue |
    Select-Object -First 1 -ExpandProperty FullName
if (-not $RubyPluginDir) {
    Write-Host "[FAIL] 解开後找不到 ruby-plugin 文件夹。zip 内容可能不对。" -ForegroundColor Red
    exit 1
}
$BridgeJs = Join-Path $ExtractRoot "bridge\mcp-tcp-bridge.js"
if (-not (Test-Path $BridgeJs)) {
    $BridgeJs = Get-ChildItem -Path $ExtractRoot -Recurse -Filter "mcp-tcp-bridge.js" -ErrorAction SilentlyContinue |
        Where-Object { $_.Directory.Name -eq "bridge" } | Select-Object -First 1 -ExpandProperty FullName
}
if (-not (Test-Path $BridgeJs)) {
    Write-Host "[FAIL] 找不到 bridge/mcp-tcp-bridge.js" -ForegroundColor Red
    exit 1
}
Write-Ok "ruby-plugin: $RubyPluginDir"
Write-Ok "bridge:      $BridgeJs"

# ---------- 2. 找 SketchUp 插件目录 ----------
Write-Host ""
Write-Host "找 SketchUp 插件目录..." -ForegroundColor Cyan
# 新版（2024+）多一层 SketchUp\： AppData\Roaming\SketchUp\SketchUp 20XX\SketchUp\Plugins
# 旧版：                          AppData\Roaming\SketchUp\SketchUp 20XX\Plugins
# 也可能在 ProgramData（全机器安装）
$Candidates = @()
$roots = @()
if (Test-Path "$env:APPDATA\SketchUp") { $roots += "$env:APPDATA\SketchUp" }
if (Test-Path "$env:ProgramData\SketchUp") { $roots += "$env:ProgramData\SketchUp" }
foreach ($root in $roots) {
    Get-ChildItem -Path $root -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match "SketchUp \d+" } | ForEach-Object {
            $ver = $_.Name
            foreach ($suffix in @("\SketchUp\Plugins", "\Plugins")) {
                $p = "$($_.FullName)$suffix"
                if (Test-Path $p) { $Candidates += [PSCustomObject]@{ Path = $p; Ver = $ver } }
            }
        }
}

if ($Candidates.Count -eq 0) {
    Write-Host "[FAIL] 找不到任何 SketchUp 插件目录。" -ForegroundColor Red
    Write-Host "请确认已安装 SketchUp 2024 或更新版本，再重跑。" -ForegroundColor Yellow
    exit 1
}
# 挑版本号最大的那个
$TopVer = $Candidates | Sort-Object { [int]($_.Ver -replace "SketchUp ","") } | Select-Object -Last 1
$PluginDir = $TopVer.Path
Write-Ok "SketchUp 版本:  $($TopVer.Ver)"
Write-Ok "插件目录:       $PluginDir"

# 目标：把 ruby-plugin 整个内容（su_mcp/ 等）复制到 <Plugins>\su_mcp
$Dest = Join-Path $PluginDir "su_mcp"
$CopyRoot = $RubyPluginDir
$Items = Get-ChildItem -Path $CopyRoot
if (Test-Path $Dest) {
    Write-Warn "已有 su_mcp，先备份为 su_mcp_backup_$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    Rename-Item -Path $Dest -NewName "su_mcp_backup_$(Get-Date -Format 'yyyyMMdd-HHmmss')" -ErrorAction Stop
}
foreach ($it in $Items) {
    try {
        Copy-Item -Path $it.FullName -Destination $PluginDir -Recurse -Force
        Write-Ok "复制 $($it.Name)"
    } catch {
        # 写 AppData 不需要 admin；写 ProgramData/系统目录才需要
        if ($PluginDir -like "$env:ProgramData*" -or $PluginDir -like "C:\Program Files*") {
            if (-not $isAdmin) {
                Write-Host ""
                Write-Host "[FAIL] 这个插件目录在受保护位置，需要管理员权限。" -ForegroundColor Red
                Write-Host "请「以系统管理员身分」重开 PowerShell，再跑一次 .\install.ps1" -ForegroundColor Yellow
                exit 1
            }
        }
        throw
    }
}

# ---------- 3. 检查 Node ----------
Write-Host ""
Write-Host "检查 Node.js..." -ForegroundColor Cyan
$nodeCmd = Get-Command node -ErrorAction SilentlyContinue
if (-not $nodeCmd) {
    Write-Warn "没找到 Node.js。bridge 需要它来连 Claude / Cursor。"
    Write-Host "  去 https://nodejs.org 装 LTS 版，装完重跑本脚本（或直接用下面的手动步骤）。" -ForegroundColor Yellow
} else {
    $nodeVer = (& node --version)
    Write-Ok "Node $nodeVer 已就绪"
}

# ---------- 4. 产生客户端设定（指向真实路径） ----------
Write-Host ""
Write-Host "产生客户端设定..." -ForegroundColor Cyan
$claudeCfg = @{
    mcpServers = @{
        sketchup = @{
            command = "node"
            args    = @($BridgeJs)
            env     = @{ SKETCHUP_MCP_HOST = "127.0.0.1"; SKETCHUP_MCP_PORT = "9876" }
        }
    }
} | ConvertTo-Json -Depth 8

$CfgOut = Join-Path $ScriptDir "claude-desktop-config.json"
$claudeCfg | Set-Content -Path $CfgOut -Encoding UTF8
Write-Ok "Claude Desktop 设定已写入：$CfgOut"
Write-Host "  把这段 JSON 放进 Claude Desktop：Settings -> Developer -> Edit Configurations -> claude_desktop_config.json" -ForegroundColor DarkGray

Write-Host ""
Write-Host "完成。接下来手动做（脚本不能替你做）：" -ForegroundColor Yellow
Write-Host "  1. 打开 SketchUp -> Plugins -> MCP Server v2.0 -> Start Server"
Write-Host "  2. 在 Claude / Cursor 裡加上面那份 JSON 的 mcp server"
Write-Host "  3. 让 AI 试：「画一个 1000mm 的立方体」，能画出来就是成功了"
Write-Host "  注意：所有尺寸单位都是 mm（v2.3.0），跟旧版英吋不一样。"
Write-Host ""
