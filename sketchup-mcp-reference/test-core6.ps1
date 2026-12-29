<#
.SYNOPSIS
    SketchUp MCP - 6 核心工具自動化測試腳本
    自動發送 JSON-RPC、驗證回傳、印出 PASS/FAIL

.DESCRIPTION
    測試順序：
    1. tools/list          - 確認連線、工具數
    2. import_cad          - 匯入 DXF (需先準備 test.dxf)
    3. import_pdf          - 匯入 PDF (預期失敗並給導向錯誤)
    4. transform_component - 移動/縮放匯入的 Group
    5. take_screenshot     - 截圖驗證 (檢查 image content)
    6. get_selection       - 基本查詢
    7. eval_ruby           - 逃生艙測試

.PARAMETER DxfPath
    測試用 DXF 絕對路徑 (AutoCAD 2026 PLOT 出來的)

.PARAMETER PdfPath
    測試用 PDF 絕對路徑

.PARAMETER McpHost
    MCP Server host (預設 127.0.0.1)

.PARAMETER Port
    MCP Server port (預設 9876)

.EXAMPLE
    .\test-core6.ps1 -DxfPath "D:\cad\floor.dxf" -PdfPath "D:\cad\floor.pdf"

.EXAMPLE
    .\test-core6.ps1 -DxfPath "D:\cad\floor.dxf" -Port 9877
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$DxfPath,

    [Parameter(Mandatory=$true)]
    [string]$PdfPath,

    [string]$McpHost = "127.0.0.1",
    [int]$Port = 9876,

    [int]$TimeoutMs = 30000,
    [int]$ScreenshotWaitMs = 2000
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# 顏色輸出
function Write-Pass { param($msg) Write-Host "[PASS] $msg" -ForegroundColor Green }
function Write-Fail { param($msg) Write-Host "[FAIL] $msg" -ForegroundColor Red }
function Write-Info { param($msg) Write-Host "[INFO] $msg" -ForegroundColor Cyan }
function Write-Warn { param($msg) Write-Host "[WARN] $msg" -ForegroundColor Yellow }
function Write-Step { param($msg) Write-Host "`n=== $msg ===" -ForegroundColor Yellow }

# 全域變數
$script:results = @()
$script:importedEntityId = $null
$script:tcpClient = $null
$script:stream = $null
$script:writer = $null
$script:reader = $null
$script:requestId = 0

# 連線函數
function Connect-Mcp {
    Write-Info "Connecting to ${McpHost}:${Port} ..."
    $script:tcpClient = New-Object System.Net.Sockets.TcpClient

    # 使用 BeginConnect + AsyncWaitHandle (PS 5.1 相容)
    try {
        $asyncResult = $script:tcpClient.BeginConnect($McpHost, $Port, $null, $null)
        $waitHandle = $asyncResult.AsyncWaitHandle
        $waitSuccess = $waitHandle.WaitOne($TimeoutMs)
        $waitHandle.Close()

        if (-not $waitSuccess) {
            $script:tcpClient.Close()
            throw "Connection timeout (${TimeoutMs}ms)"
        }
        $script:tcpClient.EndConnect($asyncResult)
    } catch [System.Net.Sockets.SocketException] {
        $inner = $_.Exception.InnerException
        $msg = if ($inner) { $inner.Message } else { $_.Exception.Message }
        throw "Socket error: $msg"
    } catch [System.TimeoutException] {
        throw "Connection timeout (${TimeoutMs}ms)"
    } catch {
        throw $_.Exception.Message
    }

    $script:stream = $script:tcpClient.GetStream()
    $script:writer = New-Object System.IO.StreamWriter($script:stream)
    $script:writer.AutoFlush = $true
    $script:reader = New-Object System.IO.StreamReader($script:stream)
    Write-Pass "Connected"
}

# 斷線函數
function Disconnect-Mcp {
    if ($script:reader) { $script:reader.Close() }
    if ($script:writer) { $script:writer.Close() }
    if ($script:stream) { $script:stream.Close() }
    if ($script:tcpClient) { $script:tcpClient.Close() }
}

# 發送 JSON-RPC 請求
function Send-Request {
    param(
        [string]$Method,
        [hashtable]$Params,
        [string]$Id = ($script:requestId++)
    )

    $request = @{
        jsonrpc = "2.0"
        id      = $Id
        method  = $Method
        params  = $Params
    } | ConvertTo-Json -Depth 10 -Compress

    $script:writer.WriteLine($request)

    # 讀取回應 (按行)
    $responseLine = $script:reader.ReadLine()
    if (-not $responseLine) {
        throw "No response (connection closed?)"
    }

    $response = $responseLine | ConvertFrom-Json
    return $response
}

