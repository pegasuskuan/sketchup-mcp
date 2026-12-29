# frozen_string_literal: true

module SU_MCP
  module Tools
    class BooleanOperationTool < BaseTool
      def initialize
        super(
          name: "boolean_operation",
          description: "對兩個實心群組/元件做布林運算：union 合併成一個、difference 用 tool 從 target 挖掉重疊部分、intersection 只留交集，結果是新物件並回傳新 id。 Example: {\"operation\": \"difference\", \"target_id\": \"123\", \"tool_id\": \"456\", \"delete_originals\": false} 常見錯誤：target_id 和 tool_id 必須是群組或元件（Face/Edge 不行），而且兩個物件要先重疊在一起，沒重疊做 difference 不會有任何變化。",
          schema: Utils::ToolSchemas::BOOLEAN_OPERATION
        )
      end

      def call(params)
        operation_type = params["operation"]
        target_id = params["target_id"]
        tool_id = params["tool_id"]
        delete_originals = params["delete_originals"] || false

        target = entity_finder.find_group_or_component(target_id)
        tool = entity_finder.find_group_or_component(tool_id)

        unless target && tool
          missing = []
          missing << "target (#{target_id})" unless target
          missing << "tool (#{tool_id})" unless tool
          return failure("Entity not found: #{missing.join(', ')}")
        end

        result_group = nil

        with_operation("Boolean #{operation_type}") do
          result_group = perform_boolean(operation_type, target, tool)

          if delete_originals
            target.erase! if target.valid?
            tool.erase! if tool.valid?
          end
        end

        success("Boolean #{operation_type} completed", id: result_group&.entityID)
      end

      private

      def perform_boolean(operation_type, target, tool)
        result_group = entities.add_group

        target_copy = target.copy
        tool_copy = tool.copy

        target_copy.transform!(target.transformation)
        tool_copy.transform!(tool.transformation)

        target_entities = target_copy.is_a?(Sketchup::Group) ? target_copy.entities : target_copy.definition.entities
        tool_entities = tool_copy.is_a?(Sketchup::Group) ? tool_copy.entities : tool_copy.definition.entities

        case operation_type
        when "union"
          target_entities.each { |e| e.copy(result_group.entities) }
          tool_entities.each { |e| e.copy(result_group.entities) }
          target_copy.erase!
          tool_copy.erase!
          # outer_shell 回傳結果實體；若失敗保留原 group
          begin
            shell = result_group.entities.outer_shell
            result_group = shell if shell
          rescue StandardError => e
            @logger.warn("outer_shell failed, keeping raw union: #{e.message}")
          end

        when "difference"
          target_entities.each { |e| e.copy(result_group.entities) }
          temp_tool_group = entities.add_group
          tool_entities.each { |e| e.copy(temp_tool_group.entities) }
          result_group.entities.subtract(temp_tool_group.entities)
          target_copy.erase!
          tool_copy.erase!
          temp_tool_group.erase!

        when "intersection"
          temp_target_group = entities.add_group
          temp_tool_group = entities.add_group
          target_entities.each { |e| e.copy(temp_target_group.entities) }
          tool_entities.each { |e| e.copy(temp_tool_group.entities) }
          result_group.entities.intersect_with(temp_target_group.entities, temp_tool_group.entities)
          target_copy.erase!
          tool_copy.erase!
          temp_target_group.erase!
          temp_tool_group.erase!
        end

        result_group
      end
    end
  end
end