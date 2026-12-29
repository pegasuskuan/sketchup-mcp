# frozen_string_literal: true

module SU_MCP
  module Tools
    class TakeScreenshotTool < BaseTool
      def initialize
        super(
          name: "take_screenshot",
          description: "截圖目前 SketchUp 畫面，圖片會直接回傳給你看。每改完一步都要呼叫這個自我檢查，確認畫面跟預期一樣才繼續，不要盲做。 Example: {\"width\": 1280, \"height\": 720, \"format\": \"png\"} 常見錯誤：scene 要填已經存在的場景名稱，填錯會失敗；不確定場景名稱時就不要傳 scene，截目前視圖最安全。",
          schema: Utils::ToolSchemas::TAKE_SCREENSHOT
        )
      end

      def call(params)
        view = model.active_view
        return failure("No active view") unless view

        scene_name = params["scene"]
        width = params["width"] || 1280
        height = params["height"] || 720
        format = params["format"] || "png"
        transparent = params["transparent"] || false

        # 切換到指定場景 (若提供)
        if scene_name
          scene = model.pages[scene_name]
          if scene
            scene.use
            view.refresh
          else
            return failure("Scene not found: #{scene_name} (available: #{model.pages.map(&:name).join(', ')})")
          end
        end

        # 匯出圖片到暫存
        FileUtils.mkdir_p(Config.temp_dir) unless Dir.exist?(Config.temp_dir)
        timestamp = Time.now.strftime("%Y%m%d_%H%M%S")
        ext = format == "jpg" ? "jpg" : format
        out_path = File.join(Config.temp_dir, "su_screenshot_#{timestamp}.#{ext}")

        options = {
          filename: out_path,
          width: width,
          height: height,
          antialias: true,
          transparent: transparent
        }

        view.write_image(options)

        unless File.exist?(out_path)
          return failure("Screenshot failed: #{out_path} not created")
        end

        # 讀取並 base64 編碼，讓 MCP client (AI) 直接看到圖片
        file_data = File.binread(out_path)
        base64_data = [file_data].pack("m")
        mime = ext == "jpg" ? "image/jpeg" : "image/png"

        success("Screenshot captured",
          path: out_path,
          mime_type: mime,
          width: width,
          height: height,
          image_base64: base64_data,
          image_mime: mime
        )
      end
    end
  end
end