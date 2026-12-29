# frozen_string_literal: true

module SU_MCP
  module Tools
    class SetMaterialTool < BaseTool
      def initialize
        super(
          name: "set_material",
          description: "幫一個物件上色或套用材質。material 可以是顏色名稱（如 Red、Blue）或十六進位色碼 #RRGGBB；opacity 是透明度，0 ＝ 全透明、1 ＝ 不透明，可不填。 Example: {\"id\": \"123\", \"material\": \"#FF0000\"} 常見錯誤：色碼要含 # 共 7 個字元（例如 #FF0000），不要寫成 FF0000 或 #F00；id 要先用 query_entities 查，不要自己編。",
          schema: Utils::ToolSchemas::SET_MATERIAL
        )
      end

      def call(params)
        id = params["id"]
        material_name = params["material"]
        opacity = params["opacity"]  # 0.0 - 1.0

        entity = entity_finder.find(id)

        unless entity
          return failure("Entity not found: #{id}")
        end

        material = get_or_create_material(material_name)

        # 設定透明度
        if opacity && opacity >= 0 && opacity <= 1
          material.alpha = (opacity * 255).round
        end

        with_operation("Set Material") do
          apply_material(entity, material)
        end

        success("Material applied", id: entity.entityID, material: material.name)
      end

      private

      def get_or_create_material(name)
        material = model.materials[name]

        unless material
          material = model.materials.add(name)
          apply_color_from_name(material, name)
        end

        material
      end

      def apply_color_from_name(material, name)
        downcased = name.downcase

        if Config::DEFAULT_COLORS.key?(downcased)
          r, g, b = Config::DEFAULT_COLORS[downcased]
          material.color = Sketchup::Color.new(r, g, b)
        elsif name.start_with?("#") && name.length == 7
          begin
            r = name[1..2].to_i(16)
            g = name[3..4].to_i(16)
            b = name[5..6].to_i(16)
            material.color = Sketchup::Color.new(r, g, b)
          rescue StandardError
            material.color = Sketchup::Color.new(*Config::DEFAULT_MATERIAL_COLOR)
          end
        else
          material.color = Sketchup::Color.new(*Config::DEFAULT_MATERIAL_COLOR)
        end
      end

      def apply_material(entity, material)
        if entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
          # 對群組/元件：先嘗試設定 instance 自身材質（可繼承到內部未上色面）
          if entity.respond_to?(:material=)
            begin
              entity.material = material
              return
            rescue StandardError
              # 某些情況下失敗，fallback 到逐一上色
            end
          end
          inner = entity.is_a?(Sketchup::Group) ? entity.entities : entity.definition.entities
          inner.grep(Sketchup::Face).each { |face| face.material = material }
        elsif entity.respond_to?(:material=)
          entity.material = material
        end
      end
    end
  end
end