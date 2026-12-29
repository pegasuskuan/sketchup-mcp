# frozen_string_literal: true

module SU_MCP
  module Tools
    # 初學者友善高階工具（v2 新增）
    # 設計原則：參數一律 mm、一次呼叫完成一整件事、回傳人話摘要＋下一步建議，
    # 讓較弱的 AI 客戶端不用自己拼湊低階工具也能做對事。

    class GetModelSummaryTool < BaseTool
      def initialize
        super(
          name: "get_model_summary",
          description: "看懂目前模型長什麼樣子：一次回傳物件數量（依類型）、圖層清單、整體尺寸、目前選取和檔案路徑。任何操作前先呼叫這個。單位：mm。 Example: {} 常見錯誤：不需要任何參數，傳了多餘欄位會被拒絕。",
          schema: Utils::ToolSchemas::GET_MODEL_SUMMARY
        )
      end

      def call(_params)
        m = model
        return failure("No active model（SketchUp 沒有開啟任何模型）") unless m

        counts = Hash.new(0)
        m.entities.each { |e| counts[e.typename] += 1 }
        total = m.entities.length

        layer_names = m.layers.map(&:name)

        bounds_mm = if total.zero?
                      { width_mm: 0.0, depth_mm: 0.0, height_mm: 0.0, min_mm: [0, 0, 0], max_mm: [0, 0, 0] }
                    else
                      b = m.bounds
                      {
                        width_mm: (b.width * 25.4).round(1),
                        # 注意：SketchUp BoundingBox 的 depth 是 Z（高）、height 是 Y（深），與直覺相反
                        depth_mm: (b.height * 25.4).round(1),
                        height_mm: (b.depth * 25.4).round(1),
                        min_mm: b.min.to_a.map { |v| (v * 25.4).round(1) },
                        max_mm: b.max.to_a.map { |v| (v * 25.4).round(1) }
                      }
                    end

        selection = m.selection
        selection_info = selection.to_a.first(20).map do |e|
          { id: e.entityID, type: e.typename.downcase, name: e.name }
        end

        file_path = m.path.to_s
        counts_text = counts.map { |k, v| "#{k} #{v}" }.join("、")
        counts_text = "（空模型，沒有任何物件）" if total.zero?

        text = <<~TEXT
          模型總覽：
          - 檔案：#{file_path.empty? ? "尚未存檔" : file_path}
          - 物件總數（頂層）：#{total}（#{counts_text}）
          - 圖層/Tags（#{layer_names.size} 個）：#{layer_names.join("、")}
          - 整體尺寸：長 #{bounds_mm[:width_mm]} mm × 寬 #{bounds_mm[:depth_mm]} mm × 高 #{bounds_mm[:height_mm]} mm
          - 目前選取：#{selection.size} 個
          下一步建議：#{total.zero? ? "模型是空的，可以用 import_and_report 匯入 DWG/DXF/PDF，或用 make_building 直接蓋一棟簡單建築。" : "要檢查外觀請呼叫 take_screenshot；要改東西先記下目標物件的 id（用 query_entities 查詢）。"}
        TEXT

        success(text,
                total_entities: total,
                counts: counts.to_h,
                layers: layer_names,
                bounds_mm: bounds_mm,
                selection_count: selection.size,
                selection: selection_info,
                file_path: file_path)
      end
    end

    class ImportAndReportTool < BaseTool
      def initialize
        super(
          name: "import_and_report",
          description: "一鍵匯入 DWG/DXF/PDF 並自動整理：匯入後自動 zoom 到全圖，回傳新增物件數、圖層、整體尺寸（mm）和下一步建議。比 import_cad/import_pdf 更適合新手。單位：mm。 Example: {\"path\": \"C:/plans/floor.dwg\"} 常見錯誤：path 必須是 Windows 絕對路徑（用 / 或 \\\\ 都可以），檔案要真的存在；DWG 會先用 SketchUp 內建匯入，失敗才需要 ODA File Converter。",
          schema: Utils::ToolSchemas::IMPORT_AND_REPORT
        )
      end

      def call(params)
        path = params["path"]
        unless path && File.exist?(path)
          return failure("File not found: #{path}。請確認 path 是 Windows 絕對路徑（例如 C:/plans/floor.dwg），而且檔案真的在那個位置。")
        end

        ext = File.extname(path).downcase
        unless %w[.dwg .dxf .pdf].include?(ext)
          return failure("Unsupported format: #{ext}。只支援 .dwg / .dxf / .pdf 三種檔案。")
        end

        m = model
        before_count = m.entities.length
        before_layers = m.layers.map(&:name)

        tool = ext == ".pdf" ? ImportPdfTool.new : ImportCadTool.new
        result = tool.execute({ "file_path" => path })
        return failure("匯入失敗：#{result[:error]}") unless result[:success]

        view = m.active_view
        if view
          view.zoom_extents
          view.refresh
        end

        after_count = m.entities.length
        new_layers = m.layers.map(&:name) - before_layers
        b = m.bounds
        bounds_mm = {
          width_mm: (b.width * 25.4).round(1),
          depth_mm: (b.depth * 25.4).round(1),
          height_mm: (b.height * 25.4).round(1)
        }

        text = <<~TEXT
          匯入完成：#{File.basename(path)}
          - 新增物件（頂層）：#{after_count - before_count} 個（目前總數 #{after_count}）
          - 新增圖層：#{new_layers.empty? ? "無" : new_layers.join("、")}
          - 整體尺寸：長 #{bounds_mm[:width_mm]} mm × 寬 #{bounds_mm[:depth_mm]} mm × 高 #{bounds_mm[:height_mm]} mm
          - 畫面已自動 zoom 到全圖範圍。
          下一步建議：
          1. 先呼叫 take_screenshot 看匯入結果對不對、方向有沒有歪。
          2. 如果只有平面線條沒有立體面，多半是平面圖：先問使用者要建到哪一步，再用 make_building 蓋量體或依線稿拉牆，不要自己亂猜。
          3. 隨時可用 get_model_summary 再確認模型現況。
        TEXT

        success(text,
                new_entities: after_count - before_count,
                total_entities: after_count,
                new_layers: new_layers,
                bounds_mm: bounds_mm,
                imported_count: result[:count])
      end
    end

    class MakeBuildingTool < BaseTool
      # 樓板厚度固定 200mm（不開放參數，避免新手搞混）
      SLAB_THICKNESS_MM = 200.0

      def initialize
        super(
          name: "make_building",
          description: "一鍵蓋出一棟簡單建築量體：每層有樓板＋四面外牆，每層自動包成一個名為 Floor N 的群組，最後加上屋頂（flat 平屋頂或 gable 斜屋頂）。不用自己拼 create_component。單位一律 mm。 Example: {\"length_mm\": 10000, \"width_mm\": 8000, \"floors\": 3, \"floor_height_mm\": 3600, \"wall_thickness_mm\": 200, \"roof\": \"gable\"} 常見錯誤：floors 必須是整數；牆厚 ×2 要小於長和寬，否則牆會重疊。",
          schema: Utils::ToolSchemas::MAKE_BUILDING
        )
      end

      def call(params)
        length_mm = params["length_mm"].to_f
        width_mm = params["width_mm"].to_f
        floors = params["floors"].to_i
        floor_h_mm = (params["floor_height_mm"] || 3600).to_f
        wall_t_mm = (params["wall_thickness_mm"] || 200).to_f
        roof_type = params["roof"] || "flat"

        if width_mm <= 2 * wall_t_mm || length_mm <= 2 * wall_t_mm
          return failure("牆太厚了：wall_thickness_mm（#{wall_t_mm}）×2 必須小於 length_mm 和 width_mm（#{length_mm} × #{width_mm}），請把牆厚改小或房子改大。")
        end

        # SketchUp 內部單位是英吋，mm 先換算
        l = length_mm / 25.4
        w = width_mm / 25.4
        fh = floor_h_mm / 25.4
        t = wall_t_mm / 25.4
        slab_t = SLAB_THICKNESS_MM / 25.4
        ridge_mm = (width_mm * 0.3).round(1)
        ridge = ridge_mm / 25.4

        floor_ids = []
        roof_id = nil

        with_operation("Make Building") do
          floors.times do |i|
            group = entities.add_group
            group.name = "Floor #{i + 1}"
            build_floor(group.entities, l, w, fh, t, slab_t, i * fh)
            floor_ids << group.entityID
          end

          roof_group = entities.add_group
          roof_group.name = "Roof"
          top_z = floors * fh
          if roof_type == "gable"
            build_gable_roof(roof_group.entities, l, w, top_z, ridge)
          else
            add_box(roof_group.entities, 0, 0, top_z, l, w, slab_t)
          end
          roof_id = roof_group.entityID
        end

        view = model.active_view
        if view
          view.zoom_extents
          view.refresh
        end

        total_height_mm = floors * floor_h_mm
        total_height_mm += ridge_mm if roof_type == "gable"

        floor_lines = floor_ids.each_with_index.map do |id, i|
          "  - Floor #{i + 1}（id: #{id}）：樓板 1 塊＋外牆 4 面，樓層高度 #{floor_h_mm} mm"
        end.join("\n")

        text = <<~TEXT
          建築量體完成：
          - 平面尺寸：#{length_mm} × #{width_mm} mm，共 #{floors} 層，每層高 #{floor_h_mm} mm，牆厚 #{wall_t_mm} mm
          - 屋頂：#{roof_type == "gable" ? "gable 斜屋頂（屋脊高 #{ridge_mm} mm）" : "flat 平屋頂"}
          - 總高度：#{total_height_mm.round(1)} mm
          每層資訊：
          #{floor_lines}
          - Roof（id: #{roof_id}）
          下一步建議：呼叫 take_screenshot 檢查外觀；要改某一層，用 query_entities 找該層群組的 id。
        TEXT

        success(text,
                floors: floors,
                floor_group_ids: floor_ids,
                roof_group_id: roof_id,
                total_height_mm: total_height_mm.round(1),
                length_mm: length_mm,
                width_mm: width_mm,
                roof: roof_type)
      end

      private

      # 一層的內容：樓板（整面）＋四面外牆（站在樓板上，高 = 層高 − 樓板厚）
      def build_floor(ents, l, w, fh, t, slab_t, z0)
        add_box(ents, 0, 0, z0, l, w, slab_t)

        wall_z = z0 + slab_t
        wall_h = fh - slab_t

        # 沿 X 的兩面牆（南/北）
        add_box(ents, 0, 0, wall_z, l, t, wall_h)
        add_box(ents, 0, w - t, wall_z, l, t, wall_h)
        # 沿 Y 的兩面牆（東/西，扣掉角落避免與南北牆重疊）
        add_box(ents, 0, t, wall_z, t, w - (2 * t), wall_h)
        add_box(ents, l - t, t, wall_z, t, w - (2 * t), wall_h)
      end

      # 斜屋頂：沿 X 方向推出的三角柱（屋脊在寬度中央）
      def build_gable_roof(ents, l, w, top_z, ridge)
        face = ents.add_face([0, 0, top_z], [0, w, top_z], [0, w / 2.0, top_z + ridge])
        # 方向保護：三角形剖面應朝 +X，pushpull 才會往 +X 長滿整段屋頂長度；
        # 若 normal 朝 -X 先翻面，避免屋頂往反方向長出去。
        face.reverse! if face.normal.x < 0
        face.pushpull(l)
      end

      # 以底面 + pushpull 做一個實心盒子（座標/尺寸皆為英吋，呼叫前已換算）
      def add_box(ents, x, y, z, dx, dy, dz)
        face = ents.add_face(
          [x, y, z],
          [x + dx, y, z],
          [x + dx, y + dy, z],
          [x, y + dy, z]
        )
        # 方向保護：SketchUp 對正好畫在地面（z=0）的水平面會給朝下（-Z）的 normal，
        # 直接 pushpull 會往下長（一樓樓板實測被推到 z=-200..0）。推之前先確保 normal 朝上。
        face.reverse! if face.normal.z < 0
        face.pushpull(dz)
        face
      end
    end
  end
end
