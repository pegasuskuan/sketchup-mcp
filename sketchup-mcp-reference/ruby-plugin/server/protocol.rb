# frozen_string_literal: true

module SU_MCP
  module Server
    class ProtocolHandler
      attr_reader :router, :logger

      SUPPORTED_PROTOCOL_VERSIONS = %w[2024-11-05 2025-03-26 2025-06-18].freeze
      DEFAULT_PROTOCOL_VERSION = "2024-11-05"

      def initialize(router)
        @router = router
        @logger = Utils::Logger.new("MCP::Protocol")
      end

      # 處理 JSON-RPC 請求
      def handle_request(request)
        # Notification (無 id) → 靜默返回 nil，不發送回應
        if request["method"] && request["id"].nil?
          @logger.debug("Notification: #{request['method']} (no response)")
          return nil
        end

        # 相容舊版 command 格式
        if request["command"]
          request = convert_legacy_request(request)
        end

        method = request["method"]
        @logger.debug("Handling method: #{method}")

        case method
        when "initialize"
          handle_initialize(request)
        when "notifications/initialized"
          nil  # 客戶端初始化完成通知，不需回應
        when "ping"
          handle_ping(request)
        when "tools/list"
          handle_tools_list(request)
        when "tools/call"
          handle_tool_call(request)
        when "resources/list"
          handle_resources_list(request)
        when "prompts/list"
          handle_prompts_list(request)
        else
          error_response(request, -32601, "Method not found: #{method}")
        end
      rescue StandardError => e
        @logger.error("Protocol error: #{e.message}")
        error_response(request, -32603, e.message)
      end

      private

      def convert_legacy_request(request)
        {
          "jsonrpc" => request["jsonrpc"] || "2.0",
          "method" => "tools/call",
          "params" => {
            "name" => request["command"],
            "arguments" => request["parameters"]
          },
          "id" => request["id"]
        }
      end

      def handle_initialize(request)
        client_version = request.dig("params", "protocolVersion")

        # 版本協商：若不支援客戶端版本，回傳最近似的支援版本
        protocol_version = if client_version && SUPPORTED_PROTOCOL_VERSIONS.include?(client_version)
                             client_version
                           else
                             DEFAULT_PROTOCOL_VERSION
                           end

        if client_version && !SUPPORTED_PROTOCOL_VERSIONS.include?(client_version)
          @logger.warn("Client requested unsupported protocol version #{client_version}, responding with #{protocol_version}")
        end

        {
          jsonrpc: "2.0",
          result: {
            protocolVersion: protocol_version,
            capabilities: {
              tools: { listChanged: false }
            },
            serverInfo: { name: "sketchup-mcp", version: "2.3.0" },
            instructions: ai_instructions
          },
          id: request["id"]
        }
      end

      # 給 AI 客戶端的操作手冊（MCP 標準 instructions 欄位，連線時自動附上）
      def ai_instructions
        <<~TEXT.strip
          你正在操作 SketchUp（3D 建模軟體），這是給你的操作手冊，請照著做：
          1. 單位（v2.3.0 起改版，重要）：所有工具的參數和回傳一律用 mm（毫米），跟使用者溝通也一律 mm，不要再自己換算英吋。唯一例外是 eval_ruby：它直接呼叫 SketchUp API，裡面的座標仍是英吋（mm ÷ 25.4），用之前要記得換算。注意：v2.3.0 之前的舊版工具用的是英吋，如果你有舊筆記或舊對話寫著「傳入前先 ÷ 25.4」，現在不要再除了 — 再除會差 25.4 倍，模型會變得超小。
          2. 開始動手前，先呼叫 get_model_summary 看懂目前模型有什麼，不要憑空猜。
          3. 每改完一步，呼叫 take_screenshot 截圖自我檢查，確認畫面跟預期一樣才繼續下一步。
          4. 匯入 DWG/DXF/PDF 用 import_and_report（一鍵匯入＋回報），蓋簡單建築用 make_building（一鍵完成），不要自己拼低階工具。
          5. 物件的 id 用 query_entities 或 get_model_summary 查，不要編造 id。
          6. eval_ruby 是最後手段：只有其他工具都做不到時才用，而且用之前先想清楚，錯了很難復原。
          7. 工具回報錯誤時，先停下來，把錯誤內容原樣告訴使用者，不要用同樣的參數一直重試，也不要假裝成功。
          8. 做不到的事情要老實說，不要捏造結果。
        TEXT
      end

      def handle_ping(request)
        {
          jsonrpc: "2.0",
          result: {},
          id: request["id"]
        }
      end

      def handle_tools_list(request)
        {
          jsonrpc: "2.0",
          result: { tools: @router.tool_definitions },
          id: request["id"]
        }
      end

      def handle_tool_call(request)
        tool_name = request.dig("params", "name")
        args = request.dig("params", "arguments") || {}

        @logger.debug("Calling tool: #{tool_name}")

        result = @router.call_tool(tool_name, args)

        if result[:success]
          content = [{ type: "text", text: result[:result] || "Success" }]

          # 圖片內容（screenshot 工具回傳）→ MCP image content，讓 AI client 直接檢視
          if result[:image_base64]
            content << {
              type: "image",
              data: result[:image_base64],
              mimeType: result[:image_mime] || "image/png"
            }
          end

          # 附加結構化資料 (path, dimensions, entity count 等；不含已放入 content 的 base64)
          extra = result.reject { |k, _| %i[success result image_base64 image_mime].include?(k) }
          extra = nil if extra.empty?

          response = {
            jsonrpc: "2.0",
            result: {
              content: content,
              isError: false,
              success: true,
              resourceId: result[:id]
            },
            id: request["id"]
          }

          # 結構化資料放進 structuredContent (MCP 2025-03-26+ 支援) 與 text 備註
          unless extra.nil?
            response[:result][:structuredContent] = extra
          end

          response
        else
          # 友善錯誤：不用冷冰冰的 JSON-RPC error，改回 isError 的工具結果，
          # 內容講清楚「錯什麼、可能原因、正確範例」，讓較弱的 AI 也能自我修正或正確回報。
          {
            jsonrpc: "2.0",
            result: {
              content: [{ type: "text", text: friendly_error_text(tool_name, result) }],
              isError: true,
              success: false
            },
            id: request["id"]
          }
        end
      end

      # 把工具失敗包成三段式友善訊息：錯誤是什麼／可能原因／正確範例
      def friendly_error_text(tool_name, result)
        message = result[:error] || "Operation failed"

        lines = []
        lines << "❌ 工具 #{tool_name} 執行失敗，這一步沒有做成。"
        lines << "錯誤是什麼：#{message}"
        lines << "可能原因：#{guess_error_cause(message)}"

        example = @router.example_for(tool_name)
        if example
          lines << "正確範例：#{tool_name} 的參數照這樣傳就對了 → #{example}"
        end

        lines << "下一步：先停下來，把「錯誤是什麼」原樣回報給使用者；不要用同樣的參數一直重試。如果是 id 找不到，先呼叫 get_model_summary 或 query_entities 查正確的 id。"
        lines.join("\n")
      end

      # 依錯誤訊息的關鍵字猜最可能的原因（猜不到就給通用建議）
      def guess_error_cause(message)
        case message
        when /not found|Not found|找不到/i
          "id 或名稱打錯，或該物件／圖層／檔案已經不存在。先用 query_entities 或 get_model_summary 查目前模型裡實際有哪些東西，不要用猜的 id。"
        when /required|missing|must be|unknown property|enum|one of/i
          "參數缺漏、型別錯誤，或值不在允許清單裡。對照下面的正確範例，逐個欄位檢查：名字有沒有拼錯、數字有沒有加引號、必填欄位有沒有漏。"
        when /File not found|檔案/i
          "檔案路徑不對或檔案不存在。path 要用 Windows 絕對路徑（例如 C:/plans/floor.dwg），並確認檔案真的在那個位置。"
        when /Unsupported|not supported/i
          "用了不支援的格式或類型。對照正確範例裡列出的可選值，換成清單裡的值再試。"
        else
          "參數或模型目前狀態不符合這個工具的預期。先呼叫 get_model_summary 看模型現況，再對照正確範例檢查參數。"
        end
      end

      def handle_resources_list(request)
        model = Sketchup.active_model
        resources = []

        if model
          resources = model.entities.map do |entity|
            { id: entity.entityID, type: entity.typename.downcase, name: entity.name }
          end
        end

        {
          jsonrpc: "2.0",
          result: { resources: resources, success: true },
          id: request["id"]
        }
      end

      def handle_prompts_list(request)
        {
          jsonrpc: "2.0",
          result: { prompts: [], success: true },
          id: request["id"]
        }
      end

      def error_response(request, code, message)
        {
          jsonrpc: request["jsonrpc"] || "2.0",
          error: { code: code, message: message },
          id: request["id"]
        }
      end
    end
  end
end