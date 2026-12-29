# SketchUp MCP Beginner Pack v2.3.0

讓 AI agent（Claude Desktop / Cursor / Hermes）直接操作 SketchUp 的 MCP 套件，真 mm 單位、DWG 原生匯入，Windows 一鍵安裝。

## 安裝

1. 下載或 clone 這個 repo
2. 在 repo 根目錄跑 `.\install.ps1`（複製 Ruby 外掛、檢查 Node、產生客戶端設定）
3. 照 `Quick-Start.md` 完成設定，`SKILL.md` 是給 AI agent 看的操作說明

## 範圍

適合單件建模（家具、零件）與 DWG 底圖工作流。不做整棟建築模型、BIM 或 AI 圖像識別；`transaction_manager.rb` 與 `source_image.rb` 已排入未來版本。

## 授權

MIT License，見 `LICENSE`。Portions based on mhyrr/sketchup-mcp (MIT).