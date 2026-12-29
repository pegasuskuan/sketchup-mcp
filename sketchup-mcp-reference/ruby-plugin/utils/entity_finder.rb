# frozen_string_literal: true

module SU_MCP
  module Utils
    class EntityFinder
      def initialize(model = Sketchup.active_model)
        @model = model
        @cache = {}
        @cache_order = []
        @max_cache_size = Config::ENTITY_CACHE_SIZE
      end

      # 統一的實體查找方法
      # 接受：entityID (Integer)、字串形式的 ID、帶引號的字串
      # 回傳：Entity 或 nil
      def find(id)
        return nil unless id && @model

        entity_id = normalize_id(id)
        return nil unless entity_id

        # 嘗試快取
        cached = @cache[entity_id]
        return cached if cached&.valid?

        # 從模型查找
        entity = @model.find_entity_by_id(entity_id)
        cache_entity(entity_id, entity) if entity
        entity
      end

      # 批次查找
      def find_many(ids)
        ids.map { |id| find(id) }.compact
      end

      # 查找並驗證類型
      def find_with_type(id, *allowed_types)
        entity = find(id)
        return entity if entity && allowed_types.empty?
        return entity if entity && allowed_types.any? { |t| entity.is_a?(t) }
        nil
      end

      # 查找群組或元件實例（布林運算、榫接等需要）
      def find_group_or_component(id)
        find_with_type(id, Sketchup::Group, Sketchup::ComponentInstance)
      end

      # 根據名稱查找
      def find_by_name(name, type: nil)
        return nil unless name && @model
        @model.entities.each do |entity|
          next unless entity.name == name
          next if type && !entity.is_a?(type)
          return entity
        end
        nil
      end

      # 根據多個名稱批次查找
      def find_by_names(names, type: nil)
        names.map { |name| find_by_name(name, type: type) }.compact
      end

      # 查找所有符合條件的實體
      def find_all(type: nil, layer: nil, material: nil, name_pattern: nil)
        return [] unless @model
        results = []
        @model.entities.each do |entity|
          next if type && !entity.is_a?(type)
          next if layer && entity.layer&.name != layer
          next if material && entity.respond_to?(:material) && entity.material&.name != material
          next if name_pattern && entity.name && !entity.name.include?(name_pattern)
          results << entity
        end
        results
      end

      # 清除快取
      def clear_cache
        @cache.clear
        @cache_order.clear
      end

      # 移除失效實體
      def prune_cache
        @cache.delete_if { |_, e| !e.valid? }
      end

      # 統計快取資訊
      def cache_stats
        {
          size: @cache.size,
          max_size: @max_cache_size,
          valid_count: @cache.values.count(&:valid?),
          invalid_count: @cache.values.count { |e| !e.valid? }
        }
      end

      private

      def normalize_id(id)
        case id
        when Integer
          id
        when String
          # 移除引號、空白
          cleaned = id.gsub(/^["']|["']$/, '').strip
          return nil if cleaned.empty?
          cleaned.to_i
        else
          id.to_s.gsub(/^["']|["']$/, '').strip.to_i
        end
      rescue
        nil
      end

      def cache_entity(entity_id, entity)
        @cache[entity_id] = entity
        @cache_order << entity_id

        # LRU 淘汰
        if @cache_order.size > @max_cache_size
          oldest = @cache_order.shift
          @cache.delete(oldest)
        end
      end
    end
  end
end