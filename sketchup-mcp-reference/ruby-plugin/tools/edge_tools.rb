# frozen_string_literal: true

module SU_MCP
  module Tools
    class ChamferEdgesTool < BaseTool
      def initialize
        super(
          name: "chamfer_edges",
          description: "把一個物件的邊做 45° 倒角（切掉尖角，拓樸重建，平面實體的凹凸角都可以）。distance 是倒角距離（單位 mm，v2.3.0 起直接傳 mm）。 Example: {\"id\": \"123\", \"distance\": 10} 常見錯誤：distance 必須大於 0，而且不能比物件本身還大，太大重建會失敗；不傳 edges 就是全部的邊都倒角。",
          schema: Utils::ToolSchemas::CHAMFER_EDGES
        )
      end

      def call(params)
        entity_id = params["id"]
        # 邊界換算：distance 是 mm，轉英吋再進 API
        distance = mm_in(params["distance"])
        edge_indices = params["edges"]
        delete_original = params["delete_original"] || false

        entity = entity_finder.find_group_or_component(entity_id)
        unless entity
          return failure("Entity not found: #{entity_id}")
        end

        result_id = nil

        with_operation("Chamfer Edges") do
          result_id = refine_entity(entity, :chamfer, distance, edge_indices)

          if delete_original && result_id
            entity.erase! if entity.valid?
          end
        end

        if result_id
          success("Chamfer completed", id: result_id)
        else
          failure("Chamfer produced no result (check edge selection / distance; " \
                  "edges with >2 faces, holes, or curved geometry are skipped)")
        end
      end

      private

      def refine_entity(entity, mode, distance, edge_indices)
        src_entities = entity.is_a?(Sketchup::Group) ? entity.entities : entity.definition.entities
        all_edges = src_entities.grep(Sketchup::Edge)

        edges = if edge_indices && edge_indices.is_a?(Array) && !edge_indices.empty?
                  all_edges.select.with_index { |_, i| edge_indices.include?(i) }
                else
                  all_edges
                end

        return nil if edges.empty?

        # 複製實體為工作對象（保留原件供 delete_original 或 abort）
        work = entity.copy
        work.transform!(entity.transformation)
        work_entities = work.is_a?(Sketchup::Group) ? work.entities : work.definition.entities

        # 複製後 edge 索引對應關係：依原 edge 順序映射到 work 中的 edge
        work_edges = work_entities.grep(Sketchup::Edge)
        target_edges = if edge_indices && edge_indices.is_a?(Array) && !edge_indices.empty?
                         edge_indices.filter_map { |i| work_edges[i] }.compact
                       else
                         work_edges
                       end

        # 失敗時可整體回滾：把拓樸重建包在自己的操作裡
        model.start_operation("#{mode == :chamfer ? 'Chamfer' : 'Fillet'} rebuild", true)
        refiner = Utils::EdgeRefiner.new(work_entities, @logger, centroid: work.bounds.center)
        refined, failed = refiner.refine(target_edges, mode: mode, distance: distance)

        if refined == 0
          model.abort_operation
          return nil
        end
        model.commit_operation

        @logger.info("EdgeRefiner: #{refined} refined, #{failed} skipped/failed")
        work.entityID
      rescue StandardError => e
        begin
          model.abort_operation
        rescue StandardError
          nil
        end
        @logger.error("refine_entity error: #{e.message}")
        nil
      end
    end

    class FilletEdgesTool < BaseTool
      def initialize
        super(
          name: "fillet_edges",
          description: "把一個物件的邊做圓角（拓樸重建，精確相切，平面實體的凹凸角都可以）。radius 是圓角半徑（單位 mm，v2.3.0 起直接傳 mm），segments 是圓弧段數（越大越圓滑，3 到 64）。 Example: {\"id\": \"123\", \"radius\": 10, \"segments\": 12} 常見錯誤：radius 必須大於 0 且不能比物件還大；不傳 edges 就是全部的邊都做圓角。",
          schema: Utils::ToolSchemas::FILLET_EDGES
        )
      end

      def call(params)
        entity_id = params["id"]
        # 邊界換算：radius 是 mm，轉英吋再進 API
        radius = mm_in(params["radius"])
        segments = params["segments"] || 8
        edge_indices = params["edges"]
        delete_original = params["delete_original"] || false

        entity = entity_finder.find_group_or_component(entity_id)
        unless entity
          return failure("Entity not found: #{entity_id}")
        end

        result_id = nil

        with_operation("Fillet Edges") do
          result_id = refine_entity(entity, :fillet, radius, edge_indices, segments)

          if delete_original && result_id
            entity.erase! if entity.valid?
          end
        end

        if result_id
          success("Fillet completed", id: result_id)
        else
          failure("Fillet produced no result (check edge selection / radius; " \
                  "edges with >2 faces, holes, or curved geometry are skipped)")
        end
      end

      private

      def refine_entity(entity, mode, radius, edge_indices, segments)
        src_entities = entity.is_a?(Sketchup::Group) ? entity.entities : entity.definition.entities
        all_edges = src_entities.grep(Sketchup::Edge)

        edges = if edge_indices && edge_indices.is_a?(Array) && !edge_indices.empty?
                  all_edges.select.with_index { |_, i| edge_indices.include?(i) }
                else
                  all_edges
                end

        return nil if edges.empty?

        work = entity.copy
        work.transform!(entity.transformation)
        work_entities = work.is_a?(Sketchup::Group) ? work.entities : work.definition.entities

        work_edges = work_entities.grep(Sketchup::Edge)
        target_edges = if edge_indices && edge_indices.is_a?(Array) && !edge_indices.empty?
                         edge_indices.filter_map { |i| work_edges[i] }.compact
                       else
                         work_edges
                       end

        model.start_operation('Fillet rebuild', true)
        refiner = Utils::EdgeRefiner.new(work_entities, @logger, centroid: work.bounds.center)
        refined, failed = refiner.refine(target_edges, mode: mode, distance: radius, segments: segments)

        if refined == 0
          model.abort_operation
          return nil
        end
        model.commit_operation

        @logger.info("EdgeRefiner: #{refined} refined, #{failed} skipped/failed")
        work.entityID
      rescue StandardError => e
        begin
          model.abort_operation
        rescue StandardError
          nil
        end
        @logger.error("refine_entity error: #{e.message}")
        nil
      end
    end
  end
end