# 驗證工具
function Assert-Response {
    param(
        [string]$TestName,
        [object]$Response,
        [scriptblock]$Check
    )

    try {
        $result = & $Check $Response
        if ($result) {
            $script:results += @{ Test = $TestName; Pass = $true; Detail = "" }
            Write-Pass "$TestName"
            return $true
        } else {
            $script:results += @{ Test = $TestName; Pass = $false; Detail = "Check returned false" }
            Write-Fail "$TestName - Check failed"
            return $false
        }
    } catch {
        $script:results += @{ Test = $TestName; Pass = $false; Detail = $_.ToString() }
        Write-Fail "$TestName - Exception: $($_.Exception.Message)"
        return $false
    }
}

# ========== 主測試流程 ==========

try {
    Write-Step "SketchUp MCP Core 6 Tools Test"
    Write-Info "Host: ${McpHost}:${Port}"
    Write-Info "DXF:  $DxfPath"
    Write-Info "PDF:  $PdfPath"

    # 檢查檔案
    if (-not (Test-Path $DxfPath)) { throw "DXF not found: $DxfPath" }
    if (-not (Test-Path $PdfPath)) { throw "PDF not found: $PdfPath" }

    Connect-Mcp

    # ---- Test 1: tools/list ----
    Write-Step "Test 1: tools/list"
    $resp = Send-Request "tools/list" @{}
    Assert-Response "tools/list returns success" $resp {
        param($r) $null -ne $r.result -and $null -ne $r.result.tools -and $r.result.tools.Count -ge 6
    }
    Assert-Response "has import_cad" $resp {
        param($r) $r.result.tools | Where-Object { $_.name -eq "import_cad" }
    }
    Assert-Response "has import_pdf" $resp {
        param($r) $r.result.tools | Where-Object { $_.name -eq "import_pdf" }
    }
    Assert-Response "has take_screenshot" $resp {
        param($r) $r.result.tools | Where-Object { $_.name -eq "take_screenshot" }
    }
    Assert-Response "has transform_component" $resp {
        param($r) $r.result.tools | Where-Object { $_.name -eq "transform_component" }
    }
    Assert-Response "has get_selection" $resp {
        param($r) $r.result.tools | Where-Object { $_.name -eq "get_selection" }
    }
    Assert-Response "has eval_ruby" $resp {
        param($r) $r.result.tools | Where-Object { $_.name -eq "eval_ruby" }
    }
    Write-Info "Total tools: $($resp.result.tools.Count)"

    # ---- Test 2: import_cad ----
    Write-Step "Test 2: import_cad (DXF)"
    $cadParams = @{
        file_path        = $DxfPath
        layer_filter     = @("A-*", "S-*")
        exclude_layers   = @("DEFPOINTS", "VPORT", "0", "HATCH")
        unit             = "mm"          # 預設 mm，避免 25.4x 單位錯誤
        scale_factor     = 1.0
        merge_coplanar   = $true
        purge_unused     = $true
        target_layer     = "CAD-Import"
        as_group         = $true
        position         = @(0, 0, 0)
        text_as_3d_text  = $true
        hatch_as_faces   = $true
        blocks_as_components = $true
        component_naming = "block_name"
    }
    $resp = Send-Request "tools/call" @{
        name = "import_cad"
        arguments = $cadParams
    }

    $cadSuccess = Assert-Response "import_cad returns success" $resp {
        param($r) $r.result -and $r.result.success -eq $true
    }
    if ($cadSuccess) {
        $script:importedEntityId = $resp.result.resourceId
        Write-Info "Imported entity ID: $script:importedEntityId"
        Assert-Response "import_cad has structuredContent" $resp {
            param($r) $null -ne $r.result.structuredContent
        }
    }

    # ---- Test 3: import_pdf (預期失敗/導向) ----
    Write-Step "Test 3: import_pdf (PDF → DXF 轉換)"
    $pdfParams = @{
        file_path      = $PdfPath
        scale          = 100
        lock           = $true
        target_layer   = "REF-PDF"
        unit           = "mm"
        scale_factor   = 1.0
        merge_coplanar = $true
        purge_unused   = $true
    }
    $resp = Send-Request "tools/call" @{
        name = "import_pdf"
        arguments = $pdfParams
    }

    # PDF 沒有轉換工具時應該回錯誤 (error code -32603 或 success=false)
    $pdfFailed = $resp.error -or ($resp.result -and $resp.result.success -eq $false)
    Assert-Response "import_pdf gives guidance error (no converter)" $resp {
        param($r) $r.error -or (-not $r.result.success)
    }
    if ($pdfFailed) {
        $msg = if ($resp.error) { $resp.error.message } else { $resp.result.error }
        Write-Info "Expected error: $msg"
        Assert-Response "error mentions DXF/plot/guidance" $resp {
            param($r) $msg -match "DXF|PLOT|plot|pdf2cad|qpdf|AutoCAD|指導|導向|轉換"
        }
    }

    # ---- Test 4: transform_component ----
    if ($script:importedEntityId) {
        Write-Step "Test 4: transform_component"
        $resp = Send-Request "tools/call" @{
            name = "transform_component"
            arguments = @{
                id       = $script:importedEntityId
                position = @(100, 200, 0)
                scale    = @(1.0, 1.0, 1.0)
                relative = $true
            }
        }
        Assert-Response "transform_component success" $resp {
            param($r) $r.result -and $r.result.success -eq $true
        }
    } else {
        Write-Warn "Skipping transform_component (no entity ID from import_cad)"
        $script:results += @{ Test = "transform_component"; Pass = $false; Detail = "Skipped - no entity ID" }
    }

    # ---- Test 5: take_screenshot ----
    Write-Step "Test 5: take_screenshot"
    $resp = Send-Request "tools/call" @{
        name = "take_screenshot"
        arguments = @{
            style     = "shaded_with_textures"
            width     = 1280
            height    = 720
            format    = "png"
            transparent = $false
        }
    }

    $screenshotOk = Assert-Response "take_screenshot success" $resp {
        param($r) $r.result -and $r.result.success -eq $true
    }
    if ($screenshotOk) {
        Assert-Response "returns image content (base64)" $resp {
            param($r) $r.result.content | Where-Object { $_.type -eq "image" -and $_.data }
        }
        Assert-Response "image has mimeType" $resp {
            param($r) $img = $r.result.content | Where-Object { $_.type -eq "image" }; $img.mimeType -in @("image/png", "image/jpeg")
        }
        Assert-Response "has structuredContent (path, dims)" $resp {
            param($r) $r.result.structuredContent -and $r.result.structuredContent.path
        }
        # 簡單驗證 base64 長度
        $img = $resp.result.content | Where-Object { $_.type -eq "image" }
        if ($img.data.Length -gt 1000) {
            Write-Pass "Image base64 length: $($img.data.Length) chars (looks valid)"
        } else {
            Write-Warn "Image base64 suspiciously short: $($img.data.Length)"
        }
    }

    # 等待一下讓視圖穩定
    Start-Sleep -Milliseconds $ScreenshotWaitMs

    # ---- Test 6: get_selection ----
    Write-Step "Test 6: get_selection"
    $resp = Send-Request "tools/call" @{
        name = "get_selection"
        arguments = @{}
    }
    Assert-Response "get_selection success" $resp {
        param($r) $r.result -and $r.result.success -eq $true
    }
    if ($resp.result) {
        Write-Info "Selection count: $($resp.result.entities.Count)"
    }

    # ---- Test 7: eval_ruby ----
    Write-Step "Test 7: eval_ruby (safe code)"
    $resp = Send-Request "tools/call" @{
        name = "eval_ruby"
        arguments = @{
            code = "model = Sketchup.active_model; model.entities.grep(Sketchup::Group).count"
        }
    }
    Assert-Response "eval_ruby success" $resp {
        param($r) $r.result -and $r.result.success -eq $true -and $r.result.result
    }
    if ($resp.result) {
        Write-Info "Group count: $($resp.result.result)"
    }

    # 測試危險代碼被擋
    Write-Step "Test 7b: eval_ruby (dangerous code blocked)"
    $resp = Send-Request "tools/call" @{
        name = "eval_ruby"
        arguments = @{
            code = "File.delete('C:/test.txt')"
        }
    }
    Assert-Response "dangerous code rejected" $resp {
        param($r) $r.error -or ($r.result -and $r.result.success -eq $false)
    }

} catch {
    Write-Fail "Fatal error: $($_.Exception.Message)"
    $script:results += @{ Test = "FATAL"; Pass = $false; Detail = $_.ToString() }
} finally {
    Disconnect-Mcp
}

# ========== 總結報表 ==========
Write-Step "測試總結"
$passCount = ($script:results | Where-Object { $_.Pass }).Count
$failCount = ($script:results | Where-Object { -not $_.Pass }).Count
$totalCount = $script:results.Count

$script:results | ForEach-Object {
    $status = if ($_.Pass) { "PASS" } else { "FAIL" }
    $color = if ($_.Pass) { "Green" } else { "Red" }
    Write-Host "  [$status] $($_.Test)" -ForegroundColor $color
    if ($_.Detail) { Write-Host "        $($_.Detail)" -ForegroundColor Gray }
}

$finalColor = "Green"
if ($failCount -gt 0) { $finalColor = "Red" }
Write-Host "`n=== $passCount / $totalCount passed ===" -ForegroundColor $finalColor

if ($failCount -gt 0) {
    exit 1
}