# frozen_string_literal: true

module SU_MCP
  module Tools
    class ManageLayersTool < BaseTool
      def initialize
        super(
          name: "manage_layers",
          description: "管理圖層（Tags）：建立、改名、刪除、列表、改顏色、顯示/隱藏、鎖定，用 action 決定做哪一件事。 Example: {\"action\": \"create\", \"name\": \"Walls\"} 其他 action 的參數：list 不用再給參數；rename 要給 name（舊名）＋ new_name（新名）；set_color 要給 name ＋ color（#RRGGBB）；set_visible 要給 name ＋ visible（true/false）；set_locked 要給 name ＋ locked（true/false）。 常見錯誤：Layer0 不能刪除；改名或刪除前，先用 action=list 確認圖層名稱拼法完全一樣。",
          schema: Utils::ToolSchemas::MANAGE_LAYERS
        )
      end

      def call(params)
        action = params["action"]
        name = params["name"]
        new_name = params["new_name"]
        color = params["color"]
        visible = params["visible"]
        locked = params["locked"]

        layers = model.layers

        case action
        when "create"
          unless name
            return failure("Layer name required for create action")
          end
          with_operation("Create Layer") do
            layer = layers.add(name)
            @result = success("Layer created", layer: layer_info(layer))
          end
          @result

        when "rename"
          unless name && new_name
            return failure("Current name and new_name required for rename action")
          end
          layer = layers[name]
          return failure("Layer not found: #{name}") unless layer
          with_operation("Rename Layer") do
            layer.name = new_name
            @result = success("Layer renamed", layer: layer_info(layer))
          end
          @result

        when "delete"
          unless name
            return failure("Layer name required for delete action")
          end
          layer = layers[name]
          return failure("Layer not found: #{name}") unless layer
          if layer == layers[0]  # Layer0 不能刪除
            return failure("Cannot delete Layer0")
          end
          with_operation("Delete Layer") do
            layers.remove(layer)
            @result = success("Layer deleted", name: name)
          end
          @result

        when "list"
          layer_list = layers.map { |l| layer_info(l) }
          success("Layers retrieved", layers: layer_list, count: layer_list.size)

        when "set_color"
          unless name && color
            return failure("Layer name and color required for set_color action")
          end
          layer = layers[name]
          return failure("Layer not found: #{name}") unless layer
          with_operation("Set Layer Color") do
            layer.color = parse_color(color)
            @result = success("Layer color set", layer: layer_info(layer))
          end
          @result

        when "set_visible"
          unless name && !visible.nil?
            return failure("Layer name and visible required for set_visible action")
          end
          layer = layers[name]
          return failure("Layer not found: #{name}") unless layer
          layer.visible = visible
          success("Layer visibility set", layer: layer_info(layer))

        when "set_locked"
          unless name && !locked.nil?
            return failure("Layer name and locked required for set_locked action")
          end
          layer = layers[name]
          return failure("Layer not found: #{name}") unless layer
          layer.locked = locked
          success("Layer lock set", layer: layer_info(layer))

        else
          failure("Unknown action: #{action}")
        end
      end

      private

      def layer_info(layer)
        {
          name: layer.name,
          color: layer.color ? "#%02x%02x%02x" % [layer.color.red, layer.color.green, layer.color.blue] : nil,
          visible: layer.visible?,
          locked: layer.respond_to?(:locked?) ? layer.locked? : false
        }
      end

      def parse_color(hex)
        hex = hex.gsub('#', '')
        r = hex[0..1].to_i(16)
        g = hex[2..3].to_i(16)
        b = hex[4..5].to_i(16)
        Sketchup::Color.new(r, g, b)
      end
    end

    class ManageGroupsTool < BaseTool
      def initialize
        super(
          name: "manage_groups",
          description: "管理群組/元件：explode 炸開、copy_to_group 複製成新群組、copy_to_component 複製成新元件、convert_to_group / convert_to_component 互轉類型。 Example: {\"action\": \"copy_to_group\", \"id\": \"123\", \"name\": \"Copy1\"} 常見錯誤：每個 action 都一定要給 id，而且 id 必須是群組或元件實例（Face/Edge 不行）；對已經是元件的物件做 convert_to_component 會失敗（它已經是了）。",
          schema: Utils::ToolSchemas::MANAGE_GROUPS
        )
      end

      def call(params)
        action = params["action"]
        id = params["id"]
        name = params["name"]
        definition_name = params["definition_name"]

        entity = entity_finder.find_group_or_component(id)
        return failure("Entity not found or not a group/component: #{id}") unless entity

        case action
        when "explode"
          with_operation("Explode Group") do
            entity.explode
            @result = success("Group exploded")
          end
          @result

        when "copy_to_group"
          with_operation("Copy to Group") do
            new_group = entities.add_group
            if entity.is_a?(Sketchup::Group)
              entity.entities.each { |e| e.copy(new_group.entities) }
            else
              entity.definition.entities.each { |e| e.copy(new_group.entities) }
            end
            new_group.transformation = entity.transformation
            new_group.name = name if name
            @result = success("Copied to new group", id: new_group.entityID)
          end
          @result

        when "copy_to_component"
          with_operation("Copy to Component") do
            def_name = definition_name || "#{entity.name.empty? ? 'Component' : entity.name} Copy"
            comp_def = model.definitions.add(def_name)
            if entity.is_a?(Sketchup::Group)
              entity.entities.each { |e| e.copy(comp_def.entities) }
            else
              entity.definition.entities.each { |e| e.copy(comp_def.entities) }
            end
            instance = entities.add_instance(comp_def, entity.transformation)
            instance.name = name if name && !name.empty?
            @result = success("Copied to new component", id: instance.entityID, definition: comp_def.name)
          end
          @result

        when "convert_to_group"
          if entity.is_a?(Sketchup::ComponentInstance)
            with_operation("Convert to Group") do
              new_group = entities.add_group
              entity.definition.entities.each { |e| e.copy(new_group.entities) }
              new_group.transformation = entity.transformation
              new_group.name = entity.name unless entity.name.empty?
              entity.erase!
              @result = success("Converted to group", id: new_group.entityID)
            end
            @result
          else
            failure("Entity is already a group")
          end

        when "convert_to_component"
          if entity.is_a?(Sketchup::Group)
            with_operation("Convert to Component") do
              def_name = definition_name || (entity.name.empty? ? "Component" : entity.name)
              comp_def = model.definitions.add(def_name)
              entity.entities.each { |e| e.copy(comp_def.entities) }
              instance = entities.add_instance(comp_def, entity.transformation)
              instance.name = entity.name unless entity.name.empty?
              entity.erase!
              @result = success("Converted to component", id: instance.entityID, definition: comp_def.name)
            end
            @result
          else
            failure("Entity is already a component instance")
          end

        else
          failure("Unknown action: #{action}")
        end
      end
    end

    class MeasureTool < BaseTool
      def initialize
        super(
          name: "measure",
          description: "量測距離、角度、面積、體積或包圍盒（bounds）。單位一律 mm（v2.3.0 起）：point1/point2 直接傳 mm 座標，回傳的 distance 是 mm、area 是 mm²、volume 是 mm³、bounds 的 min/max 是 mm，直接報告不用再換算；只有 angle 是角度（度）。 Example: {\"type\": \"bounds\", \"entity_ids\": [\"123\"]} 常見錯誤：distance 要給兩個點（point1＋point2，mm）或兩個物件的 entity_ids；area 和 volume 只對 Face 與實心群組/元件有意義，給 Edge 會量不到。",
          schema: Utils::ToolSchemas::MEASURE
        )
      end

      def call(params)
        type = params["type"]
        entity_ids = params["entity_ids"] || []
        # 邊界換算：point1 / point2 是 mm 座標，轉英吋再進 API
        point1 = mm_point_in(params["point1"])
        point2 = mm_point_in(params["point2"])

        found = entity_finder.find_many(entity_ids)

        case type
        when "distance"
          measure_distance(found, point1, point2)
        when "angle"
          measure_angle(found, point1, point2)
        when "area"
          measure_area(found)
        when "volume"
          measure_volume(found)
        when "bounds"
          measure_bounds(found)
        else
          failure("Unknown measure type: #{type}")
        end
      end

      private

      def measure_distance(found, point1, point2)
        if point1 && point2
          p1 = Geom::Point3d.new(*point1)
          p2 = Geom::Point3d.new(*point2)
          # 邊界換算：API 距離是英吋，回傳前轉 mm
          return success("Distance measured", distance: mm_out(p1.distance(p2)).round(3), unit: "mm")
        end

        if found.length >= 2
          c1 = found[0].bounds.center
          c2 = found[1].bounds.center
          return success("Distance measured", distance: mm_out(c1.distance(c2)).round(3), unit: "mm")
        end

        failure("Need two points (point1, point2) or two entities (entity_ids) for distance measurement")
      end

      def measure_angle(found, point1, point2)
        if found.length >= 3
          c1 = found[0].bounds.center
          c2 = found[1].bounds.center
          c3 = found[2].bounds.center
          v1 = c1 - c2
          v2 = c3 - c2
          angle = v1.angle_between(v2)
          return success("Angle measured", angle_degrees: angle * 180 / Math::PI)
        end

        if found.length >= 1 && point1 && point2
          center = found[0].bounds.center
          p1 = Geom::Point3d.new(*point1)
          p2 = Geom::Point3d.new(*point2)
          v1 = p1 - center
          v2 = p2 - center
          angle = v1.angle_between(v2)
          return success("Angle measured", angle_degrees: angle * 180 / Math::PI)
        end

        failure("Need three entities (entity_ids), or one entity + two points for angle measurement")
      end

      def each_face(entity)
        if entity.is_a?(Sketchup::Face)
          yield entity
        elsif entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
          inner = entity.is_a?(Sketchup::Group) ? entity.entities : entity.definition.entities
          inner.grep(Sketchup::Face).each { |f| yield f }
        end
      end

      def measure_area(found)
        total_area = 0.0
        face_count = 0

        found.each do |entity|
          each_face(entity) do |face|
            total_area += face.area
            face_count += 1
          end
        end

        # 邊界換算：API 面積是英吋²，回傳前轉 mm²（×25.4²）
        success("Area measured", area: mm_area_out(total_area).round(2), face_count: face_count, unit: "square mm")
      end

      def measure_volume(found)
        total_volume = 0.0
        solid_count = 0
        non_solid = 0

        found.each do |entity|
          next unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
          if entity.respond_to?(:manifold?) && entity.manifold?
            vol = entity.volume
            if vol > 0
              total_volume += vol
              solid_count += 1
            end
          else
            non_solid += 1
          end
        end

        # 邊界換算：API 體積是英吋³，回傳前轉 mm³（×25.4³）
        success("Volume measured", volume: mm_volume_out(total_volume).round(2), solid_count: solid_count,
                 non_solid_count: non_solid, unit: "cubic mm")
      end

      def measure_bounds(found)
        if found.empty?
          return failure("No entities to measure")
        end

        min = Geom::Point3d.new(
          found.map { |e| e.bounds.min.x }.min,
          found.map { |e| e.bounds.min.y }.min,
          found.map { |e| e.bounds.min.z }.min
        )
        max = Geom::Point3d.new(
          found.map { |e| e.bounds.max.x }.max,
          found.map { |e| e.bounds.max.y }.max,
          found.map { |e| e.bounds.max.z }.max
        )

        # 邊界換算：bounds 是英吋，回傳前轉 mm
        success("Bounds measured", min: mm_point_out(min.to_a), max: mm_point_out(max.to_a), unit: "mm")
      end
    end

    class QueryEntitiesTool < BaseTool
      def initialize
        super(
          name: "query_entities",
          description: "在模型裡找物件：可依類型、圖層、材質、名稱關鍵字、位置範圍過濾，回傳符合的物件 id 清單。位置範圍 bounds_min/bounds_max 和回傳的 bounds_mm、area_mm、length_mm 單位一律 mm（v2.3.0 起）。不知道任何物件 id 時，先用這個查，或用 get_model_summary 看全貌。 Example: {\"type\": \"Group\", \"limit\": 50} 常見錯誤：type 要用英文 typename（Face/Edge/Group/ComponentInstance/Image/Text）；limit 最大 1000；查不到東西時先放寬條件（拿掉 layer、material 過濾）再查一次，不要直接說模型裡沒有。",
          schema: Utils::ToolSchemas::QUERY_ENTITIES
        )
      end

      def call(params)
        type = params["type"]
        layer_name = params["layer"]
        material_name = params["material"]
        name_pattern = params["name_pattern"]
        # 邊界換算：bounds_min / bounds_max 是 mm，轉英吋再跟 API 的 bounds 比較
        bounds_min = mm_point_in(params["bounds_min"])
        bounds_max = mm_point_in(params["bounds_max"])
        limit = params["limit"] || 100

        all_entities = model.active_entities

        results = []

        all_entities.each do |entity|
          break if results.length >= limit

          next unless match_type?(entity, type)
          next unless match_layer?(entity, layer_name)
          next unless match_material?(entity, material_name)
          next unless match_name?(entity, name_pattern)
          next unless match_bounds?(entity, bounds_min, bounds_max)

          results << entity_info(entity)
        end

        success("Query completed", entities: results, count: results.length, unit: "mm")
      end

      private

      def match_type?(entity, type)
        return true unless type
        entity.typename == type
      end

      def match_layer?(entity, layer_name)
        return true unless layer_name
        entity.respond_to?(:layer) && entity.layer&.name == layer_name
      end

      def match_material?(entity, material_name)
        return true unless material_name
        return false unless entity.respond_to?(:material)
        entity.material&.name == material_name
      end

      def match_name?(entity, pattern)
        return true unless pattern
        !entity.name.empty? && entity.name.include?(pattern)
      end

      def match_bounds?(entity, bounds_min, bounds_max)
        return true unless bounds_min && bounds_max
        center = entity.bounds.center
        center.x >= bounds_min[0] && center.x <= bounds_max[0] &&
          center.y >= bounds_min[1] && center.y <= bounds_max[1] &&
          center.z >= bounds_min[2] && center.z <= bounds_max[2]
      end

      def entity_info(entity)
        info = {
          id: entity.entityID,
          type: entity.typename.downcase,
          name: entity.name,
          layer: entity.respond_to?(:layer) ? entity.layer&.name : nil,
          material: entity.respond_to?(:material) ? entity.material&.name : nil,
          # 邊界換算：bounds 是英吋，回傳前轉 mm（欄位名同步改為 bounds_mm）
          bounds_mm: {
            min: mm_point_out(entity.bounds.min.to_a),
            max: mm_point_out(entity.bounds.max.to_a),
            center: mm_point_out(entity.bounds.center.to_a)
          }
        }

        # 額外資訊（邊界換算：area 英吋² → mm²、length 英吋 → mm，欄位名加 _mm 後綴）
        if entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
          info[:valid] = entity.valid?
          info[:manifold] = entity.respond_to?(:manifold?) ? entity.manifold? : nil
        elsif entity.is_a?(Sketchup::Face)
          info[:area_mm] = mm_area_out(entity.area).round(2)
        elsif entity.is_a?(Sketchup::Edge)
          info[:length_mm] = mm_out(entity.length).round(3)
        end

        info
      end
    end
  end
end