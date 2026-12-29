---
name: sketchup-mcp-beginner
description: "Set up and verify the SketchUp MCP beginner pack v2.3.0 (mm units) on Windows: one-key install.ps1, SketchUp plugin copy, and Claude/Cursor MCP config. Use when a user wants to install the SketchUp MCP server or confirm it works end-to-end. Not for whole-building or BIM modeling, or AI scene/image recognition; transaction_manager.rb and source_image.rb are descoped to a future version."
---

# SketchUp MCP Beginner Pack v2.3.0 - Claude Code Skill

> **目標**：讓一個陌生的使用者在 5 分鐘內完成 SketchUp MCP（mm 單位）的安裝與驗證。

## 📦 目錄說明

| 檔案 | 位置 | 說明 |
|------|------|------|
| `install.ps1` | 根目錄 | 一鍵安裝腳本（唯一官方安裝入口） |
| `SKILL.md` | 根目錄 | 本文件：給 Claude Code / AI 的使用指南 |
| `claude-desktop-config.json` | 根目錄 | MCP 設定檔（內含占位 `REPLACE_WITH_YOUR_BRIDGE_PATH`） |
| `sketchup-mcp-reference/` | 根目錄 | 解壓後的參考檔案 |
| `sketchup-mcp-reference/configs/` | 內部 | 供手動設置的範例配置（Claude Desktop / Hermes / Cursor） |
| `sketchup-mcp-reference/ruby-plugin/` | 內部 | Ruby 外掛本體 |
| `sketchup-mcp-reference/bridge/` | 內部 | Node.js TCP↔_stdio 橋接器 |

---

## 🔧 安裝步驟（交給 Claude Code 執行）

### 步驟 1：解壓與安裝

```powershell
# 把下面檔案放同一資料夾
- sketchup-mcp-v230-beginner.zip （從 Gumroad 下載）
- install.ps1
```

執行：
```powershell
cd (檔案所在目錄)
.\install.ps1
```

腳本會自動：
1. 解壓 `sketchup-mcp-v230-beginner.zip` → `sketchup-mcp-reference/`
2. 偵測 SketchUp 版本與 Plugins 目錄
3. 複製 `ruby-plugin/` 到 SketchUp Plugins（備份舊版為 `su_mcp_backup_*`）
4. 檢查 Node.js 就緪
5. 產生 `claude-desktop-config.json`（填寫真實桌機路徑）

> **重要**：如果在 ProgramData 或系統目錄安裝，PowerShell 會要求「系統管理員身分」才能寫入。

### 步驟 2：手動完成（腳本無法自動完成）

```powershell
# 1. 重開 SketchUp
# 2. 到 Plugins -> MCP Server v2.0 -> Start Server
# 3. 把 claude-desktop-config.json 內容複裸到 Claude Desktop：
#    Settings -> Developer -> Edit Configurations
# 4. 重新啟動 Claude Desktop
```

### 步驟 3：驗證

在 Claude / Cursor 輸入：
```
畫一個 1000mm 的立方體
```

如果畫出 1000mm 的立方體，表示安裝成功！

---

## 🧭 24 個工具概覽

### 🔰 入門工具（新手首選）

| 工具 | 用途 | 範例 |
|------|------|------|
| `get_model_summary` | 查模型概況：物件數量、尺寸、檔案路徑 | `{}` |
| `import_and_report` | 匯入 DWG/DXF/PDF + 自動 zoom + 回傳摘要 | `{"path": "C:/plans/floor.dwg"}` |
| `make_building` | 一鍵蓋出簡單建築量體 | `{"length_mm": 10000, "width_mm": 8000, "floors": 3}` |
| `take_screenshot` | 截圖檢查結果 | `{}` |

### 🎯 進階工具

| 類別 | 工具 | 用途 |
|------|------|------|
| 匯入 | `import_cad` | 高階 DWG/DXF 匯入（可指定單位） |
| 匯入 | `import_pdf` | 向量 PDF 匯入（需先轉 DXF 或 PDF 向量） |
| 幾何 | `create_component` | 手動創建 Group/Component |
| 幾何 | `transform_component` | 移動、旋轉、縮放 |
| 幾何 | `boolean_operation` | 布爲運算：union / subtract / intersect |
| 幾何 | `chamfer_edges` / `fillet_edges` | 倒角 / 圓角 |
| 木工 | `create_mortise_tenon`、`create_dovetail`、`create_finger_joint` | 傳統木工接合 |
| 材質 | `set_material` | 設定材質 |
| 相機 | `camera_control` | 檢視角度、鏡頭切換 |
| 量測 | `measure`、`query_entities` | 距離、面積、清單查詢 |
| 管理 | `manage_layers`、`manage_groups` | 圖層、群組管理 |
| 導出 | `export_scene` | 匯出 SVG / PNG |
| 風格 | `camera_control` | 相機視角控制 |
| 安全 | `eval_ruby` | 最後手段：執行任意 Ruby 程式碼 |

