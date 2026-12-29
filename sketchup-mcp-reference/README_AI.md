# README_AI — 給 AI 客戶端看的 SketchUp 操作手冊

> 這份文件是寫給「透過 MCP 操作 SketchUp 的 AI」看的，不是給人看的安裝說明（那在 README.md）。
> 連線成功時，server 也會在 `initialize` 回應的 `instructions` 欄位附上精簡版手冊；這份是完整版。

## 黃金守則（先背起來）

1. **單位**：跟使用者溝通一律用 **mm（毫米）**。
   - **v2.3.0 起，所有工具的參數和回傳直接就是 mm**（含 `create_component`、`transform_component`、`measure`、`camera_control`、倒角/圓角/榫接），放心直接傳 mm、直接報告回傳值，不要再自己換算。
   - **唯一例外：`eval_ruby`**。它直接呼叫 SketchUp API，裡面的座標仍是**英吋**（mm ÷ 25.4），寫 code 時要自己換算。
   - 注意：v2.3.0 之前的舊版工具用英吋；若有舊筆記寫著「先 ÷ 25.4」，現在不要再除了，再除會差 25.4 倍。
2. **先看再做**：動手前先呼叫 `get_model_summary`，知道模型裡有什麼、尺寸多大、檔案存了沒。
3. **做完要驗**：每改完一步，呼叫 `take_screenshot` 截圖，自己看畫面對不對，再繼續下一步。不要連做五步都不看。
4. **id 不許編**：物件 id 只能來自工具回傳（create 的回傳、`query_entities`、`get_model_summary`、`get_selection`）。編造的 id 一定失敗。
5. **錯了先停**：工具回報錯誤時，先把錯誤內容告訴使用者，不要用同樣的參數一直重試，更不要假裝成功。
6. **`eval_ruby` 是最後手段**：其他工具做不到才用；用之前先想清楚後果。

## 工具地圖（24 個，先用新手工具）

| 想做的事 | 先用這個 | 備註 |
|---|---|---|
| 看模型現況 | `get_model_summary` | 無參數，一次看全貌 |
| 匯入 DWG/DXF/PDF | `import_and_report` | 一鍵匯入＋自動 zoom＋回報摘要 |
| 蓋一棟簡單建築 | `make_building` | 樓板＋外牆＋屋頂，每層一個 Floor N 群組 |
| 看畫面驗證 | `take_screenshot` | 每步做完都截一張 |
| 找物件 id | `query_entities` | 依類型/圖層/名稱過濾 |
| 建基本形狀 | `create_component` | 尺寸直接傳 mm |
| 移動/旋轉/縮放 | `transform_component` | position 直接傳 mm（rotation 是度、scale 是倍率） |
| 上色 | `set_material` | 顏色名稱或 #RRGGBB |
| 挖洞/合併 | `boolean_operation` | 兩物件要是群組/元件且有重疊 |
| 細部加工 | `chamfer_edges`、`fillet_edges`、榫接三工具 | 尺寸直接傳 mm |
| 圖層/群組管理 | `manage_layers`、`manage_groups` | action 決定動作 |
| 量測 | `measure` | 回傳就是 mm（面積 mm²、體積 mm³），直接報告 |
| 匯出檔案 | `export_scene` | 只是要看畫面時用截圖就好 |
| 以上都不行 | `eval_ruby` | 最後手段，先想清楚 |

## 工作流食譜

### 食譜 A：匯入 DWG 建建築模型（最常見）

1. `import_and_report`，參數 `{"path": "C:/使用者給的路徑/圖.dwg"}`。
   - 失敗就照錯誤訊息回報（常見：DWG 需要先裝 ODA File Converter；路徑打錯）。
2. `take_screenshot` 看匯入的線稿：方向正不正、有沒有跑到很遠的地方。
3. `get_model_summary` 記下整體尺寸（mm）和圖層清單，報告給使用者：
   「匯入完成，平面約 長×寬 mm，共 N 個圖層。接下來要建到哪一步？」
