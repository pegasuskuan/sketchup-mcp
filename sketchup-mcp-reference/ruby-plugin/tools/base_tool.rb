# frozen_string_literal: true

module SU_MCP
  module Tools
    class BaseTool
      attr_reader :name, :description, :schema, :logger, :entity_finder

      def initialize(name:, description:, schema:)
        @name = name
        @description = description
        @schema = schema
        @logger = Utils::Logger.new("MCP::#{name}")
        @entity_finder = Utils::EntityFinder.new
      end

      # 子類別必須實作
      def call(params)
        raise NotImplementedError, "#{self.class}#call must be implemented"
      end

      # 執行前驗證
      def validate(params)
        validator = Utils::Validator.new(@schema)
        validator.validate(params)
      end

      # 安全執行：驗證 + 執行 + 錯誤處理
      def execute(params)
        start_time = Time.now

        # 參數驗證
        validation_result = validate(params)
        return validation_result unless validation_result == true

        # 執行工具邏輯
        result = call(params)

        duration = ((Time.now - start_time) * 1000).round(2)
        @logger.debug("#{@name} completed in #{duration}ms")

        result
      rescue Utils::ValidationError => e
        @logger.warn("#{@name} validation failed: #{e.message}")
        { success: false, error: e.message, code: e.code }
      rescue StandardError => e
        @logger.error("#{@name} error: #{e.message}\n#{e.backtrace.first(3).join("\n")}")
        { success: false, error: e.message, code: -32603 }
      end

      # ===== 單位換算（v2.3.0 起：所有工具在邊界一律用 mm）=====
      # SketchUp 內部單位是英吋。各工具只在 `call` 邊界用這組 helper 換算：
      # 輸入（呼叫端給的 mm）→ mm_in / mm_point_in 轉英吋再進 API；
      # 輸出（API 回的英吋）→ mm_out / mm_point_out / mm_area_out / mm_volume_out 轉回 mm。
      # 幾何 builder 內部不要再出現 25.4，避免重複換算或漏換算。
      MM_PER_INCH = 25.4

      # mm → 英吋（單一長度輸入）
      def mm_in(value)
        value.nil? ? nil : value.to_f / MM_PER_INCH
      end

      # mm → 英吋（三維座標/尺寸陣列輸入 [x, y, z]）
      def mm_point_in(point)
        point.nil? ? nil : point.map { |v| v.to_f / MM_PER_INCH }
      end

      # 英吋 → mm（單一長度輸出）
      def mm_out(value)
        value.nil? ? nil : value.to_f * MM_PER_INCH
      end

      # 英吋 → mm（三維座標陣列輸出 [x, y, z]，四捨五入到小數第 3 位）
      def mm_point_out(point)
        point.nil? ? nil : point.map { |v| (v.to_f * MM_PER_INCH).round(3) }
      end

      # 英吋² → mm²（面積輸出；用 25.4**2 推導，不要寫死 645.16）
      def mm_area_out(value)
        value.nil? ? nil : value.to_f * (MM_PER_INCH**2)
      end

      # 英吋³ → mm³（體積輸出；用 25.4**3 推導，不要寫死 16387）
      def mm_volume_out(value)
        value.nil? ? nil : value.to_f * (MM_PER_INCH**3)
      end

      # 統一回傳格式
      def success(result = "Success", id: nil, **extra)
        { success: true, result: result, id: id }.merge(extra)
      end

      def failure(message, code: -32603)
        { success: false, error: message, code: code }
      end

      # 取得活躍模型（每次呼叫都重新取得，避免模型切換後拿到舊參照）
      def model
        Sketchup.active_model
      end

      # 取得活躍實體集合
      def entities
        model&.active_entities
      end

      # 開始操作群組（支援 Undo）
      def start_operation(name, disable_ui: true)
        model.start_operation(name, true, disable_ui, false)
      end

      # 提交操作
      def commit_operation
        model.commit_operation
      end

      # 中止操作
      def abort_operation
        model.abort_operation
      end

      # 在操作區塊中執行（自動處理 commit/abort）
      def with_operation(name, disable_ui: true)
        start_operation(name, disable_ui: disable_ui)
        result = yield
        commit_operation
        result
      rescue => e
        abort_operation
        raise e
      end
    end
  end
end