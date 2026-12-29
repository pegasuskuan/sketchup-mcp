# frozen_string_literal: true

module SU_MCP
  module Tools
    class CreateMortiseTenonTool < BaseTool
      def initialize
        super(
          name: "create_mortise_tenon",
          description: "做榫卯接合：在 mortise 那塊料切出榫眼（洞）、在 tenon 那塊料切出榫頭（凸出），兩塊就能插合。width/height/depth 是榫頭尺寸（單位 mm，v2.3.0 起直接傳 mm；不給就用預設 30 × 20 × 40 mm），offset_x/y/z 是接合位置偏移（mm）。 Example: {\"mortise_id\": \"123\", \"tenon_id\": \"456\", \"width\": 30, \"height\": 20, \"depth\": 40} 常見錯誤：兩個 id 都必須是群組或元件，而且兩塊料要先靠在一起，離太遠接合位置會不對。",
          schema: Utils::ToolSchemas::CREATE_MORTISE_TENON
        )
      end

      def call(params)
        mortise_id = params["mortise_id"]
        tenon_id = params["tenon_id"]
        # 邊界換算：尺寸/偏移是 mm（預設值已改成 mm），轉英吋再進 API
        width = mm_in(params["width"] || 30.0)
        height = mm_in(params["height"] || 20.0)
        depth = mm_in(params["depth"] || 40.0)
        offset_x = mm_in(params["offset_x"] || 0.0)
        offset_y = mm_in(params["offset_y"] || 0.0)
        offset_z = mm_in(params["offset_z"] || 0.0)

        mortise_board = entity_finder.find_group_or_component(mortise_id)
        tenon_board = entity_finder.find_group_or_component(tenon_id)

        unless mortise_board && tenon_board
          missing = []
          missing << "mortise board (#{mortise_id})" unless mortise_board
          missing << "tenon board (#{tenon_id})" unless tenon_board
          return failure("Entity not found: #{missing.join(', ')}")
        end

        mortise_id_out = nil
        tenon_id_out = nil

        with_operation("Mortise and Tenon") do
          mortise_bounds = mortise_board.bounds
          tenon_bounds = tenon_board.bounds
          direction_vector = tenon_bounds.center - mortise_bounds.center

          mortise_face_direction = determine_closest_face(direction_vector)
          tenon_face_direction = determine_closest_face(direction_vector.reverse)

          create_mortise(mortise_board, width, height, depth, mortise_face_direction, mortise_bounds, offset_x, offset_y, offset_z)
          tenon_id_out = create_tenon(tenon_board, width, height, depth, tenon_face_direction, tenon_bounds, offset_x, offset_y, offset_z)
          mortise_id_out = mortise_board.entityID
        end

        success("Mortise and tenon created", mortise_id: mortise_id_out, tenon_id: tenon_id_out || tenon_board.entityID)
      end

      private

      def determine_closest_face(direction_vector)
        direction_vector.normalize!
        x_abs = direction_vector.x.abs
        y_abs = direction_vector.y.abs
        z_abs = direction_vector.z.abs

        if x_abs >= y_abs && x_abs >= z_abs
          direction_vector.x > 0 ? :east : :west
        elsif y_abs >= x_abs && y_abs >= z_abs
          direction_vector.y > 0 ? :north : :south
        else
          direction_vector.z > 0 ? :top : :bottom
        end
      end

      def create_mortise(board, width, height, depth, face_direction, bounds, offset_x, offset_y, offset_z)
        board_entities = board.is_a?(Sketchup::Group) ? board.entities : board.definition.entities
        mortise_position = calculate_position_on_face(face_direction, bounds, width, height, depth, offset_x, offset_y, offset_z)

        mortise_group = board_entities.add_group

        case face_direction
        when :east, :west
          mortise_face = mortise_group.entities.add_face(
            [mortise_position[0], mortise_position[1], mortise_position[2]],
            [mortise_position[0], mortise_position[1] + width, mortise_position[2]],
            [mortise_position[0], mortise_position[1] + width, mortise_position[2] + height],
            [mortise_position[0], mortise_position[1], mortise_position[2] + height]
          )
          mortise_face.pushpull(face_direction == :east ? -depth : depth)
        when :north, :south
          mortise_face = mortise_group.entities.add_face(
            [mortise_position[0], mortise_position[1], mortise_position[2]],
            [mortise_position[0] + width, mortise_position[1], mortise_position[2]],
            [mortise_position[0] + width, mortise_position[1], mortise_position[2] + height],
            [mortise_position[0], mortise_position[1], mortise_position[2] + height]
          )
          mortise_face.pushpull(face_direction == :north ? -depth : depth)
        when :top, :bottom
          mortise_face = mortise_group.entities.add_face(
            [mortise_position[0], mortise_position[1], mortise_position[2]],
            [mortise_position[0] + width, mortise_position[1], mortise_position[2]],
            [mortise_position[0] + width, mortise_position[1] + height, mortise_position[2]],
            [mortise_position[0], mortise_position[1] + height, mortise_position[2]]
          )
          mortise_face.pushpull(face_direction == :top ? -depth : depth)
        end

        board_entities.subtract(mortise_group.entities)
        mortise_group.erase!
      end

      def create_tenon(board, width, height, depth, face_direction, bounds, offset_x, offset_y, offset_z)
        board_entities = board.is_a?(Sketchup::Group) ? board.entities : board.definition.entities
        tenon_position = calculate_position_on_face(face_direction, bounds, width, height, depth, offset_x, offset_y, offset_z)

        tenon_group = board_entities.parent.add_group

        case face_direction
        when :east, :west
          tenon_face = tenon_group.entities.add_face(
            [tenon_position[0], tenon_position[1], tenon_position[2]],
            [tenon_position[0], tenon_position[1] + width, tenon_position[2]],
            [tenon_position[0], tenon_position[1] + width, tenon_position[2] + height],
            [tenon_position[0], tenon_position[1], tenon_position[2] + height]
          )
          tenon_face.pushpull(face_direction == :east ? depth : -depth)
        when :north, :south
          tenon_face = tenon_group.entities.add_face(
            [tenon_position[0], tenon_position[1], tenon_position[2]],
            [tenon_position[0] + width, tenon_position[1], tenon_position[2]],
            [tenon_position[0] + width, tenon_position[1], tenon_position[2] + height],
            [tenon_position[0], tenon_position[1], tenon_position[2] + height]
          )
          tenon_face.pushpull(face_direction == :north ? depth : -depth)
        when :top, :bottom
          tenon_face = tenon_group.entities.add_face(
            [tenon_position[0], tenon_position[1], tenon_position[2]],
            [tenon_position[0] + width, tenon_position[1], tenon_position[2]],
            [tenon_position[0] + width, tenon_position[1] + height, tenon_position[2]],
            [tenon_position[0], tenon_position[1] + height, tenon_position[2]]
          )
          tenon_face.pushpull(face_direction == :top ? depth : -depth)
        end

        board_transform = board.transformation
        tenon_group.transform!(board_transform.inverse)

        board_entities.add_instance(tenon_group.entities.parent, Geom::Transformation.new)
        tenon_group.erase!

        tenon_group.entityID
      end

      def calculate_position_on_face(face_direction, bounds, width, height, depth, offset_x, offset_y, offset_z)
        case face_direction
        when :east
          [bounds.max.x, bounds.center.y - width / 2 + offset_y, bounds.center.z - height / 2 + offset_z]
        when :west
          [bounds.min.x, bounds.center.y - width / 2 + offset_y, bounds.center.z - height / 2 + offset_z]
        when :north
          [bounds.center.x - width / 2 + offset_x, bounds.max.y, bounds.center.z - height / 2 + offset_z]
        when :south
          [bounds.center.x - width / 2 + offset_x, bounds.min.y, bounds.center.z - height / 2 + offset_z]
        when :top
          [bounds.center.x - width / 2 + offset_x, bounds.center.y - height / 2 + offset_y, bounds.max.z]
        when :bottom
          [bounds.center.x - width / 2 + offset_x, bounds.center.y - height / 2 + offset_y, bounds.min.z]
        end
      end
    end

    class CreateDovetailTool < BaseTool
      def initialize
        super(
          name: "create_dovetail",
          description: "做燕尾榫接合：尾板（tail）與插銷板（pin）切出互鎖的梯形齒，越拉越緊。width/height/depth 是接合尺寸（單位 mm，v2.3.0 起直接傳 mm；不給就用預設 100 × 20 × 15 mm），offset_x/y/z 是接合位置偏移（mm），angle 是燕尾斜角（1 到 89 度，不換算），num_tails 是燕尾數量（1 到 20）。 Example: {\"tail_id\": \"123\", \"pin_id\": \"456\", \"width\": 100, \"height\": 20, \"depth\": 15, \"num_tails\": 3} 常見錯誤：兩個 id 都必須是群組或元件，兩塊料要先對齊靠好。",
          schema: Utils::ToolSchemas::CREATE_DOVETAIL
        )
      end

      def call(params)
        tail_id = params["tail_id"]
        pin_id = params["pin_id"]
        # 邊界換算：尺寸/偏移是 mm（預設值已改成 mm），轉英吋再進 API；angle 是角度、num_tails 是數量，不換算
        width = mm_in(params["width"] || 100.0)
        height = mm_in(params["height"] || 20.0)
        depth = mm_in(params["depth"] || 15.0)
        angle = params["angle"] || 15.0
        num_tails = params["num_tails"] || 3
        offset_x = mm_in(params["offset_x"] || 0.0)
        offset_y = mm_in(params["offset_y"] || 0.0)
        offset_z = mm_in(params["offset_z"] || 0.0)

        tail_board = entity_finder.find_group_or_component(tail_id)
        pin_board = entity_finder.find_group_or_component(pin_id)

        unless tail_board && pin_board
          missing = []
          missing << "tail board (#{tail_id})" unless tail_board
          missing << "pin board (#{pin_id})" unless pin_board
          return failure("Entity not found: #{missing.join(', ')}")
        end

        with_operation("Dovetail Joint") do
          create_tails(tail_board, width, height, depth, angle, num_tails, offset_x, offset_y, offset_z)
          create_pins(pin_board, width, height, depth, angle, num_tails, offset_x, offset_y, offset_z)
        end

        success("Dovetail joint created", tail_id: tail_board.entityID, pin_id: pin_board.entityID)
      end

      private

      def tail_profile(center_x, center_y, center_z, tail_width, depth, angle_rad)
        tail_top_width = tail_width
        tail_bottom_width = tail_width + 2 * depth * Math.tan(angle_rad)

        [
          [center_x - tail_top_width / 2, center_y - depth / 2, center_z],
          [center_x + tail_top_width / 2, center_y - depth / 2, center_z],
          [center_x + tail_bottom_width / 2, center_y + depth / 2, center_z],
          [center_x - tail_bottom_width / 2, center_y + depth / 2, center_z]
        ]
      end

      def create_tails(board, width, height, depth, angle, num_tails, offset_x, offset_y, offset_z)
        entities = board.is_a?(Sketchup::Group) ? board.entities : board.definition.entities
        bounds = board.bounds

        center_x = bounds.center.x + offset_x
        center_y = bounds.center.y + offset_y
        center_z = bounds.center.z + offset_z

        tail_width = width / (2 * num_tails - 1)
        angle_rad = angle * Math::PI / 180.0

        tails_group = entities.add_group

        num_tails.times do |i|
          tail_center_x = center_x - width / 2 + tail_width * (2 * i)
          points = tail_profile(tail_center_x, center_y, center_z, tail_width, depth, angle_rad)

          tail_face = tails_group.entities.add_face(points)
          tail_face.pushpull(height)
        end
      end

      def create_pins(board, width, height, depth, angle, num_tails, offset_x, offset_y, offset_z)
        entities = board.is_a?(Sketchup::Group) ? board.entities : board.definition.entities
        bounds = board.bounds

        center_x = bounds.center.x + offset_x
        center_y = bounds.center.y + offset_y
        center_z = bounds.center.z + offset_z

        tail_width = width / (2 * num_tails - 1)
        angle_rad = angle * Math::PI / 180.0

        pins_group = entities.add_group

        pin_area_face = pins_group.entities.add_face(
          [center_x - width / 2, center_y - height / 2, center_z],
          [center_x + width / 2, center_y - height / 2, center_z],
          [center_x + width / 2, center_y + height / 2, center_z],
          [center_x - width / 2, center_y + height / 2, center_z]
        )
        pin_area_face.pushpull(depth)

        num_tails.times do |i|
          tail_center_x = center_x - width / 2 + tail_width * (2 * i)
          points = tail_profile(tail_center_x, center_y, center_z, tail_width, depth, angle_rad)

          tail_cutout_group = entities.add_group
          tail_face = tail_cutout_group.entities.add_face(points)
          tail_face.pushpull(height)
          pins_group.entities.subtract(tail_cutout_group.entities)
          tail_cutout_group.erase!
        end
      end
    end

    class CreateFingerJointTool < BaseTool
      def initialize
        super(
          name: "create_finger_joint",
          description: "做指接合：兩塊板切出互鎖的矩形指，像兩隻手手指交握。width/height/depth 是接合尺寸（單位 mm，v2.3.0 起直接傳 mm；不給就用預設 100 × 20 × 15 mm），offset_x/y/z 是接合位置偏移（mm），num_fingers 是指的數量（2 到 50）。 Example: {\"board1_id\": \"123\", \"board2_id\": \"456\", \"width\": 100, \"height\": 20, \"depth\": 15, \"num_fingers\": 5} 常見錯誤：兩個 id 都必須是群組或元件，兩塊板要先對齊靠好。",
          schema: Utils::ToolSchemas::CREATE_FINGER_JOINT
        )
      end

      def call(params)
        board1_id = params["board1_id"]
        board2_id = params["board2_id"]
        # 邊界換算：尺寸/偏移是 mm（預設值已改成 mm），轉英吋再進 API；num_fingers 是數量，不換算
        width = mm_in(params["width"] || 100.0)
        height = mm_in(params["height"] || 20.0)
        depth = mm_in(params["depth"] || 15.0)
        num_fingers = params["num_fingers"] || 5
        offset_x = mm_in(params["offset_x"] || 0.0)
        offset_y = mm_in(params["offset_y"] || 0.0)
        offset_z = mm_in(params["offset_z"] || 0.0)

        board1 = entity_finder.find_group_or_component(board1_id)
        board2 = entity_finder.find_group_or_component(board2_id)

        unless board1 && board2
          missing = []
          missing << "board 1 (#{board1_id})" unless board1
          missing << "board 2 (#{board2_id})" unless board2
          return failure("Entity not found: #{missing.join(', ')}")
        end

        with_operation("Finger Joint") do
          create_board1_fingers(board1, width, height, depth, num_fingers, offset_x, offset_y, offset_z)
          create_board2_slots(board2, width, height, depth, num_fingers, offset_x, offset_y, offset_z)
        end

        success("Finger joint created", board1_id: board1.entityID, board2_id: board2.entityID)
      end

      private

      def create_board1_fingers(board, width, height, depth, num_fingers, offset_x, offset_y, offset_z)
        entities = board.is_a?(Sketchup::Group) ? board.entities : board.definition.entities
        bounds = board.bounds

        center_x = bounds.center.x + offset_x
        center_y = bounds.center.y + offset_y
        center_z = bounds.center.z + offset_z

        finger_width = width / num_fingers

        fingers_group = entities.add_group

        base_face = fingers_group.entities.add_face(
          [center_x - width / 2, center_y - height / 2, center_z],
          [center_x + width / 2, center_y - height / 2, center_z],
          [center_x + width / 2, center_y + height / 2, center_z],
          [center_x - width / 2, center_y + height / 2, center_z]
        )

        (num_fingers / 2).times do |i|
          cutout_center_x = center_x - width / 2 + finger_width * (2 * i + 1)

          cutout_group = entities.add_group
          cutout_face = cutout_group.entities.add_face(
            [cutout_center_x - finger_width / 2, center_y - height / 2, center_z],
            [cutout_center_x + finger_width / 2, center_y - height / 2, center_z],
            [cutout_center_x + finger_width / 2, center_y + height / 2, center_z],
            [cutout_center_x - finger_width / 2, center_y + height / 2, center_z]
          )
          cutout_face.pushpull(depth)
          fingers_group.entities.subtract(cutout_group.entities)
          cutout_group.erase!
        end

        base_face.pushpull(depth)
      end

      def create_board2_slots(board, width, height, depth, num_fingers, offset_x, offset_y, offset_z)
        entities = board.is_a?(Sketchup::Group) ? board.entities : board.definition.entities
        bounds = board.bounds

        center_x = bounds.center.x + offset_x
        center_y = bounds.center.y + offset_y
        center_z = bounds.center.z + offset_z

        finger_width = width / num_fingers

        (num_fingers / 2 + num_fingers % 2).times do |i|
          cutout_center_x = center_x - width / 2 + finger_width * (2 * i)

          cutout_group = entities.add_group
          cutout_face = cutout_group.entities.add_face(
            [cutout_center_x - finger_width / 2, center_y - height / 2, center_z],
            [cutout_center_x + finger_width / 2, center_y - height / 2, center_z],
            [cutout_center_x + finger_width / 2, center_y + height / 2, center_z],
            [cutout_center_x - finger_width / 2, center_y + height / 2, center_z]
          )
          cutout_face.pushpull(depth)
          entities.subtract(cutout_group.entities)
          cutout_group.erase!
        end
      end
    end
  end
end