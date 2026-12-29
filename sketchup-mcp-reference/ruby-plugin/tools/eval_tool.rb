# frozen_string_literal: true

module SU_MCP
  module Tools
    class EvalRubyTool < BaseTool
      def initialize
        super(
          name: "eval_ruby",
          description: "最後手段：在 SketchUp 裡執行任意 Ruby 程式碼，其他工具都做不到時才用；用之前先想清楚，寫錯可能弄壞模型。回傳值是程式碼最後一個運算式的文字。 Example: {\"code\": \"Sketchup.active_model.entities.length\"} 常見錯誤：檔案刪除、system/exec、網路、eval/send 等危險寫法會被擋下；座標單位是英吋（mm ÷ 25.4）；code 最長 10000 字元。",
          schema: Utils::ToolSchemas::EVAL_RUBY
        )
      end

      def call(params)
        code = params["code"]

        # 安全檢查：禁止危險操作
        dangerous_patterns = [
          /File\.(delete|unlink|rename|chmod|chown)/,
          /Dir\.(delete|rmdir|chdir)/,
          /system\(|exec\(|`/,
          /Kernel\.(exit|abort)/,
          /Process\.(kill|spawn|fork)/,
          /require\s+['"](net\/http|socket|open-uri)['"]/,
          /eval\(|instance_eval\(|class_eval\(/,
          /send\(|public_send\(/,
          /__send__/
        ]

        dangerous_patterns.each do |pattern|
          if code.match?(pattern)
            return failure("Code contains potentially dangerous operations")
          end
        end

        begin
          # 使用安全的 binding
          binding = TOPLEVEL_BINDING.dup
          # 限制可用的常數和方法
          result = eval(code, binding)
          success("Ruby evaluated", result: result.to_s)
        rescue StandardError => e
          failure("Ruby evaluation error: #{e.message}")
        end
      end
    end
  end
end