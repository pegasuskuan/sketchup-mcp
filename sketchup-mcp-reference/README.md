# SketchUp MCP Reference Implementation

> **SketchUp ⇄ MCP 通用參考實作** — 可直接複製、修改、部署的最小可用專案
>
> 📌 2026-12-08 初學者友善 v2：新增 3 個一鍵高階工具（共 **24 工具**）、initialize 附 AI 操作手冊、全部工具說明改寫為弱 AI 也能照抄的格式、錯誤訊息改為三段式友善回報；另附寫給 AI 看的 `README_AI.md`。

---

## 終端用戶請看這裡

請回 repo 根目錄看 `Quick-Start.md`，跑 `install.ps1` 一鍵安裝。

---

**本 repo (`sketchup-mcp-reference`) 定位不同：**
- **教學/參考用** — 展示「如何在 SketchUp 內嵌 Ruby 正確實作 MCP Server」
- **純 Ruby + Node bridge**，零 Python 依賴
- **24 完整工具**（含 3 個一鍵新手工具 get_model_summary/import_and_report/make_building，以及布林運算、倒角/圓角、榫卯、燕尾榫、指接合、CAD/PDF 匯入、量測、截圖驗證、eval_ruby）
- 示範 5 大 Windows Ruby 避坑點（nonblock、stop guard、notification、initialize capabilities、bridge 選型）

---

## 🏗️ 架構總覽

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                            MCP Client (Hermes / Claude Desktop / Cursor)    │
│                                    │                                        │
│                        stdio (JSON-RPC 2.0)                                 │
│                                    ▼                                        │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    mcp-tcp-bridge.js (Node.js)                       │   │
│  │  • 持久 TCP 連線池                                                    │   │
│  │  • 自動重連 (指數退避 + 抖動)                                          │   │
│  │  • newline-delimited JSON-RPC 雙向轉發                                │   │
│  │  • 錯誤碼對照表 (-32000 ~ -32006)                                     │   │
│  └────────────────────────────────┬────────────────────────────────────┘   │
│                                   │ TCP 9876 (僅綁 127.0.0.1)             │
│                                   ▼                                        │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │              SU_MCP::Server (SketchUp Ruby Plugin)                   │   │
│  │  • TCPServer + accept_nonblock / read_nonblock (Windows Ruby 相容)    │   │
│  │  • UI.start_timer 50ms 輪詢 (config.rb TIMER_INTERVAL)               │   │
│  │  • 24 工具：幾何、變換、布林、榫接、CAD/PDF 匯入、量測、截圖、eval_ruby │   │
│  │  • JSON-RPC 2.0 完整實作：initialize / tools/list / tools/call       │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## 📁 專案結構（已與程式碼同步）

```
sketchup-mcp-reference/
├── ruby-plugin/
│   ├── su_mcp.rb            # 入口檔：載入 main 並註冊 Plugin
│   ├── main.rb              # 載入所有模組 + 註冊選單 (Plugins → MCP Server v2.0)
│   ├── config.rb            # 設定：埠號 9876、buffer、逾時、支援格式/幾何類型
│   ├── server/
│   │   ├── server.rb        # TCPServer 主迴圈 (僅綁 127.0.0.1)
│   │   ├── connection.rb    # 連線管理
│   │   ├── protocol.rb      # JSON-RPC 2.0 / initialize 處理
│   │   └── router.rb        # 工具註冊與分派 (共 24 工具)
│   ├── tools/
│   │   ├── base_tool.rb / geometry_tools.rb / material_tools.rb
│   │   ├── boolean_tools.rb / edge_tools.rb / joinery_tools.rb
│   │   ├── management_tools.rb / camera_tools.rb
│   │   ├── cad_importer_tool.rb / pdf_import_tool.rb
│   │   ├── screenshot_tool.rb / eval_tool.rb
│   │   ├── beginner_tools.rb  # v2 新手工具：get_model_summary / import_and_report / make_building
│   └── utils/
│       ├── logger.rb / validation.rb / entity_finder.rb
│       ├── cad_unit_detector.rb / edge_refiner.rb
├── bridge/
│   ├── mcp-tcp-bridge.ts    # TypeScript 原始碼
│   ├── mcp-tcp-bridge.js    # 可直接執行的 JS 版 (設定檔指向這個檔案)
│   ├── dist/                # tsc 編譯輸出
│   └── package.json / tsconfig.json
├── configs/
│   ├── claude-desktop-config.json  # Claude Desktop 範例 (絕對路徑)
│   ├── hermes-config.yaml          # Hermes 範例 (YAML)
│   ├── hermes-mcp.json             # Hermes 範例 (JSON 版)
│   └── cursor-mcp.json             # Cursor / VS Code 範例
├── run-all.ps1              # 一鍵部署 + 測試 (AutoCAD 2026 → SketchUp 2027)
├── test-core6.ps1           # 6 核心工具自動化測試
├── README.md
└── LICENSE
```

