<#
.SYNOPSIS
    One-click deploy + test SketchUp MCP (AutoCAD 2026 -> SketchUp 2027)
    Steps:
    1. Sync code to project directory
    2. Build Node.js Bridge (TypeScript)
    3. Verify test files exist
    4. Start Bridge (background)
    5. Prompt to start SketchUp Server
    6. Run automated tests
    7. Show results

.PARAMETER DxfPath
    Test DXF path (no default — required; e.g. "D:\cad\floor.dxf")

.PARAMETER PdfPath
    Test PDF path (no default — required; e.g. "D:\cad\floor.pdf")

.PARAMETER ProjectRoot
    Project root directory (default: this script's own folder, i.e. where the
    reference is unpacked; pass -ProjectRoot to override)

.PARAMETER SourceRoot
    Source code directory (default: script directory's outputs/)

.PARAMETER SkipBuild
    Skip npm build

.PARAMETER SkipSync
    Skip code sync

.EXAMPLE
    .\run-all.ps1

.EXAMPLE
    .\run-all.ps1 -DxfPath "D:\cad\floor.dxf" -PdfPath "D:\cad\floor.pdf"

.EXAMPLE
    .\run-all.ps1 -ProjectRoot "D:\my-sketchup-mcp"
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$DxfPath,
    [Parameter(Mandatory=$true)]
    [string]$PdfPath,
    [string]$ProjectRoot = "",
    [string]$SourceRoot = "",
    [switch]$SkipBuild,
    [switch]$SkipSync
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Colors
function Write-Step { param($msg) Write-Host "`n========== $msg ==========" -ForegroundColor Yellow }
function Write-Info { param($msg) Write-Host "[INFO] $msg" -ForegroundColor Cyan }
function Write-Pass { param($msg) Write-Host "[PASS] $msg" -ForegroundColor Green }
function Write-Fail { param($msg) Write-Host "[FAIL] $msg" -ForegroundColor Red }
function Write-Warn { param($msg) Write-Host "[WARN] $msg" -ForegroundColor Yellow }

# Resolve ProjectRoot / SourceRoot relative to this script's location (portable, no hardcoded home paths)
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
if (-not $ProjectRoot) {
    $ProjectRoot = $scriptDir
}
if (-not $SourceRoot) {
    $SourceRoot = $scriptDir
}

Write-Step "One-click Deploy & Test SketchUp MCP"
Write-Info "ProjectRoot : $ProjectRoot"
Write-Info "SourceRoot  : $SourceRoot"
Write-Info "DXF         : $DxfPath"
Write-Info "PDF         : $PdfPath"

# ========== Step 1: Sync code ==========
if (-not $SkipSync) {
    Write-Step "1/6 Sync code to project directory"
    $dirs = @("ruby-plugin", "bridge")
    foreach ($dir in $dirs) {
        $src = Join-Path $SourceRoot $dir
        $dst = Join-Path $ProjectRoot $dir
        if (Test-Path $src) {
            Write-Info "Copy $dir ..."
            Copy-Item "$src\*" $dst -Recurse -Force -ErrorAction Stop
            Write-Pass "  $dir sync complete"
        } else {
            Write-Fail "  Source not found: $src"
            exit 1
        }
    }
} else {
    Write-Warn "Skipping code sync (-SkipSync)"
}

# ========== Step 2: Build Bridge ==========
if (-not $SkipBuild) {
    Write-Step "2/6 Build Node.js Bridge"
    $bridgeDir = Join-Path $ProjectRoot "bridge"
    Push-Location $bridgeDir
    try {
        if (-not (Test-Path "node_modules")) {
            Write-Info "npm install ..."
            npm install 2>&1 | ForEach-Object { Write-Host "  $_" }
        }
        Write-Info "npm run build ..."
        $buildOutput = npm run build 2>&1
        $buildOutput | ForEach-Object { Write-Host "  $_" }
        $buildExit = $LASTEXITCODE
        if ($buildExit -eq 0 -and (Test-Path "dist\mcp-tcp-bridge.js")) {
            Write-Pass "Bridge build complete (exit code 0)"
        } else {
            Write-Fail "Build failed (exit code $buildExit). TS errors above."
            exit 1
        }
    } finally {
        Pop-Location
    }
} else {
    Write-Warn "Skipping build (-SkipBuild)"
}

# ========== Step 3: Verify test files ==========
Write-Step "3/6 Verify test files"
$filesOK = $true
foreach ($f in @($DxfPath, $PdfPath)) {
    if (Test-Path $f) {
        Write-Pass "  Found: $f"
    } else {
        Write-Fail "  Missing: $f"
        $filesOK = $false
    }
}
if (-not $filesOK) {
    Write-Warn "Please generate DXF (R2000) + PDF from AutoCAD 2026 PLOT first"
    Write-Warn "DXF: save as R2000/R2013 for best compatibility"
    exit 1
}

# ========== Step 4: Start Bridge (background) ==========
Write-Step "4/6 Start Bridge (background)"
$bridgeExe = Join-Path $ProjectRoot "bridge\dist\mcp-tcp-bridge.js"
$bridgeLogOut = Join-Path $env:TEMP "mcp-bridge.out.log"
$bridgeLogErr = Join-Path $env:TEMP "mcp-bridge.err.log"

# 清理舊日誌
Remove-Item $bridgeLogOut, $bridgeLogErr -ErrorAction SilentlyContinue

$bridgeProcess = Start-Process "node" -ArgumentList "`"$bridgeExe`"" -NoNewWindow -PassThru `
    -RedirectStandardOutput $bridgeLogOut -RedirectStandardError $bridgeLogErr

Write-Info "Bridge PID: $($bridgeProcess.Id)"
Write-Info "Log: $bridgeLogOut / $bridgeLogErr"

# Wait for Bridge connection
Write-Info "Waiting for Bridge to connect to SketchUp..."
$connected = $false
for ($i = 1; $i -le 15; $i++) {
    Start-Sleep -Seconds 1
    $logContent = ""
    $logContent += (Get-Content $bridgeLogOut -ErrorAction SilentlyContinue -Raw)
    $logContent += (Get-Content $bridgeLogErr -ErrorAction SilentlyContinue -Raw)
    if ($logContent -match "Connected to SketchUp MCP") {
        Write-Pass "Bridge connected"
        $connected = $true
        break
    }
    if ($logContent -match "ECONNREFUSED|Connection refused") {
        Write-Warn "Bridge connection refused (SketchUp Server not running?), waiting..."
    }
}

if (-not $connected) {
    Write-Warn "Bridge not connected yet. SketchUp Server may not be started."
    Write-Warn "Please start SketchUp and run: Plugins -> MCP Server v2.0 -> Start Server"
}

# ========== Step 5: Prompt to start SketchUp ==========
Write-Step "5/6 Please start SketchUp Server (manual step)"
Write-Warn "Please run in SketchUp 2027:"
Write-Warn "  Plugins -> MCP Server v2.0 -> Start Server"
Write-Warn "Ruby Console should show: [HH:MM:SS] MCP [INFO]: Server started and listening"
Write-Warn ""
Write-Warn "Press Enter when ready to continue..."
$null = Read-Host

# ========== Step 6: Run tests ==========
Write-Step "6/6 Run automated tests"
# 優先使用 SourceRoot (已修正 $Host→$McpHost 的新版)，避免用到專案目錄的舊版
$testScript = Join-Path $SourceRoot "test-core6.ps1"
if (-not (Test-Path $testScript)) {
    $testScript = Join-Path $ProjectRoot "test-core6.ps1"
    if (-not (Test-Path $testScript)) {
        Write-Fail "Test script not found: $testScript"
        exit 1
    }
}

Write-Info "Running test script..."
$oldPref = $ErrorActionPreference
$ErrorActionPreference = "Continue"

# 呼叫子進程並捕獲輸出 + exit code
$testOutput = & powershell -NoProfile -ExecutionPolicy Bypass -File $testScript `
    -DxfPath $DxfPath -PdfPath $PdfPath 2>&1 | Out-String
$testExitCode = $LASTEXITCODE

$ErrorActionPreference = $oldPref

# 顯示測試輸出
Write-Host $testOutput

# Parse result from test output
$lastLine = ($testOutput -split "`n") | Where-Object { $_ -match "passed" } | Select-Object -Last 1
if ($lastLine -and $lastLine -match "(\d+)\s*/\s*(\d+)\s*passed") {
    $passed = [int]$matches[1]
    $total = [int]$matches[2]
    if ($passed -eq $total) {
        Write-Pass "`nSUCCESS: All $total / $total tests passed! Workflow ready."
    } else {
        Write-Fail "`nFAILED: $passed / $total passed, $($total - $passed) failed"
    }
} else {
    Write-Warn "Could not parse test result from output."
    if ($testExitCode -ne 0) {
        Write-Warn "Test script exited with code: $testExitCode"
    }
}

# Bridge still running
Write-Warn "`nBridge still running in background (PID: $($bridgeProcess.Id))"
Write-Warn "To stop: Stop-Process -Id $($bridgeProcess.Id) -Force"
Write-Warn "Or keep it for next run"

Write-Step "Done"