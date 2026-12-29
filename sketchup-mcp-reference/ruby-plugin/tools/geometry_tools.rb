# frozen_string_literal: true

module SU_MCP
  module Tools
    class CreateComponentTool < BaseTool
      # 幾何體的預設細分段數（可在 Config 調整）
      CYLINDER_SEGMENTS = 24
      SPHERE_SEGMENTS = 16
      TORUS_MAJOR_SEGMENTS = 24
      TORUS_MINOR_SEGMENTS = 12

      def initialize
        super(
          name: "create_component",
          description: "建立一個基本幾何體（方塊/圓柱/球/圓錐/圓環/角錐/管子），會包成群組並回傳它的 id。單位一律 mm（v2.3.0 起所有工具都直接用 mm，不用再自己換算英吋）。 Example: {\"type\": \"cube\", \"dimensions\": [1000, 1000, 1000], \"position\": [0, 0, 0], \"name\": \"Box1\"}（1000 mm 的方塊） 常見錯誤：type 只能用 cube/cylinder/sphere/cone/rectangular_prism/torus/pyramid/pipe；dimensions 必須剛好 3 個數字。",
          schema: Utils::ToolSchemas::CREATE_COMPONENT
        )
      end

      def call(params)
        type = params["type"]
        # 邊界換算：呼叫端給的 dimensions / position 是 mm，進 API 前轉英吋
        dims = mm_point_in(params["dimensions"])
        pos = mm_point_in(params["position"] || [0, 0, 0])
        name = params["name"]
        layer_name = params["layer"]

        group = create_geometry(type, pos, dims)

        # 設定名稱
        group.name = name if name

        # 設定圖層
        if layer_name
          layer = model.layers[layer_name] || model.layers.add(layer_name)
          group.layer = layer
        end

        success("Created #{type}", id: group.entityID)
      end

      private

      def create_geometry(type, pos, dims)
        group = entities.add_group
        x, y, z = pos
        w, d, h = dims

        case type
        when "cube", "rectangular_prism"
          create_box(group, x, y, z, w, d, h)
        when "cylinder"
          create_cylinder(group, x, y, z, w, d, h)
        when "sphere"
          create_sphere(group, x, y, z, w, d, h)
        when "cone"
          create_cone(group, x, y, z, w, d, h)
        when "torus"
          create_torus(group, x, y, z, w, d, h)
        when "pyramid"
          create_pyramid(group, x, y, z, w, d, h)
        when "pipe"
          create_pipe(group, x, y, z, w, d, h)
        else
          raise "Unknown geometry type: #{type}"
        end

        group
      end

      def circle_points(center, radius, segments)
        segments.times.map do |i|
          angle = Math::PI * 2 * i / segments
          [center[0] + radius * Math.cos(angle), center[1] + radius * Math.sin(angle), center[2]]
        end
      end

      def create_box(group, x, y, z, w, d, h)
        face = group.entities.add_face(
          [x, y, z],
          [x + w, y, z],
          [x + w, y + d, z],
          [x, y + d, z]
        )
        face.reverse! if face.normal.z < 0
        face.pushpull(h)
      end

      def create_cylinder(group, x, y, z, w, d, h)
        radius = w / 2.0
        center = [x + radius, y + radius, z]

        face = group.entities.add_face(circle_points(center, radius, CYLINDER_SEGMENTS))
        face.reverse! if face.normal.z < 0
        face.pushpull(h)
      end

      def create_sphere(group, x, y, z, w, d, h)
        radius = w / 2.0
        center = [x + radius, y + radius, z + radius]
        segments = SPHERE_SEGMENTS

        # 經緯線球體：用 circle + followme 的方式品質較好，
        # 這裡用經緯三角面法（相鄰面共頂點，形成封閉網格）
        points = []
        (0..segments).each do |lat_i|
          lat = Math::PI * lat_i / segments
          (0..segments).each do |lon_i|
            lon = 2 * Math::PI * lon_i / segments
            points << [
              center[0] + radius * Math.sin(lat) * Math.cos(lon),
              center[1] + radius * Math.sin(lat) * Math.sin(lon),
              center[2] + radius * Math.cos(lat)
            ]
          end
        end

        # 每格產生兩個三角面（避免四點共面失敗）
        (0...segments).each do |lat_i|
          (0...segments).each do |lon_i|
            i1 = lat_i * (segments + 1) + lon_i
            i2 = i1 + 1
            i3 = i1 + segments + 1
            i4 = i3 + 1
            begin
              group.entities.add_face(points[i1], points[i3], points[i4])
            rescue StandardError
              nil
            end
            begin
              group.entities.add_face(points[i1], points[i4], points[i2])
            rescue StandardError
              nil
            end
          end
        end
      end

      def create_cone(group, x, y, z, w, d, h)
        radius = w / 2.0
        center = [x + radius, y + radius, z]
        apex = [center[0], center[1], center[2] + h]

        circle = circle_points(center, radius, CYLINDER_SEGMENTS)
        base = group.entities.add_face(circle)
        (0...CYLINDER_SEGMENTS).each do |i|
          j = (i + 1) % CYLINDER_SEGMENTS
          group.entities.add_face(circle[i], circle[j], apex)
        end
        base
      end

      def create_torus(group, x, y, z, w, d, h)
        major_radius = w / 2.0
        minor_radius = h / 2.0
        center = [x + major_radius, y + major_radius, z + major_radius]

        (0...TORUS_MAJOR_SEGMENTS).each do |i|
          angle1 = Math::PI * 2 * i / TORUS_MAJOR_SEGMENTS
          angle2 = Math::PI * 2 * (i + 1) / TORUS_MAJOR_SEGMENTS

          c1 = [center[0] + major_radius * Math.cos(angle1), center[1] + major_radius * Math.sin(angle1), center[2]]
          c2 = [center[0] + major_radius * Math.cos(angle2), center[1] + major_radius * Math.sin(angle2), center[2]]

          (0...TORUS_MINOR_SEGMENTS).each do |j|
            phi1 = Math::PI * 2 * j / TORUS_MINOR_SEGMENTS
            phi2 = Math::PI * 2 * (j + 1) / TORUS_MINOR_SEGMENTS

            v1 = [minor_radius * Math.cos(phi1), minor_radius * Math.sin(phi1), 0]
            v2 = [minor_radius * Math.cos(phi2), minor_radius * Math.sin(phi2), 0]

            p1 = [c1[0] + v1[0], c1[1] + v1[1], c1[2] + v1[2]]
            p2 = [c1[0] + v2[0], c1[1] + v2[1], c1[2] + v2[2]]
            p3 = [c2[0] + v2[0], c2[1] + v2[1], c2[2] + v2[2]]
            p4 = [c2[0] + v1[0], c2[1] + v1[1], c2[2] + v1[2]]

            begin
              group.entities.add_face(p1, p2, p3, p4)
            rescue StandardError
              nil
            end
          end
        end
      end

      def create_pyramid(group, x, y, z, w, d, h)
        base = group.entities.add_face(
          [x, y, z],
          [x + w, y, z],
          [x + w, y + d, z],
          [x, y + d, z]
        )
        apex = [x + w / 2.0, y + d / 2.0, z + h]
        (0..3).each do |i|
          j = (i + 1) % 4
          group.entities.add_face(base.vertices[i].position, base.vertices[j].position, apex)
        end
        base.erase!
      end

      def create_pipe(group, x, y, z, w, d, h)
        outer_radius = w / 2.0
        inner_radius = d / 2.0
        center = [x + outer_radius, y + outer_radius, z]

        outer_face = group.entities.add_face(circle_points(center, outer_radius, CYLINDER_SEGMENTS))
        inner_face = group.entities.add_face(circle_points(center, inner_radius, CYLINDER_SEGMENTS))
        inner_face.erase!

        outer_face.reverse! if outer_face.normal.z < 0
        outer_face.pushpull(h)
      end
    end

    class DeleteComponentTool < BaseTool
      def initialize
        super(
          name: "delete_component",
          description: "依 id 刪除一個物件（刪錯了請使用者在 SketchUp 按 Undo 復原）。 Example: {\"id\": \"123\"} 常見錯誤：id 要用其他工具回傳的 entityID，不要自己編號；物件刪掉後，同一個 id 不能再拿來做任何操作。",
          schema: Utils::ToolSchemas::DELETE_COMPONENT
        )
      end

      def call(params)
        id = params["id"]
        entity = entity_finder.find(id)

        if entity
          entity.erase!
          success("Deleted entity", id: id)
        else
          failure("Entity not found: #{id}")
        end
      end
    end

    class TransformComponentTool < BaseTool
      def initialize
        super(
          name: "transform_component",
          description: "移動、旋轉或縮放一個物件。position 是位移量（單位 mm，v2.3.0 起直接傳 mm），rotation 是旋轉角度（度，不換算），scale 是縮放倍率（1.0 ＝ 原大小，不換算）；relative 預設 true 表示相對目前位置移動。 Example: {\"id\": \"123\", \"position\": [254, 0, 0], \"relative\": true}（往 X 方向移動 254 mm） 常見錯誤：position/rotation/scale 都要剛好 3 個數字；scale 傳 0 會把物件壓扁消失，不要這樣做。",
          schema: Utils::ToolSchemas::TRANSFORM_COMPONENT
        )
      end

      def call(params)
        id = params["id"]
        entity = entity_finder.find(id)

        unless entity
          return failure("Entity not found: #{id}")
        end

        relative = params["relative"] != false  # 預設相對模式

        with_operation("Transform Component") do
          if params["position"]
            # 邊界換算：position 是 mm，轉英吋再進 API（rotation 是角度、scale 是倍率，不換算）
            apply_translation(entity, mm_point_in(params["position"]), relative)
          end

          if params["rotation"]
            apply_rotation(entity, params["rotation"], relative)
          end

          if params["scale"]
            apply_scale(entity, params["scale"], relative)
          end
        end

        success("Transformed entity", id: entity.entityID)
      end

      private

      def apply_translation(entity, pos, relative)
        x, y, z = pos
        if relative
          translation = Geom::Transformation.translation(Geom::Vector3d.new(x, y, z))
          entity.transform!(translation)
        else
          # 絕對定位：移動指定點到目標座標
          center = entity.bounds.center
          translation = Geom::Transformation.translation(Geom::Vector3d.new(x - center.x, y - center.y, z - center.z))
          entity.transform!(translation)
        end
      end

      def apply_rotation(entity, rot, relative)
        x_deg, y_deg, z_deg = rot
        center = entity.bounds.center

        [x_deg, y_deg, z_deg].each_with_index do |deg, axis|
          next if deg == 0
          rad = deg * Math::PI / 180.0
          vector = case axis
                   when 0 then Geom::Vector3d.new(1, 0, 0)
                   when 1 then Geom::Vector3d.new(0, 1, 0)
                   when 2 then Geom::Vector3d.new(0, 0, 1)
                   end
          rotation = Geom::Transformation.rotation(center, vector, rad)
          entity.transform!(rotation)
        end
      end

      def apply_scale(entity, scale, relative)
        sx, sy, sz = scale
        center = entity.bounds.center
        scaling = Geom::Transformation.scaling(center, sx, sy, sz)
        entity.transform!(scaling)
      end
    end

    class GetSelectionTool < BaseTool
      def initialize
        super(
          name: "get_selection",
          description: "取得使用者目前在 SketchUp 裡選取的物件清單（id、類型、名稱、包圍盒 bounds_mm，單位 mm）。 Example: {} 常見錯誤：不需要任何參數；如果回傳 0 個，代表使用者還沒選任何東西，請他先點選，或改用 query_entities 自己查。",
          schema: Utils::ToolSchemas::GET_SELECTION
        )
      end

      def call(_params)
        selection = model.selection

        selected_entities = selection.map do |entity|
          b = entity.bounds
          {
            id: entity.entityID, type: entity.typename.downcase, name: entity.name,
            # 邊界換算：bounds 是英吋，回傳前轉 mm
            bounds_mm: {
              min: mm_point_out(b.min.to_a),
              max: mm_point_out(b.max.to_a),
              center: mm_point_out(b.center.to_a)
            }
          }
        end

        success("Selection retrieved", entities: selected_entities, count: selected_entities.size)
      end
    end

    class ExportSceneTool < BaseTool
      def initialize
        super(
          name: "export_scene",
          description: "把整個模型匯出成檔案（3D 格式或圖片），回傳檔案路徑。 Example: {\"format\": \"png\", \"width\": 1920, \"height\": 1080} 常見錯誤：format 只能用 skp/obj/dae/stl/png/jpg/jpeg/gltf/fbx/usdz；只是想看畫面確認做得對不對時，用 take_screenshot 就好，不需要匯出。",
          schema: Utils::ToolSchemas::EXPORT_SCENE
        )
      end

      def call(params)
        format = params["format"].downcase
        width = params["width"] || 1920
        height = params["height"] || 1080
        scene_name = params["scene"]

        FileUtils.mkdir_p(Config.temp_dir) unless Dir.exist?(Config.temp_dir)

        timestamp = Time.now.strftime("%Y%m%d_%H%M%S")
        filename = "sketchup_export_#{timestamp}"

        export_path = case format
        when "skp"
          export_skp(filename)
        when "obj"
          export_obj(filename)
        when "dae"
          export_dae(filename)
        when "stl"
          export_stl(filename)
        when "png", "jpg", "jpeg"
          export_image(filename, format, width, height, scene_name)
        when "gltf", "glb"
          export_gltf(filename, format)
        when "fbx"
          export_fbx(filename)
        when "usdz"
          export_usdz(filename)
        else
          raise "Unsupported export format: #{format}"
        end

        success("Exported #{format.upcase}", path: export_path, format: format)
      end

      private

      def export_skp(filename)
        path = File.join(Config.temp_dir, "#{filename}.skp")
        model.save(path)
        path
      end

      def export_obj(filename)
        path = File.join(Config.temp_dir, "#{filename}.obj")
        model.export(path, { triangulated_faces: true, double_sided_faces: true, edges: false, texture_maps: true })
        path
      end

      def export_dae(filename)
        path = File.join(Config.temp_dir, "#{filename}.dae")
        model.export(path, { triangulated_faces: true })
        path
      end

      def export_stl(filename)
        path = File.join(Config.temp_dir, "#{filename}.stl")
        model.export(path, { units: "model" })
        path
      end

      def export_image(filename, format, width, height, scene_name)
        ext = format == "jpg" ? "jpeg" : format
        path = File.join(Config.temp_dir, "#{filename}.#{ext}")

        view = model.active_view

        # 如果指定場景，切換到該場景
        if scene_name
          scene = model.pages[scene_name]
          if scene
            scene.use
            view.refresh
            sleep(0.1)  # 等待視圖更新
          end
        end

        options = {
          filename: path,
          width: width,
          height: height,
          antialias: true,
          transparent: (ext == "png")
        }
        view.write_image(options)
        path
      end

      def export_gltf(filename, format)
        path = File.join(Config.temp_dir, "#{filename}.#{format}")
        model.export(path, { format: format })
        path
      end

      def export_fbx(filename)
        path = File.join(Config.temp_dir, "#{filename}.fbx")
        model.export(path, { format: "fbx" })
        path
      end

      def export_usdz(filename)
        path = File.join(Config.temp_dir, "#{filename}.usdz")
        model.export(path, { format: "usdz" })
        path
      end
    end
  end
end