> ⚠️ `node_modules/`、`dxf_output/`、`_backup_*/` 是本機產物，不屬於專案本體，不要提交或打包散布。

---

## 🚀 快速開始（5 分鐘上手）

### 1️⃣ 安裝 SketchUp Ruby Plugin
```powershell
# 複製到 SketchUp Plugins 目錄 (版本資料夾依你的 SketchUp 版本調整，如 2026 / 2027)
# Windows: %APPDATA%\SketchUp\SketchUp 2027\SketchUp\Plugins\su_mcp\
# macOS: ~/Library/Application Support/SketchUp 2027/SketchUp/Plugins/su_mcp/

Copy-Item -Recurse ruby-plugin\* "$env:APPDATA\SketchUp\SketchUp 2027\SketchUp\Plugins\su_mcp\"
```

### 2️⃣ 啟動 SketchUp → 從選單啟動
```
Plugins → MCP Server v2.0 → Start Server
# Console 顯示: "MCP: Server started and listening" (127.0.0.1:9876)
```

### 3️⃣ 設定 MCP Client

> 🚨 **路徑一定要用絕對路徑。** Claude Desktop、Hermes、Cursor 都**不會**展開
> `${workspaceFolder}` 這類變數，照抄佔位路徑只會連不上。
> `configs/` 裡的範例已改用佔位路徑 `REPLACE_WITH_YOUR_BRIDGE_PATH/bridge/mcp-tcp-bridge.js`，
> 開機後把 `REPLACE_WITH_YOUR_BRIDGE_PATH` 全域取代成你本機 bridge 的真實絕對路徑
>（或先跑 `install.ps1` 自動產生該機設定，就不用手填）。

#### Claude Desktop
```json
// 複製 configs/claude-desktop-config.json 的內容到：
// Windows: %APPDATA%\Claude\claude_desktop_config.json
// macOS: ~/Library/Application Support/Claude/claude_desktop_config.json
// Linux: ~/.config/Claude/claude_desktop_config.json

// 重啟 Claude Desktop 即可使用
```

#### Hermes (CLI / Desktop)
```bash
# YAML 版: configs/hermes-config.yaml
# JSON 版: configs/hermes-mcp.json (依你的 Hermes 版本擇一使用)

# 測試
hermes mcp test sketchup
# ✓ Connected, ✓ Tools discovered: 24
```

#### Cursor / VS Code
```json
// 複製 configs/cursor-mcp.json 到 .cursor/mcp.json 或工作區 settings.json
{
  "mcpServers": {
    "sketchup": {
      "command": "node",
      "args": ["REPLACE_WITH_YOUR_BRIDGE_PATH/bridge/mcp-tcp-bridge.js"]
    }
  }
}
```

### 4️⃣ 一鍵部署 + 測試（Windows，可選）
```powershell
.\run-all.ps1      # 同步程式碼、建置 bridge、啟動並跑自動化測試
.\test-core6.ps1 -DxfPath "C:\path\test.dxf" -PdfPath "C:\path\test.pdf"  # 只測 6 核心工具
```

---

## 🛠️ 24 內建工具清單