> **eval_ruby 安全警告**：該工具能在 SketchUp 內執行任意 Ruby 代碼，威力等同本機執行程式。  
> - **務必檢查 code**：檔案刪除、system/exec、網路請求會被擋下  
> - **座標單位是英吋**（輸入/輸出均為 inch，內部 mm ÷ 25.4）  
> - **最長 10000 字元**，請提前想清楚

---

## 📏 單位慣例（v2.3.0 始）

- **所有輸出**：mm（毫米） ✅
- **所有輸入參數**：`_mm`、`_cm`、`_m` 後綴，或使用 `length_mm`、`width_mm` 等欄位
- **內部 API**：英吋 → Ruby 插件自動轉換
- **eval_ruby 返回值**：英吣

> **提醒**：v2.3.0 與舊版英吋模式不同！使用者要畫 1000mm 的立方體，指令是 `"length_mm": 1000`，不是舊版的 inch。

---

## 🛡️ 風險與注意事項

### 1. Server 綁定本機（localhost-only）

```ruby
# ruby-plugin/server/server.rb
TCPServer.new('127.0.0.1', 9876)
```

- **不建議** 改成 `0.0.0.0`：目前連線**沒有 token/驗證**，暴露網路等於讓任何人操作模型
- 這也是「不推 GitHub 改動」的原因：GitHub fork 只是程式碼，無法保護 IP 與授權

### 2. `eval_ruby` 危險

- 執行任意 Ruby，等同本機執行腳本
- 建議僅在信任電腦、需要自訂腳本時使用
- 如不確定需求，先用 `import_and_report`、`make_building` 等「低階」工具

### 3. 匯入檔案路徑

- `import_cad`、`import_pdf`、`import_and_report` 的 `file_path` 必須是 **Windows 絕對路徑**
- 用 `/` 或 `\\` 都可以：`{"file_path": "C:/plans/floor.dwg"}` 或 `{"file_path": "C:\\plans\\floor.dwg"}`
- 若使用相對路徑，由 Node.js bridge 轉成絕對路徑後傳給 SketchUp Ruby

### 4. Node.js 版本

- 需要 **Node.js >= 18**（建議 LTS v20/v24）
- 若找不到 Node.js：去 https://nodejs.org 安裝，或用下面的手動步驟

---

## 🆘 常見問題與解決方案

| 問題 | 解法 |
|------|------|
| install.ps1 執行錯誤 | `Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser` |
| 找不到 SketchUp Plugins 目錄 | `C:\Users\{使用者}\AppData\Roaming\SketchUp\SketchUp 2027\SketchUp\Plugins` |
| Node.js 未安裝 | 下載 https://nodejs.org（LTS 版） |
| Bridge 沒連上 SketchUp Server | 1. 確認在 SketchUp 啟動 Server 2. 檢查 Ruby Console：`[時間] MCP [INFO]: Server started` 3. 重新執行工具 |
| 座標不對（inch 版） | 請確認是 mm 模式，檢查 `ruby-plugin/config.rb` 中的 `UNIT = 'mm'` |
| 匯入失敗（DWG） | 1. 確認檔案存在 2. 若內建匯入失敗，安裝 ODA File Converter（https://www.opendesign.com/guestfiles/oda-file-converter） |

---

## 📊 測試驗證結果

**測試時間**：2026-12-23 09:28~09:32  
**環境**：Windows 11, SketchUp 2027, Node v26.13.0

```
[OK]   SketchUp 版本:  SketchUp 2027
[OK]   插件目录:       (自動偵測的路徑)
[WARN] 已有 su_mcp，先備份為 su_mcp_backup_TIMESTAMP
[OK]   复制 server
[OK]   复制 tools
[OK]   复制 utils
[OK]   复制 config.rb
[OK]   复制 main.rb
[OK]   复制 su_mcp.rb
[OK]   Node v26.13.0 已就绪
[OK]   Claude Desktop 设定已写入
```

---

## 🔗 相關連結

- 競品調查：`output/artifacts/sketchup-autocad-mcp-survey-2026-12-13.md`
- 原始仓库：https://github.com/pegasuskuan/sketchup-mcp（MIT 授權）
- Gumroad：https://gumroad.com/l/sketchup-mcp-v230

---

**版本**：v2.3.0（mm 單位）  
**授權**：MIT（保留版權聲明：`License` 檔案）  
**作者**：珂露 (AI-Company) 2026