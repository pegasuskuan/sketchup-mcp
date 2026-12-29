# frozen_string_literal: true

module SU_MCP
  module Tools
    class ImportCadTool < BaseTool
      # ODA File Converter 常見安裝路徑（Windows）
      ODA_PATHS = [
        'C:/Program Files/ODA/ODAFileConverter 26.6.0/ODAFileConverter.exe',
        'C:/Program Files/ODA/ODAFileConverter 25.11.0/ODAFileConverter.exe',
        'C:/Program Files/ODA/ODAFileConverter 25.4.0/ODAFileConverter.exe',
        'C:/Program Files/ODA/ODAFileConverter/ODAFileConverter.exe'
      ].freeze

      def initialize
        super(
          name: "import_cad",
          description: "匯入 DWG/DXF 底圖（低階版，只負責匯入本身）。新手優先用 import_and_report：一鍵匯入＋自動 zoom＋回報摘要；只有需要指定單位時才用這個。unit 填 auto 自動偵測，也可指定 mm/cm/m/inch/ft。 Example: {\"file_path\": \"C:/plans/floor.dxf\", \"unit\": \"mm\"} 常見錯誤：file_path 要用 Windows 絕對路徑；DWG 會先用 SketchUp 內建匯入直接匯入；只有內建匯入失敗時，才改用 ODA File Converter 轉 DXF（沒裝 ODA 就回報原因）；匯入完成後記得呼叫 take_screenshot 檢查結果。",
          schema: Utils::ToolSchemas::IMPORT_CAD
        )
      end

      def call(params)
        file_path = params["file_path"]
        return failure("File not found: #{file_path}") unless File.exist?(file_path)

        ext = File.extname(file_path).downcase

        dxf_path = nil
        temp_dxf = nil

        case ext
        when '.dxf'
          dxf_path = file_path
        when '.dwg'
          # 先試 SketchUp 內建 DWG 匯入（2026-12-08 在 260429co-main.dwg 上
          # 實測成功，不用 ODA）。成功就直接回傳；失敗才改走 ODA 轉 DXF。
          # 匯入選項是 kuan 2026-12-08 核准加上的：preserve_origin: false
          # 避免匯入座標飛到幾百萬 mm 外污染 bounds。
          native_result = try_native_dwg_import(file_path)
          return native_result if native_result
          # DWG → 無對話框轉 DXF（需要 ODA File Converter）
          dxf_path = temp_dxf = convert_dwg_to_dxf(file_path)
          return failure(dwg_missing_converter_msg) unless dxf_path
        else
          return failure("Unsupported format: #{ext}. Use .dwg or .dxf")
        end

        model = Sketchup.active_model

        # 記錄匯入前的 entityID 集合，用來計算新增的實體
        before_ids = model.entities.map(&:entityID).to_set

        # 偵測單位
        detected_unit = detect_unit(dxf_path)
        unit = params["unit"] || detected_unit || guess_unit_by_measurement(dxf_path) || "mm"

        import_options = {
          merge_coplanar_faces: params["merge_coplanar"] != false,
          preserve_origin: false,
          units: map_unit_for_api(unit),
          swap_yz: false
        }.compact

        model.import(File.expand_path(dxf_path), import_options)

        # 計算新增的 entityIDs
        new_ids = model.entities.map(&:entityID) - before_ids.to_a

        result = if new_ids.empty?
          failure("Import completed but no new entities were added. " \
                  "If a GUI import dialog appeared, confirm/cancel it and set default import options in SketchUp first.")
        else
          payload = { ids: new_ids, count: new_ids.size, unit: unit }
          payload[:converted_from_dwg] = true if temp_dxf
          success("CAD imported via model.import (#{new_ids.size} new entities)", **payload)
        end

        result
      ensure
        # 清理 DWG 轉出來的暫存 DXF
        if temp_dxf && temp_dxf != file_path && File.exist?(temp_dxf)
          begin
            File.delete(temp_dxf)
          rescue StandardError
            nil
          end
        end
      end

      private

      # DWG：先試 SketchUp 內建匯入。成功（回傳 true 且有新增實體）就回傳
      # success 結果；失敗（回傳 false／拋錯／沒有新增實體）就回傳 nil，
      # 讓呼叫端改走 ODA 轉 DXF 的舊路。若匯入中途拋錯但已有實體進來，
      # 視為成功，不再重匯一次造成重複。
      # 選項（kuan 2026-12-08 核准）：preserve_origin: false、
      # merge_coplanar_faces: true、orient_faces: true。
      def try_native_dwg_import(dwg_path)
        m = model
        return nil unless m
        before_ids = m.entities.map(&:entityID).to_set
        native_options = {
          preserve_origin: false,
          merge_coplanar_faces: true,
          orient_faces: true,
          show_summary: false
        }
        ok = m.import(File.expand_path(dwg_path), native_options)
        return nil unless ok
        new_ids = m.entities.map(&:entityID) - before_ids.to_a
        return nil if new_ids.empty?
        success("CAD imported via SketchUp native DWG import (#{new_ids.size} new entities)",
                ids: new_ids, count: new_ids.size, unit: "mm", native_dwg_import: true)
      rescue StandardError => e
        new_ids = m.entities.map(&:entityID) - before_ids.to_a
        if new_ids.any?
          return success("CAD imported via SketchUp native DWG import (#{new_ids.size} new entities)",
                         ids: new_ids, count: new_ids.size, unit: "mm", native_dwg_import: true)
        end
        @logger.warn("Native DWG import failed, falling back to ODA: #{e.message}")
        nil
      end

      # DWG → DXF：優先用 ODA File Converter（完全無對話框，命令列模式）
      def convert_dwg_to_dxf(dwg_path)
        converter = find_oda_converter
        return nil unless converter

        out_dir = File.join(Dir.tmpdir, "su_mcp_dwg_convert_#{Time.now.to_i}")
        FileUtils.mkdir_p(out_dir)

        # ODAFileConverter CLI 參數：
        #   <input dir> <output dir> <version> <type> <audit> [filter]
        # version: ACAD2018；type: DXF；audit: 0（不修復）
        # 用萬用 filter 匹配輸入檔（ODA 以目錄為單位運作）
        input_dir = File.dirname(dwg_path)
        basename = File.basename(dwg_path, '.*')

        system(
          converter,
          input_dir, out_dir, 'ACAD2018', 'DXF', '0', '0',
          out: File::NULL
        )

        # ODA 輸出檔名與輸入相同，副檔名改為 .dxf
        expected = File.join(out_dir, "#{basename}.dxf")
        return expected if File.exist?(expected)

        # 少數版本會改用小寫或保留原副檔名，掃一下輸出目錄
        candidates = Dir.glob(File.join(out_dir, '*.dxf'))
        candidates.first
      rescue StandardError => e
        @logger.error("DWG→DXF conversion error: #{e.message}")
        nil
      end

      def find_oda_converter
        ODA_PATHS.each do |p|
          return p if File.exist?(p)
        end
        # 掃描 ODA 安裝目錄下所有版本
        oda_root = 'C:/Program Files/ODA'
        if Dir.exist?(oda_root)
          Dir.glob(File.join(oda_root, '**', 'ODAFileConverter.exe')).first
        end
      end

      def dwg_missing_converter_msg
        "DWG 匯入需要 ODA File Converter（免費，Open Design Alliance 提供的獨立轉檔器）。" \
          "請從 https://www.opendesign.com/guestfiles/oda_file_converter 下載安裝到 " \
          "C:/Program Files/ODA/ 後重試；或先用 AutoCAD / 任何轉檔工具把 DWG 另存為 DXF。"
      end

      def detect_unit(file_path)
        Utils::CadUnitDetector.detect(file_path)
      rescue StandardError
        nil
      end

      # $INSUNITS 沒寫時退回 $MEASUREMENT（0=英制 1=公制）
      def guess_unit_by_measurement(file_path)
        Utils::CadUnitDetector.guess_from_measurement(file_path)
      rescue StandardError
        nil
      end

      def map_unit_for_api(unit)
        unit_map = {
          'mm' => :mm,
          'cm' => :cm,
          'm' => :m,
          'inch' => :inch,
          'ft' => :feet
        }
        unit_map[unit.downcase] || :mm
      end
    end
  end
end