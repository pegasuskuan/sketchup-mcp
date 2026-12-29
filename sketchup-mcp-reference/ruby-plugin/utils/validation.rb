# frozen_string_literal: true

module SU_MCP
  module Utils
    class ValidationError < StandardError
      attr_reader :field, :code, :errors

      def initialize(message, field: nil, code: -32602, errors: [])
        super(message)
        @field = field
        @code = code
        @errors = errors
      end
    end

    class Validator
      def initialize(schema)
        @schema = schema
      end

      def validate(params)
        errors = []
        validate_object(params, @schema, "", errors)
        raise ValidationError.new(errors.join("; "), code: -32602, errors: errors) unless errors.empty?
        true
      end

      def validate!(params)
        validate(params)
      rescue ValidationError => e
        { success: false, error: e.message, code: e.code, validation_errors: e.errors }
      end

      # 只驗證存在的字段（不檢查必填）
      def validate_partial(params)
        errors = []
        validate_object_partial(params, @schema, "", errors)
        raise ValidationError.new(errors.join("; "), code: -32602, errors: errors) unless errors.empty?
        true
      end

      private

      def validate_object(value, schema, path, errors)
        return unless schema[:type] == "object"

        props = schema[:properties] || {}
        required = schema[:required] || []
        additional = schema[:additionalProperties]

        # 檢查必填欄位
        required.each do |field|
          unless value.key?(field.to_s) || value.key?(field.to_sym)
            errors << build_error(path, field, "required field missing")
          end
        end

        # 檢查未知欄位
        if additional == false
          known_keys = props.keys.map(&:to_s)
          value.each_key do |key|
            unless known_keys.include?(key.to_s)
              errors << build_error(path, key, "unknown property")
            end
          end
        end

        # 驗證每個屬性
        props.each do |field, field_schema|
          field_path = path.empty? ? field.to_s : "#{path}#{field}."
          field_value = value[field.to_s] || value[field.to_sym]
          validate_field(field_value, field_schema, field_path, errors)
        end
      end

      def validate_object_partial(value, schema, path, errors)
        return unless schema[:type] == "object"

        props = schema[:properties] || {}
        additional = schema[:additionalProperties]

        # 檢查未知欄位
        if additional == false
          known_keys = props.keys.map(&:to_s)
          value.each_key do |key|
            unless known_keys.include?(key.to_s)
              errors << build_error(path, key, "unknown property")
            end
          end
        end

        # 只驗證存在的屬性
        props.each do |field, field_schema|
          field_path = path.empty? ? field.to_s : "#{path}#{field}."
          field_value = value[field.to_s] || value[field.to_sym]
          next if field_value.nil?
          validate_field(field_value, field_schema, field_path, errors)
        end
      end

      def validate_field(value, schema, path, errors)
        return if value.nil? && !schema[:required]

        type = schema[:type]
        case type
        when "string"
          validate_string(value, schema, path, errors)
        when "number", "integer"
          validate_number(value, schema, path, errors)
        when "boolean"
          validate_boolean(value, path, errors)
        when "array"
          validate_array(value, schema, path, errors)
        when "object"
          validate_object(value, schema, path, errors)
        end

        # enum 驗證
        if schema[:enum] && !schema[:enum].include?(value)
          errors << build_error(path, nil, "must be one of #{schema[:enum].join(', ')}")
        end

        # 自定義驗證器
        if schema[:custom] && schema[:custom].respond_to?(:call)
          custom_result = schema[:custom].call(value)
          if custom_result.is_a?(String)
            errors << build_error(path, nil, custom_result)
          elsif custom_result == false
            errors << build_error(path, nil, "custom validation failed")
          end
        end
      end

      def validate_string(value, schema, path, errors)
        unless value.is_a?(String)
          errors << build_error(path, nil, "must be a string")
          return
        end

        if schema[:minLength] && value.length < schema[:minLength]
          errors << build_error(path, nil, "must be at least #{schema[:minLength]} characters")
        end

        if schema[:maxLength] && value.length > schema[:maxLength]
          errors << build_error(path, nil, "must be at most #{schema[:maxLength]} characters")
        end

        if schema[:pattern]
          regex = Regexp.new(schema[:pattern])
          unless value.match?(regex)
            errors << build_error(path, nil, "does not match pattern #{schema[:pattern]}")
          end
        end
      end

      def validate_number(value, schema, path, errors)
        unless value.is_a?(Numeric)
          errors << build_error(path, nil, "must be a number")
          return
        end

        if schema[:minimum] && value < schema[:minimum]
          errors << build_error(path, nil, "must be >= #{schema[:minimum]}")
        end

        if schema[:maximum] && value > schema[:maximum]
          errors << build_error(path, nil, "must be <= #{schema[:maximum]}")
        end

        if schema[:exclusiveMinimum] && value <= schema[:exclusiveMinimum]
          errors << build_error(path, nil, "must be > #{schema[:exclusiveMinimum]}")
        end

        if schema[:exclusiveMaximum] && value >= schema[:exclusiveMaximum]
          errors << build_error(path, nil, "must be < #{schema[:exclusiveMaximum]}")
        end

        if schema[:type] == "integer" && !value.is_a?(Integer)
          errors << build_error(path, nil, "must be an integer")
        end
      end

      def validate_boolean(value, path, errors)
        unless [true, false].include?(value)
          errors << build_error(path, nil, "must be a boolean")
        end
      end

      def validate_array(value, schema, path, errors)
        unless value.is_a?(Array)
          errors << build_error(path, nil, "must be an array")
          return
        end

        if schema[:minItems] && value.length < schema[:minItems]
          errors << build_error(path, nil, "must have at least #{schema[:minItems]} items")
        end

        if schema[:maxItems] && value.length > schema[:maxItems]
          errors << build_error(path, nil, "must have at most #{schema[:maxItems]} items")
        end

        if schema[:items]
          value.each_with_index do |item, idx|
            validate_field(item, schema[:items], "#{path}[#{idx}]", errors)
          end
        end

        if schema[:uniqueItems] && value.uniq.length != value.length
          errors << build_error(path, nil, "items must be unique")
        end

        if schema[:contains]
          unless value.any? { |item| validate_single(item, schema[:contains]) }
            errors << build_error(path, nil, "must contain at least one item matching schema")
          end
        end
      end

      def validate_single(value, schema)
        case schema[:type]
        when "string" then value.is_a?(String)
        when "number", "integer" then value.is_a?(Numeric)
        when "boolean" then [true, false].include?(value)
        when "array" then value.is_a?(Array)
        when "object" then value.is_a?(Hash)
        else true
        end
      end

      def build_error(path, field, message)
        full_path = path + (field ? field.to_s : "")
        "#{full_path}: #{message}"
      end
    end

    # 便利方法
    def self.validate(params, schema)
      Validator.new(schema).validate(params)
    end

    def self.validate!(params, schema)
      Validator.new(schema).validate!(params)
    end

    def self.validate_partial(params, schema)
      Validator.new(schema).validate_partial(params)
    end

    # 預定義的工具 Schema
    module ToolSchemas
      CREATE_COMPONENT = {
        type: "object",
        additionalProperties: false,
        required: ["type", "dimensions"],
        properties: {
          type: { type: "string", enum: Config::SUPPORTED_GEOMETRY_TYPES },
          position: { type: "array", items: { type: "number" }, minItems: 3, maxItems: 3, description: "位置 [x, y, z]，單位 mm" },
          dimensions: { type: "array", items: { type: "number" }, minItems: 3, maxItems: 3, description: "尺寸 [寬, 深, 高]，單位 mm" },
          name: { type: "string", maxLength: 100 },
          layer: { type: "string", maxLength: 100 }
        }
      }.freeze

      DELETE_COMPONENT = {
        type: "object",
        additionalProperties: false,
        required: ["id"],
        properties: {
          id: { type: "string", minLength: 1 }
        }
      }.freeze

      TRANSFORM_COMPONENT = {
        type: "object",
        additionalProperties: false,
        required: ["id"],
        properties: {
          id: { type: "string", minLength: 1 },
          position: { type: "array", items: { type: "number" }, minItems: 3, maxItems: 3, description: "位移量 [x, y, z]，單位 mm" },
          rotation: { type: "array", items: { type: "number" }, minItems: 3, maxItems: 3, description: "旋轉角度 [x, y, z]（度）" },
          scale: { type: "array", items: { type: "number" }, minItems: 3, maxItems: 3, description: "縮放倍率 [x, y, z]（1.0 = 原大小）" },
          relative: { type: "boolean" }
        }
      }.freeze

      GET_SELECTION = {
        type: "object",
        additionalProperties: false,
        properties: {}
      }.freeze

      EXPORT_SCENE = {
        type: "object",
        additionalProperties: false,
        required: ["format"],
        properties: {
          format: { type: "string", enum: Config::SUPPORTED_EXPORT_FORMATS },
          width: { type: "integer", minimum: 1, maximum: 8192 },
          height: { type: "integer", minimum: 1, maximum: 8192 },
          scene: { type: "string" }
        }
      }.freeze

      SET_MATERIAL = {
        type: "object",
        additionalProperties: false,
        required: ["id", "material"],
        properties: {
          id: { type: "string", minLength: 1 },
          material: { type: "string", minLength: 1 },
          opacity: { type: "number", minimum: 0, maximum: 1 }
        }
      }.freeze

      BOOLEAN_OPERATION = {
        type: "object",
        additionalProperties: false,
        required: ["operation", "target_id", "tool_id"],
        properties: {
          operation: { type: "string", enum: Config::BOOLEAN_OPERATIONS },
          target_id: { type: "string", minLength: 1 },
          tool_id: { type: "string", minLength: 1 },
          delete_originals: { type: "boolean" }
        }
      }.freeze

      CHAMFER_EDGES = {
        type: "object",
        additionalProperties: false,
        required: ["id", "distance"],
        properties: {
          id: { type: "string", minLength: 1 },
          distance: { type: "number", minimum: 0.001, description: "倒角距離，單位 mm" },
          edges: { type: "array", items: { type: "integer" } },
          delete_original: { type: "boolean" }
        }
      }.freeze

      FILLET_EDGES = {
        type: "object",
        additionalProperties: false,
        required: ["id", "radius"],
        properties: {
          id: { type: "string", minLength: 1 },
          radius: { type: "number", minimum: 0.001, description: "圓角半徑，單位 mm" },
          segments: { type: "integer", minimum: 3, maximum: 64 },
          edges: { type: "array", items: { type: "integer" } },
          delete_original: { type: "boolean" }
        }
      }.freeze

      CREATE_MORTISE_TENON = {
        type: "object",
        additionalProperties: false,
        required: ["mortise_id", "tenon_id"],
        properties: {
          mortise_id: { type: "string", minLength: 1 },
          tenon_id: { type: "string", minLength: 1 },
          width: { type: "number", minimum: 0.001, description: "榫頭寬，單位 mm（預設 30）" },
          height: { type: "number", minimum: 0.001, description: "榫頭高，單位 mm（預設 20）" },
          depth: { type: "number", minimum: 0.001, description: "榫頭深，單位 mm（預設 40）" },
          offset_x: { type: "number", description: "X 方向偏移，單位 mm" },
          offset_y: { type: "number", description: "Y 方向偏移，單位 mm" },
          offset_z: { type: "number", description: "Z 方向偏移，單位 mm" }
        }
      }.freeze

      CREATE_DOVETAIL = {
        type: "object",
        additionalProperties: false,
        required: ["tail_id", "pin_id"],
        properties: {
          tail_id: { type: "string", minLength: 1 },
          pin_id: { type: "string", minLength: 1 },
          width: { type: "number", minimum: 0.001, description: "接合總寬，單位 mm（預設 100）" },
          height: { type: "number", minimum: 0.001, description: "接合高，單位 mm（預設 20）" },
          depth: { type: "number", minimum: 0.001, description: "接合深，單位 mm（預設 15）" },
          angle: { type: "number", minimum: 1, maximum: 89, description: "燕尾斜角（度）" },
          num_tails: { type: "integer", minimum: 1, maximum: 20 },
          offset_x: { type: "number", description: "X 方向偏移，單位 mm" },
          offset_y: { type: "number", description: "Y 方向偏移，單位 mm" },
          offset_z: { type: "number", description: "Z 方向偏移，單位 mm" }
        }
      }.freeze

      CREATE_FINGER_JOINT = {
        type: "object",
        additionalProperties: false,
        required: ["board1_id", "board2_id"],
        properties: {
          board1_id: { type: "string", minLength: 1 },
          board2_id: { type: "string", minLength: 1 },
          width: { type: "number", minimum: 0.001, description: "接合總寬，單位 mm（預設 100）" },
          height: { type: "number", minimum: 0.001, description: "接合高，單位 mm（預設 20）" },
          depth: { type: "number", minimum: 0.001, description: "接合深，單位 mm（預設 15）" },
          num_fingers: { type: "integer", minimum: 2, maximum: 50 },
          offset_x: { type: "number", description: "X 方向偏移，單位 mm" },
          offset_y: { type: "number", description: "Y 方向偏移，單位 mm" },
          offset_z: { type: "number", description: "Z 方向偏移，單位 mm" }
        }
      }.freeze

      EVAL_RUBY = {
        type: "object",
        additionalProperties: false,
        required: ["code"],
        properties: {
          code: { type: "string", minLength: 1, maxLength: 10000 }
        }
      }.freeze

      # 新增工具 schemas
      MANAGE_LAYERS = {
        type: "object",
        additionalProperties: false,
        required: ["action"],
        properties: {
          action: { type: "string", enum: %w[create rename delete list set_color set_visible set_locked] },
          name: { type: "string" },
          new_name: { type: "string" },
          color: { type: "string", pattern: "^#[0-9A-Fa-f]{6}$" },
          visible: { type: "boolean" },
          locked: { type: "boolean" }
        }
      }.freeze

      MANAGE_GROUPS = {
        type: "object",
        additionalProperties: false,
        required: ["action"],
        properties: {
          action: { type: "string", enum: %w[explode copy_to_group copy_to_component edit_instance convert_to_group convert_to_component] },
          id: { type: "string" },
          name: { type: "string" },
          definition_name: { type: "string" }
        }
      }.freeze

      MEASURE = {
        type: "object",
        additionalProperties: false,
        required: ["type"],
        properties: {
          type: { type: "string", enum: %w[distance angle area volume bounds] },
          entity_ids: { type: "array", items: { type: "string" }, minItems: 1 },
          point1: { type: "array", items: { type: "number" }, minItems: 3, maxItems: 3, description: "第一點座標 [x, y, z]，單位 mm" },
          point2: { type: "array", items: { type: "number" }, minItems: 3, maxItems: 3, description: "第二點座標 [x, y, z]，單位 mm" }
        }
      }.freeze

      QUERY_ENTITIES = {
        type: "object",
        additionalProperties: false,
        properties: {
          type: { type: "string", enum: %w[Face Edge Group ComponentInstance Image Text Dimension ConstructionPoint ConstructionLine] },
          layer: { type: "string" },
          material: { type: "string" },
          name_pattern: { type: "string" },
          bounds_min: { type: "array", items: { type: "number" }, minItems: 3, maxItems: 3, description: "位置範圍過濾的最小角點 [x, y, z]，單位 mm" },
          bounds_max: { type: "array", items: { type: "number" }, minItems: 3, maxItems: 3, description: "位置範圍過濾的最大角點 [x, y, z]，單位 mm" },
          limit: { type: "integer", minimum: 1, maximum: 1000 }
        }
      }.freeze

      CAMERA_CONTROL = {
        type: "object",
        additionalProperties: false,
        required: ["action"],
        properties: {
          action: { type: "string", enum: %w[save restore list delete animate set_parallel set_perspective] },
          name: { type: "string" },
          eye: { type: "array", items: { type: "number" }, minItems: 3, maxItems: 3, description: "相機位置 [x, y, z]，單位 mm" },
          target: { type: "array", items: { type: "number" }, minItems: 3, maxItems: 3, description: "看向的點 [x, y, z]，單位 mm" },
          up: { type: "array", items: { type: "number" }, minItems: 3, maxItems: 3, description: "上方向向量 [x, y, z]" },
          duration: { type: "number", minimum: 0.1 }
        }
      }.freeze

      TAKE_SCREENSHOT = {
        type: "object",
        additionalProperties: false,
        properties: {
          scene: { type: "string", maxLength: 100 },
          style: { type: "string", enum: %w[shaded shaded_with_textures wireframe hidden_line xray] },
          width: { type: "integer", minimum: 64, maximum: 8192 },
          height: { type: "integer", minimum: 64, maximum: 8192 },
          format: { type: "string", enum: %w[png jpg] },
          transparent: { type: "boolean" }
        }
      }.freeze

      IMPORT_PDF = {
        type: "object",
        additionalProperties: false,
        required: ["file_path"],
        properties: {
          file_path: { type: "string", minLength: 1 },
          scale: { type: "number", minimum: 0.001, maximum: 10000 },
          lock: { type: "boolean" },
          target_layer: { type: "string" },
          position: { type: "array", items: { type: "number" }, minItems: 3, maxItems: 3 },
          as_group: { type: "boolean" },
          unit: { type: "string", enum: %w[auto mm cm m inch ft] },
          scale_factor: { type: "number", minimum: 0.001, maximum: 10000 },
          merge_coplanar: { type: "boolean" },
          purge_unused: { type: "boolean" }
        }
      }.freeze

      IMPORT_CAD = {
        type: "object",
        additionalProperties: false,
        required: ["file_path"],
        properties: {
          file_path: { type: "string", minLength: 1 },
          layer_filter: { type: "array", items: { type: "string" } },
          exclude_layers: { type: "array", items: { type: "string" } },
          unit: { type: "string", enum: %w[auto mm cm m inch ft] },
          scale_factor: { type: "number", minimum: 0.001, maximum: 10000 },
          merge_coplanar: { type: "boolean" },
          purge_unused: { type: "boolean" },
          target_layer: { type: "string" },
          as_group: { type: "boolean" },
          position: { type: "array", items: { type: "number" }, minItems: 3, maxItems: 3 },
          text_as_3d_text: { type: "boolean" },
          hatch_as_faces: { type: "boolean" },
          blocks_as_components: { type: "boolean" },
          component_naming: { type: "string", enum: %w[block_name layer_block auto] }
        }
      }.freeze

      # 初學者友善高階工具 schemas（v2 新增，尺寸一律 mm）
      GET_MODEL_SUMMARY = {
        type: "object",
        additionalProperties: false,
        properties: {}
      }.freeze

      IMPORT_AND_REPORT = {
        type: "object",
        additionalProperties: false,
        required: ["path"],
        properties: {
          path: { type: "string", minLength: 1 }
        }
      }.freeze

      MAKE_BUILDING = {
        type: "object",
        additionalProperties: false,
        required: ["length_mm", "width_mm", "floors"],
        properties: {
          length_mm: { type: "number", minimum: 100, maximum: 1_000_000 },
          width_mm: { type: "number", minimum: 100, maximum: 1_000_000 },
          floors: { type: "integer", minimum: 1, maximum: 200 },
          floor_height_mm: { type: "number", minimum: 500, maximum: 20_000 },
          wall_thickness_mm: { type: "number", minimum: 10, maximum: 2000 },
          roof: { type: "string", enum: %w[flat gable] }
        }
      }.freeze
    end
  end
end