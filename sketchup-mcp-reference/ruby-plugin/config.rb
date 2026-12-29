# frozen_string_literal: true

module SU_MCP
  module Config
    DEFAULT_PORT = 9876
    BUFFER_SIZE = 4096
    TIMER_INTERVAL = 0.05  # 50ms，降低 CPU 佔用
    MAX_CLIENTS = 10
    CLIENT_TIMEOUT = 300   # 5 分鐘無活動斷線

    # 日誌等級：:debug, :info, :warn, :error
    LOG_LEVEL = :info

    # 實體查找快取大小
    ENTITY_CACHE_SIZE = 100

    # 匯出暫存目錄
    EXPORT_TEMP_DIR = File.join(ENV['TEMP'] || ENV['TMP'] || Dir.tmpdir, "sketchup_mcp_exports")

    # 支援的匯出格式
    SUPPORTED_EXPORT_FORMATS = %w[skp obj dae stl png jpg jpeg gltf fbx usdz].freeze

    # 支援的幾何體類型
    SUPPORTED_GEOMETRY_TYPES = %w[cube cylinder sphere cone rectangular_prism torus pyramid pipe].freeze

    # 布林運算類型
    BOOLEAN_OPERATIONS = %w[union difference intersection].freeze

    # CAD/PDF 匯入支援單位
    CAD_UNITS = %w[auto mm cm m inch ft].freeze

    # 材質預設色彩
    DEFAULT_COLORS = {
      "red" => [255, 0, 0],
      "green" => [0, 255, 0],
      "blue" => [0, 0, 255],
      "yellow" => [255, 255, 0],
      "cyan" => [0, 255, 255],
      "turquoise" => [0, 255, 255],
      "magenta" => [255, 0, 255],
      "purple" => [255, 0, 255],
      "white" => [255, 255, 255],
      "black" => [0, 0, 0],
      "brown" => [139, 69, 19],
      "orange" => [255, 165, 0],
      "gray" => [128, 128, 128],
      "grey" => [128, 128, 128],
    }.freeze

    DEFAULT_MATERIAL_COLOR = [184, 134, 72]  # tan

    module_function

    def log_level
      LOG_LEVEL
    end

    def temp_dir
      EXPORT_TEMP_DIR
    end
  end
end