# frozen_string_literal: true

module SU_MCP
  module Tools
    class ImportPdfTool < BaseTool
      def initialize
        super(
          name: "import_pdf",
          description: "匯入 PDF 向量底圖（低階版）。PDF 要先轉成 DXF 才能匯入：系統有 pdf2cad/pdftodxf 時會自動轉，否則要先用 AutoCAD PLOT 等方式轉好。新手優先用 import_and_report（一鍵匯入＋回報）。 Example: {\"file_path\": \"C:/plans/floor.pdf\"} 常見錯誤：掃描照片型 PDF 裡面沒有向量線條，轉不出任何東西；遇到這種檔案要改用 DWG/DXF 原始檔，不要一直重試。",
          schema: Utils::ToolSchemas::IMPORT_PDF
        )
      end

      def call(params)
        file_path = params["file_path"]
        return failure("File not found: #{file_path}") unless File.exist?(file_path)
        return failure("Not a PDF file") unless File.extname(file_path).downcase == '.pdf'

        # PDF 在 Ruby API 無原生向量匯入選項
        # 實務路徑：1) AutoCAD PLOT 出 DXF → 用 import_cad
        #          2) 系統有 pdf2cad/pdftodxf → 自動轉 DXF 再匯入
        dxf_path = convert_pdf_to_dxf(file_path)
        return failure(pdf_convert_failed_msg) unless dxf_path

        # 轉換成功後委託 import_cad
        cad_tool = Tools::ImportCadTool.new
        cad_params = params.dup
        cad_params["file_path"] = dxf_path
        cad_params.delete("page")  # 不適用
        cad_params.delete("text_as_3d_text")
        cad_params.delete("hatch_as_faces")
        cad_params.delete("layer_material_map")

        result = cad_tool.execute(cad_params)

        # 清理暫存 DXF
        if dxf_path != file_path && File.exist?(dxf_path)
          begin
            File.delete(dxf_path)
          rescue StandardError
            nil
          end
        end

        result
      end

      private

      def pdf_convert_failed_msg
        "PDF→DXF 轉換失敗。可用做法：\n" \
        "1) 在 AutoCAD 用 PLOT 指令輸出 DXF（建議：選 DWG To PDF.pc3 反向不適用，應另存為 DXF 格式）\n" \
        "2) 安裝 pdf2cad 或 pdftodxf 並加入 PATH 後重試\n" \
        "3) 直接把 DXF 檔餵給 import_cad 工具"
      end

      # 嘗試把 PDF 轉成 DXF（回傳 DXF 路徑或 nil）
      def convert_pdf_to_dxf(pdf_path)
        dxf_path = pdf_path.sub(/\.pdf$/i, '_converted.dxf')

        # 常見安裝位置優先檢查（避免依賴 PATH）
        pdf2cad_candidates = [
          'pdf2cad',
          'C:/Program Files (x86)/pdf2cad/pdf2cad.exe',
          'C:/Program Files/pdf2cad/pdf2cad.exe',
          'C:/Program Files/Visual Integrity/pdf2cad/pdf2cad.exe'
        ]

        converters = [
          { cmd: find_first_available(pdf2cad_candidates), args: ['-input', pdf_path, '-output', dxf_path, '-format', 'dxf'] },
          { cmd: 'pdftodxf', args: [pdf_path, dxf_path] }
        ]

        converters.each do |conv|
          next unless conv[:cmd]

          success_flag = system(conv[:cmd], *conv[:args], out: File::NULL, err: File::NULL)
          return dxf_path if success_flag && File.exist?(dxf_path)
        end

        # 都失敗：回傳 nil 讓上層給清楚錯誤
        nil
      rescue StandardError
        nil
      end

      # 找出第一個可用的執行檔（PATH 或絕對路徑）
      def find_first_available(candidates)
        candidates.each do |cmd|
          return cmd if cmd.include?('/') && File.exist?(cmd)
        end

        # PATH 檢測：Windows 用 where，其他用 which
        ['where', 'which'].each do |finder|
          result = system(finder, candidates.first, out: File::NULL, err: File::NULL)
          return candidates.first if result
        end
        nil
      end
    end
  end
end