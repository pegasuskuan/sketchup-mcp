# frozen_string_literal: true

module SU_MCP
  module Utils
    class CadUnitDetector
      # DXF $INSUNITS 代碼對照
      # 1=inches, 2=feet, 3=miles, 4=mm, 5=cm, 6=m, 7=km
      DXF_INSUNITS = {
        1 => 'inch', 2 => 'ft', 3 => 'mile',
        4 => 'mm', 5 => 'cm', 6 => 'm', 7 => 'km',
        8 => 'microinch', 9 => 'mil', 10 => 'yard',
        11 => 'angstrom', 12 => 'nanometer', 13 => 'micron'
      }.freeze

      # 從 DXF 檔案讀取 $INSUNITS 變數（單次串流掃描，避免大檔案記憶體問題）
      def self.detect(file_path)
        return nil unless File.exist?(file_path)
        return nil unless File.extname(file_path).downcase == '.dxf'

        insunits_code = nil
        state = :idle  # :idle -> :found_9 -> :found_header

        File.foreach(file_path) do |raw_line|
          line = raw_line.strip

          case state
          when :idle
            state = :found_9 if line == '9'
          when :found_9
            if line == '$INSUNITS'
              state = :found_header
            else
              state = :idle
            end
          when :found_header
            # DXF 結構：9 -> $INSUNITS -> 70 -> value
            if line == '70'
              state = :found_code
            else
              state = :idle
            end
          when :found_code
            insunits_code = line.to_i
            break
          end
        end

        DXF_INSUNITS[insunits_code]
      rescue StandardError
        nil
      end

      # 從 DWG 檔案偵測 (需 ODA File Converter 先轉 DXF)
      def self.detect_from_dwg(dwg_path, converter_path = nil)
        return nil unless File.exist?(dwg_path)

        # 如果有 ODA File Converter，先轉 DXF 再偵測
        if converter_path && File.exist?(converter_path)
          temp_dxf = File.join(Dir.tmpdir, "cad_detect_#{Time.now.to_i}.dxf")
          system(converter_path, dwg_path, temp_dxf, 'ACAD2018', 'DXF', '0', '1')
          result = detect(temp_dxf)
          File.delete(temp_dxf) if File.exist?(temp_dxf)
          return result
        end

        nil
      end

      # 根據檔案內容推測單位（啟發式：偵測 $MEASUREMENT 變數）
      # 0 = English (inch), 1 = Metric (mm)
      def self.guess_from_measurement(file_path)
        return nil unless File.exist?(file_path)
        return nil unless File.extname(file_path).downcase == '.dxf'

        found_header = false
        File.foreach(file_path) do |raw_line|
          line = raw_line.strip
          if found_header
            return line == '1' ? 'mm' : 'inch'
          end
          found_header = true if line == '$MEASUREMENT'
        end
        nil
      rescue StandardError
        nil
      end
    end
  end
end