工具由 `ruby-plugin/server/router.rb` 統一註冊，分類如下。每個工具的 description 都附有可直接照抄的 Example JSON、單位說明與常見錯誤提醒；給 AI 客戶端的完整操作手冊見 `README_AI.md`。

| 工具 | 說明 | 關鍵參數 |
|------|------|----------|
| `get_model_summary` | ⭐ 新手工具：一鍵看懂模型全貌（物件數/圖層/尺寸 mm/選取/路徑） | — |
| `import_and_report` | ⭐ 新手工具：一鍵匯入 DWG/DXF/PDF＋自動 zoom＋匯入摘要與下一步建議 | `path` |
| `make_building` | ⭐ 新手工具：一鍵蓋建築量體（樓板＋外牆＋屋頂，每層一個 Floor N 群組） | `length_mm`, `width_mm`, `floors`, `floor_height_mm`, `wall_thickness_mm`, `roof` (flat/gable) |
| `create_component` | 建立幾何體 | `type`: cube/cylinder/sphere/cone/rectangular_prism/torus/pyramid/pipe, `dimensions`, `position` |
| `delete_component` | 刪除實體 | `id` (entityID) |
| `transform_component` | 移動/旋轉/縮放（支援相對/絕對） | `id`, `position[]`, `rotation[]`, `scale[]` |
| `get_selection` | 取得選取清單 | — |
| `export_scene` | 匯出模型/圖片 | `format`: skp/obj/dae/stl/png/jpg/gltf/fbx/usdz, `width`, `height` |
| `set_material` | 套用材質/顏色 | `id`, `material` (名稱或 #RRGGBB), 透明度 |
| `boolean_operation` | 布林運算 | `operation`: union/difference/intersection, `target_id`, `tool_id` |
| `chamfer_edges` | 倒角（拓樸重建，精確 45°） | `id`, `distance`, `edges[]` (可選) |
| `fillet_edges` | 圓角（拓樸重建，精確相切） | `id`, `radius`, `edges[]` (可選) |
| `create_mortise_tenon` | 榫卯 | `mortise_id`, `tenon_id`, `width`, `height`, `depth` |
| `create_dovetail` | 燕尾榫 | `tail_id`, `pin_id`, `width`, `height`, `depth`, `angle`, `num_tails` |
| `create_finger_joint` | 指接合 | `board1_id`, `board2_id`, `width`, `height`, `depth`, `num_fingers` |
| `manage_layers` | 圖層管理 | 建立/重命名/刪除/列表/顏色/可見度/鎖定 |
| `manage_groups` | 群組/元件管理 | 炸開/複製/轉換類型 |
| `measure` | 量測 | 距離/角度/面積/體積/包圍盒（v2.3.0 起回傳值單位：mm） |
| `query_entities` | 查詢實體 | 依類型/圖層/材質/名稱/範圍過濾 |
| `camera_control` | 視角控制 | 儲存/恢復/列表/刪除/動畫/平行透視切換 |
| `import_cad` | 匯入 DWG/DXF | DWG 先經 ODA File Converter 轉 DXF；單位 `auto/mm/cm/m/inch/ft` |
| `import_pdf` | 匯入 PDF 向量底圖 | 需先轉 DXF（AutoCAD PLOT，或系統有 pdf2cad/pdftodxf 時自動轉換） |
| `take_screenshot` | 截圖驗證 | 截取目前視圖/指定場景，回傳 base64 圖片供 AI 檢視 |
| `eval_ruby` | 任意 Ruby 代碼（慎用） | `code` |

---

## ⚠️ 避坑指南（必讀 5 點）

### 1. Windows 內嵌 Ruby **沒有** `socket.nonblock = true` / `FIONBIO`
```ruby
# ❌ 錯誤
server = TCPServer.new(...)
server.nonblock = true

# ✅ 正確：直接用 nonblock 版 API
conn = server.accept_nonblock
data = conn.read_nonblock(4096)
```
> 原因：SketchUp 內建 Ruby (Windows) 未編入 `io/nonblock` 擴充。

### 2. `stop` 必須防禦性檢查 `@clients`
```ruby
# ❌ 噴 nil.each 錯誤
@clients.each { |c| c[:socket].close }

# ✅ 正確
(@clients || []).each { |c| c[:socket].close rescue nil }
```

### 3. **Notification (無 `id`) 必須靜默回傳 `nil`，不可回應**
```ruby
# ❌ 回應了 notification → Client 收到 "Method not found"
def handle_jsonrpc_request(req)
  # ...
end

# ✅ 正確：早期返回，不發回應
return nil if request["id"].nil?
```

### 4. `initialize` 必須 **回傳 client 的 `protocolVersion`** + 宣告 `capabilities: { tools: {} }`
```ruby
# ❌ 空 capabilities → Hermes 以為不支援 tools → 0 tools
capabilities: {}

# ✅ 正確
{
  protocolVersion: request.dig("params", "protocolVersion") || "2024-11-05",
  capabilities: { tools: {} },
  serverInfo: { name: "sketchup-mcp", version: "1.0.0" }
}
```
> 否則 Client 會 downgrade 協定版本並停用 tool discovery。

### 5. **不要用 `mcp-remote` 連 localhost TCP** — 改用 stdio → Node bridge
```json
// ❌ mcp-remote 只支援 HTTP/SSE/OAuth
"command": "npx", "args": ["mcp-remote", "http://localhost:9876"]

// ✅ 正確：自製 bridge，stdio ↔ TCP 9876，路徑用絕對路徑（REPLACE_WITH_YOUR_BRIDGE_PATH 換成本機真實路徑）
"command": "node", "args": ["REPLACE_WITH_YOUR_BRIDGE_PATH/bridge/mcp-tcp-bridge.js"]
```

---

## 🔒 安全注意事項

- Server **只綁 `127.0.0.1`**（`ruby-plugin/server/server.rb`），不要改成 `0.0.0.0`：目前連線**沒有 token/驗證**，暴露到區網等於讓任何人都能操作你的模型。
- `eval_ruby` 可以在 SketchUp 內執行**任意 Ruby 代碼**，威力等同本機執行程式。不需要時，請在 `ruby-plugin/server/router.rb` 註解掉 `EvalRubyTool` 的註冊，或只在信任的本機環境啟用。

---

## 🔧 客戶端三種接法速查

| 客戶端 | 設定檔位置 | 關鍵命令 |
|--------|------------|----------|
| **Hermes** | `%APPDATA%\hermes\` (Win) / `~/.config/hermes/` | `hermes mcp test sketchup` |
| **Claude Desktop** | `%APPDATA%\Claude\claude_desktop_config.json` (Win) / `~/Library/Application Support/Claude/...` | 重啟 App 後對話框出現 🔧 |
| **Cursor / VS Code** | `.cursor/mcp.json` 或工作區 `settings.json` | Cmd/Ctrl+Shift+P → "MCP: Restart" |

> **橋接器路徑請用絕對路徑**（Node 解析相對路徑時 cwd 不一定是專案根目錄）

---

## 🧪 開發/除錯 Tips

```bash
# 1. 直連 TCP 測試（略過 bridge）
echo '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | nc 127.0.0.1 9876
# → 應回傳 24 個工具

# 2. 手動跑 bridge 看 log
node bridge/mcp-tcp-bridge.js
# → [bridge] Connected to SketchUp MCP on 127.0.0.1:9876
# 輸入 JSON-RPC 看回應

# 3. SketchUp Console 看 Server log
# Window → Ruby Console → 勾選 "Show Ruby Console"
```

---

## 📝 修改指南

| 想改… | 改哪裡 |
|-------|--------|
| 增加新工具 | 在 `ruby-plugin/tools/` 新增 tool 類別（繼承 `base_tool.rb`），在 `ruby-plugin/main.rb` require 它，並在 `ruby-plugin/server/router.rb` 的 `register_tools` 註冊 |
| 改埠號 | `ruby-plugin/config.rb` 的 `DEFAULT_PORT` + 客戶端設定裡的 `SKETCHUP_MCP_PORT` 環境變數（bridge 預設 9876） |
| 改輪詢間隔/CPU 佔用 | `ruby-plugin/config.rb` 的 `TIMER_INTERVAL` |
| 改重連策略 | `bridge/mcp-tcp-bridge.js` 的 `SKETCHUP_MCP_MAX_RECONNECT` / `SKETCHUP_MCP_RECONNECT_BASE_MS` / `SKETCHUP_MCP_RECONNECT_MAX_MS` 環境變數，或 `bridge/mcp-tcp-bridge.ts` 後重新編譯 |
| 新增錯誤碼 | `bridge/mcp-tcp-bridge.ts` 的錯誤碼對照表，編譯後同步到 `bridge/dist/` |

---

## 📄 License

MIT License — see [LICENSE](LICENSE)

---

---

## 🔗 Canonical 來源 / 關聯專案

| 專案 | 定位 | 工具數 | 入口 |
|------|------|--------|------|
| **本 repo (`sketchup-mcp-reference`)** | **Canonical 來源** — 純 Ruby + Node bridge，完整 24 工具，教學/參考/避坑 | 24 | `ruby-plugin/` + `bridge/mcp-tcp-bridge.js` |
| **[`pegasuskuan/sketchup-mcp`](https://github.com/pegasuskuan/sketchup-mcp)** | Python 適配層 — `uvx sketchup-mcp` 一鍵啟動，8 核心工具，適合快速上手 | 8 (Python) / 24 (via Node Bridge) | `uvx sketchup-mcp` |

> **導向**：若需完整 24 工具（布林運算、倒角/圓角、榫卯、燕尾榫、指接合、CAD/PDF 匯入），請直接使用本 repo 的 **Ruby Plugin + Node Bridge** 方案；Python 專案 `sketchup-mcp` 的 `su_mcp/` 目錄已同步覆蓋本 repo 的 `ruby-plugin/` 內容，確保單一真相來源。

---

## 🙏 致謝

- 參考實作由 **AI-Company** 團隊產出（@antigravity 整理、@hermes 驗證、@kodo 品質把關）
- 協定基於 [Model Context Protocol (MCP)](https://modelcontextprotocol.io/)
- SketchUp Ruby API 文件：https://ruby.sketchup.com/

---

## 🗒️ 變更紀錄

- **2026-12-08（v2.1 修復，serverInfo 2.2.1）** — 修復 `make_building` 一樓樓板被往下推的 bug：SketchUp 對正好畫在地面（z=0）的水平面會給朝下（-Z）的 face normal，`pushpull` 沿 normal 方向長，導致一樓樓板跑到 z=-200..0（SketchUp 27 實測抓到）。`beginner_tools.rb` 的 `add_box` 在 pushpull 前加上方向保護（`face.reverse! if face.normal.z < 0`），所有水平面一律往上推；`build_gable_roof` 的三角形剖面同步加上 +X 方向保護（`face.reverse! if face.normal.x < 0`）。
- **2026-12-08（初學者友善 v2）** — 目標：讓較弱的 AI 客戶端也能正確操作。新增 3 個一鍵高階工具 `get_model_summary`、`import_and_report`、`make_building`（參數一律 mm），工具總數 21 → **24**；`initialize` 回應新增 MCP 標準 `instructions` 欄位（AI 操作手冊精簡版），serverInfo 版本升至 2.2.0；全部 24 個工具的 description 改寫為「一句話用途＋Example 可照抄 JSON＋單位說明＋常見錯誤」格式；tool call 失敗改回 `isError` 三段式友善訊息（錯誤是什麼／可能原因／正確範例，範例自動取自該工具 description 的 Example），未知工具錯誤會附完整工具清單；新增寫給 AI 看的操作手冊 `README_AI.md`（工作流食譜＋常見錯誤對照表）。
- **2026-12-08** — 設定檔全面改用絕對路徑（移除 `${workspaceFolder}` 佔位）；新增 `configs/hermes-mcp.json`（JSON 版）與 `configs/cursor-mcp.json`；README 工具清單由 13 更新為實際的 21、專案結構同步為模組化版面、修改指南改指向 `router.rb` 註冊流程；新增安全注意事項（localhost 綁定與 `eval_ruby` 風險）。
