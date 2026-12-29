# frozen_string_literal: true

module SU_MCP
  module Server
    class Router
      attr_reader :tools

      def initialize
        @tools = {}
        @logger = Utils::Logger.new("MCP::Router")
        register_tools
      end

      def register_tools
        # 幾何工具
        register_tool(Tools::CreateComponentTool.new)
        register_tool(Tools::DeleteComponentTool.new)
        register_tool(Tools::TransformComponentTool.new)
        register_tool(Tools::GetSelectionTool.new)
        register_tool(Tools::ExportSceneTool.new)

        # 材質工具
        register_tool(Tools::SetMaterialTool.new)

        # 布林運算
        register_tool(Tools::BooleanOperationTool.new)

        # 邊緣處理
        register_tool(Tools::ChamferEdgesTool.new)
        register_tool(Tools::FilletEdgesTool.new)

        # 榫接工具
        register_tool(Tools::CreateMortiseTenonTool.new)
        register_tool(Tools::CreateDovetailTool.new)
        register_tool(Tools::CreateFingerJointTool.new)

        # 管理工具
        register_tool(Tools::ManageLayersTool.new)
        register_tool(Tools::ManageGroupsTool.new)
        register_tool(Tools::MeasureTool.new)
        register_tool(Tools::QueryEntitiesTool.new)

        # 視角工具
        register_tool(Tools::CameraControlTool.new)

        # CAD/PDF 匯入工具
        register_tool(Tools::ImportPdfTool.new)
        register_tool(Tools::ImportCadTool.new)

        # 驗證工具
        register_tool(Tools::TakeScreenshotTool.new)

        # 初學者友善高階工具（v2 新增：一次完成一整件事，參數一律 mm）
        register_tool(Tools::GetModelSummaryTool.new)
        register_tool(Tools::ImportAndReportTool.new)
        register_tool(Tools::MakeBuildingTool.new)

        # 評估工具
        register_tool(Tools::EvalRubyTool.new)

        @logger.info("Registered #{@tools.size} tools")
      end

      def register_tool(tool)
        @tools[tool.name] = tool
        @logger.debug("Registered tool: #{tool.name}")
      end

      def call_tool(name, args)
        tool = @tools[name]
        unless tool
          return {
            success: false,
            error: "Unknown tool: #{name}（沒有這個工具）。可用的工具共 #{@tools.size} 個：#{tool_names.join(', ')}。最常用的入門工具：get_model_summary、import_and_report、make_building、take_screenshot。",
            code: -32601
          }
        end

        tool.execute(args)
      rescue StandardError => e
        # 最後防線：工具本身沒接住的例外也包成友善錯誤，不要讓原始 stack 嚇到 AI
        @logger.error("Router error calling #{name}: #{e.message}")
        { success: false, error: "工具 #{name} 發生未預期錯誤：#{e.message}", code: -32603 }
      end

      # 從工具 description 抽出 Example 的 JSON 範例（給友善錯誤訊息用）
      def example_for(name)
        tool = @tools[name]
        return nil unless tool

        match = tool.description.match(/Example:\s*(\{.*\})/m)
        match && match[1].strip
      end

      def tool_definitions
        @tools.values.map do |tool|
          {
            name: tool.name,
            description: tool.description,
            inputSchema: tool.schema
          }
        end
      end

      def tool_names
        @tools.keys
      end

      def tool_count
        @tools.size
      end
    end
  end
end