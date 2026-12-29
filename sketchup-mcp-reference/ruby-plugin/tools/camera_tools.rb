# frozen_string_literal: true

module SU_MCP
  module Tools
    class CameraControlTool < BaseTool
      def initialize
        super(
          name: "camera_control",
          description: "控制相機視角：save 存一個視角、restore 回到存過的視角、list 列出已存視角、delete 刪除、animate 用動畫移動、set_parallel/set_perspective 切換平行或透視投影。eye 是相機位置、target 是看向的點（單位 mm，v2.3.0 起直接傳 mm；list 回傳的 eye/target 也是 mm）。 Example: {\"action\": \"save\", \"name\": \"Front\", \"eye\": [5000, 5000, 3000], \"target\": [0, 0, 0]} 常見錯誤：restore 的 name 必須是之前 save 過的名字，沒存過會失敗；eye 和 target 不能填同一個點。",
          schema: Utils::ToolSchemas::CAMERA_CONTROL
        )
        @saved_cameras = {}
      end

      def call(params)
        action = params["action"]
        name = params["name"]
        # 邊界換算：eye / target / up 是 mm 座標，進 API 前轉英吋；
        # up 是方向向量，等比縮放不影響方向，一併換算保持一致。
        # （存進 @saved_cameras 的是英吋值，list 回傳時再轉回 mm。）
        eye = mm_point_in(params["eye"])
        target = mm_point_in(params["target"])
        up = mm_point_in(params["up"])
        duration = params["duration"] || 1.0

        view = model.active_view
        return failure("No active view") unless view

        camera = view.camera

        case action
        when "save"
          unless name && eye && target
            return failure("Name, eye, and target required for save action")
          end
          @saved_cameras[name] = {
            eye: eye,
            target: target,
            up: up || [0, 0, 1],
            perspective: camera.perspective?
          }
          success("Camera saved", name: name, total_saved: @saved_cameras.size)

        when "restore"
          unless name
            return failure("Name required for restore action")
          end
          saved = @saved_cameras[name]
          return failure("Camera not found: #{name} (saved: #{@saved_cameras.keys.join(', ')})") unless saved

          new_camera = create_camera(saved[:eye], saved[:target], saved[:up], saved[:perspective])
          animate_camera(view, camera, new_camera, duration)
          success("Camera restored", name: name)

        when "list"
          camera_list = @saved_cameras.map do |n, c|
            # 邊界換算：內部存的是英吋，回傳給呼叫端前轉回 mm
            { name: n, eye: mm_point_out(c[:eye]), target: mm_point_out(c[:target]), perspective: c[:perspective] }
          end
          success("Saved cameras", cameras: camera_list, count: camera_list.size)

        when "delete"
          unless name
            return failure("Name required for delete action")
          end
          unless @saved_cameras.key?(name)
            return failure("Camera not found: #{name}")
          end
          @saved_cameras.delete(name)
          success("Camera deleted", name: name)

        when "animate"
          unless eye && target
            return failure("Eye and target required for animate action")
          end
          new_camera = create_camera(eye, target, up || [0, 0, 1], camera.perspective?)
          animate_camera(view, camera, new_camera, duration)
          success("Camera animated")

        when "set_parallel"
          camera.perspective = false
          view.refresh
          success("Set to parallel projection")

        when "set_perspective"
          camera.perspective = true
          view.refresh
          success("Set to perspective projection")

        else
          failure("Unknown action: #{action}")
        end
      end

      private

      def create_camera(eye, target, up, perspective)
        cam = Sketchup::Camera.new(
          Geom::Point3d.new(*eye),
          Geom::Point3d.new(*target),
          Geom::Vector3d.new(*up)
        )
        cam.perspective = perspective
        cam
      end

      def animate_camera(view, from_camera, to_camera, duration)
        steps = (duration * 30).to_i
        steps = 1 if steps < 1
        sleep_per_step = duration / steps

        (1..steps).each do |step|
          t = step.to_f / steps
          eye = interpolate_point(from_camera.eye, to_camera.eye, t)
          target = interpolate_point(from_camera.target, to_camera.target, t)
          up = interpolate_vector(from_camera.up, to_camera.up, t)

          cam = Sketchup::Camera.new(eye, target, up)
          cam.perspective = to_camera.perspective?
          view.camera = cam
          view.refresh
          sleep(sleep_per_step) if step < steps
        end
      end

      def interpolate_point(p1, p2, t)
        Geom::Point3d.new(
          p1.x + (p2.x - p1.x) * t,
          p1.y + (p2.y - p1.y) * t,
          p1.z + (p2.z - p1.z) * t
        )
      end

      def interpolate_vector(v1, v2, t)
        Geom::Vector3d.new(
          v1.x + (v2.x - v1.x) * t,
          v1.y + (v2.y - v1.y) * t,
          v1.z + (v2.z - v1.z) * t
        )
      end
    end
  end
end