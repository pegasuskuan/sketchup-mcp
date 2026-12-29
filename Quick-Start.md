# SketchUp MCP v2.3.0 新手包：快速上手指南

## 📦 目標
一鍵安裝、5 分鐘內完成 SketchUp MCP（mm 單位）的安裝與驗證。

## 📋 前置條件
- Windows 11 / SketchUp 2024+ （發現支援 SketchUp 2027）
- 已安裝 Node.js（>= 18，建議 LTS；bridge 需要，腳本會自動檢查）
- 允許 PowerShell 執行腳本

## 🔧 步驟 1：解壓與安裝

### 1.1 下載檔案
```powershell
# 把下面檔案放同一資料夾
- sketchup-mcp-v230-beginner.zip
- install.ps1（本檔案）
```

### 1.2 執行安裝腳本
```powershell
# 在資料夾內開 PowerShell
cd 資料夾路徑
.\install.ps1
```

**腳本動作**：
1. 解壓 `sketchup-mcp-v230-beginner.zip` → `sketchup-mcp-reference/`
2. 偵測 SketchUp 版本與 Plugins 目錄
3. 複製 `ruby-plugin/` 到 SketchUp Plugins（備份舊版為 `su_mcp_backup_*`）
4. 檢查 Node.js 就緪
5. 產生 `claude-desktop-config.json`

### 1.3 手動完成（腳本無法自動完成）
```powershell
# 1. 重開 SketchUp
# 2. 到 Plugins -> MCP Server v2.0 -> Start Server
# 3. 把 claude-desktop-config.json 內容複製到 Claude Desktop：
#    Settings -> Developer -> Edit Configurations
```

## ✅ 驗證

### 1. 啟動 MCP Server
在 SketchUp 中：`Plugins → MCP Server v2.0 → Start Server`

### 2. 測試 MCP 功能
在 Claude / Cursor 輸入：
```
畫一個 1000mm 立方體
```

如果畫出 1000mm 的立方體，表示安裝成功！

## ⚠️ 常見問題

| 問題 | 解法 |
|------|------|
| install.ps1 執行錯誤 | 確認 PowerShell 允許執行腳本：`Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser` |
| 找不到 SketchUp Plugins 目錄 | 手動找：`AppData\Roaming\SketchUp\SketchUp 2027\SketchUp\Plugins` |
| Node.js 未安裝 | 下載：https://nodejs.org/（選擇 LTS 版本） |

## 📊 安裝成功指示

當腳本結束，你會看到類似這樣的訊息：

```
[OK]   SketchUp 版本:  SketchUp 2027
[OK]   插件目录:       (自動偵測的路徑)
[OK]   Ruby plugin copied
[OK]   Node.js 就绪
[OK]   Claude Desktop 设定已写入
```

## 📁 打包內容

| 檔案 | 說明 |
|------|------|
| install.ps1 | 一鍵安裝腳本 |
| Quick-Start-draft.md | 本指南 |
| claude-desktop-config.json | MCP 設定（安裝後由腳本自動填寫實際路徑） |
| sketchup-mcp-reference/ | 解壓後的程式碼本體 |
| SKILL.md | 給 Claude Code 的技能指南 |