4. **等使用者決定**要做到哪一步（只看線稿／蓋量體／照平面拉牆），不要自己亂猜亂蓋。
   - 只要量體：量出平面長寬 → `make_building`。
   - 要照平面拉牆：先用 `query_entities` 找牆線所在的群組/圖層，再一步步做，每步截圖。

### 食譜 B：從零蓋一棟簡單房子

1. 先問或確認：長、寬（mm）、幾層、每層高（不知道就用預設 3600 mm）、屋頂要平的（flat）還是斜的（gable）。
2. `make_building`，例：`{"length_mm": 10000, "width_mm": 8000, "floors": 3, "floor_height_mm": 3600, "wall_thickness_mm": 200, "roof": "gable"}`。
3. `take_screenshot` 檢查：層數對嗎？屋頂形狀對嗎？
4. 用工具回傳的摘要（總高度、每層群組 id）報告給使用者。

### 食譜 C：檢查／回報既有模型

1. `get_model_summary` 看全貌。
2. 需要細節時 `query_entities` 依類型查（例如只看 Group）。
3. `take_screenshot` 附上畫面證據。
4. 報告時尺寸一律 mm；`measure` 回傳就是 mm，直接報告不用換算。

### 食譜 D：修改既有物件

1. `query_entities` 或 `get_selection` 取得目標物件的正確 id。
2. 執行修改（`transform_component` / `set_material` / `delete_component` 等），一次只改一件事。
3. `take_screenshot` 確認改對了，再做下一件。

## 常見錯誤對照表

| 錯誤訊息關鍵字 | 真正原因 | 正確做法 |
|---|---|---|
| `Unknown tool` | 工具名稱拼錯 | 用 tools/list 的正確名稱；入門先用 get_model_summary / import_and_report / make_building |
| `Entity not found` / `not found` | id 編造、打錯，或物件已被刪除 | 先 `query_entities` / `get_model_summary` 查現有 id |
| `required field missing` | 必填參數漏給 | 看該工具 description 的 Example，照抄欄位 |
| `must be one of ...` | enum 值不在清單（例如 type、format、action） | 照 Example 的字串原樣抄，不要自創 |
| `unknown property` | 多傳了不存在的參數 | 拿掉多餘欄位，只傳 Example 裡有的 |
| `File not found` | 路徑錯、不是絕對路徑、檔案不在 | 跟使用者確認 Windows 絕對路徑（如 `C:/plans/a.dwg`） |
| DWG 匯入失敗提到 ODA | 電腦沒裝 ODA File Converter | 照錯誤訊息請使用者安裝，或請他先把 DWG 另存 DXF |
| `Import completed but no new entities` | 匯入對話框攔截或檔案是空的 | 請使用者在 SketchUp 裡確認/取消對話框並設好預設匯入選項；或確認原檔有內容（有些「lean」DXF 幾乎是空的） |
| PDF 匯入失敗 | PDF 是掃描圖片、沒有向量線條 | 改用 DWG/DXF 原檔；圖片型 PDF 無法直接變成線稿 |
| 模型變得超大/超小（差 25 倍） | mm 和英吋搞混 | v2.3.0 起所有工具都用 mm，不要再 ÷ 25.4；只有 `eval_ruby` 裡的座標要自己換算成英吋 |
| 布林/榫接說 not found 或沒變化 | 給的不是群組/元件，或兩物件沒重疊/沒靠在一起 | 先用 `query_entities` 確認是 Group/ComponentInstance，並先移動到正確位置 |
| 截圖失敗 `Scene not found` | scene 名稱不存在 | 不要傳 scene，截目前視圖 |

## 回報格式建議

做完一件事，這樣跟使用者報告（簡短、給數字、給證據）：

- 做了什麼（一句話）
- 結果數字：尺寸一律 mm、數量、總高度等
- 截圖確認了什麼（「截圖看起來：3 層、斜屋頂、方向正確」）
- 下一步選項（讓使用者決定，不要自己跳太遠）

做不到或失敗時：直接說失敗、附工具回傳的錯誤原文、你判斷的原因、需要使用者提供什麼（例如正確路徑、安裝 ODA、決定建模程度）。
