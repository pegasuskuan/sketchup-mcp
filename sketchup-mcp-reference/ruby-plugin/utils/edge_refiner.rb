# frozen_string_literal: true

require 'tmpdir'

module SU_MCP
  module Utils
    # 以「拓樸重建」方式對實體邊做倒角/圓角，取代舊版「切割體 subtract」的近似做法。
    #
    # 演算法（對每條邊，恰好有兩個相鄰平面時適用）：
    #   1. 在兩個面內分別計算「內縮後的取代點」：
    #      - chamfer：把邊線在面內平移 distance，與端點上的相鄰邊求交（精確 45° 倒角）
    #      - fillet ：求圓角圓心（兩面各內縮 distance 的平面交線 ∩ 邊的垂直截面），
    #                 切點 = 圓心沿面法向投影回面平面（精確相切圓角）
    #   2. 用取代點重建兩個面的多邊形（外環頂點序列中把原端點換成取代點）
    #      - chamfer：每個 corner 合併為單一 mid 點（merge_corner）
    #      - fillet ：每個 corner 展開為兩個弧端點（按面邊界順序：prev_edge 端點 → next_edge 端點）
    #   3. 建立倒角 quad（chamfer）或圓角弧帶（fillet，分段）
    #   4. 刪除原兩面與邊，加入新面（依原法向/質心方向校正朝向）
    #      建立順序：截面 → 角帽 → 原面（避免 SketchUp 共面自動分割）
    #
    # 適用：箱體、稜柱等平面實體（建築模型最常見）。凸角與凹角皆可處理。
    # 不適用：帶孔洞的面、非平面鄰接（>2 面）、曲線邊 —— 這些情況會安全跳過。
    class EdgeRefiner
      EPSILON = 1.0e-6

      # centroid：實體的包圍盒中心，用於校正截面面的朝向（外側）
      def initialize(entities, logger = nil, centroid: nil)
        @entities = entities
        @logger = logger
        @centroid = centroid
      end

      # 逐邊處理。mode: :chamfer 或 :fillet
      # 回傳 [成功數, 失敗數]
      def refine(edges, mode:, distance:, segments: 8)
        refined = 0
        failed = 0
        edges.each do |edge|
          next unless edge.valid? && edge.is_a?(Sketchup::Edge)
          if refine_edge(edge, mode, distance, segments)
            refined += 1
          else
            failed += 1
          end
        end
        [refined, failed]
      end

      private

      def refine_edge(edge, mode, distance, segments)
        faces = edge.faces
        return false unless faces.length == 2
        f1, f2 = faces

        # 有孔洞的面（多環）跳過，避免複雜拓樸重建
        return false if f1.loops.length > 1 || f2.loops.length > 1

        n1 = f1.normal
        n2 = f2.normal
        dot = n1.dot(n2)
        # 兩面共面（平面接續）或反向（零厚度）都沒有倒角/圓角意義
        return false if dot.abs > 0.9999

        v_start = edge.start
        v_end = edge.end

        if mode == :chamfer
          offs1 = chamfer_offset_points(f1, edge, distance)
          offs2 = chamfer_offset_points(f2, edge, distance)
          return false unless offs1 && offs2

          poly1 = rebuilt_polygon(f1, v_start, v_end, offs1)
          poly2 = rebuilt_polygon(f2, v_start, v_end, offs2)
          return false unless poly1 && poly2

          section_faces = [[offs1[:start], offs1[:end], offs2[:end], offs2[:start]]]
        else
          geo = build_fillet_geometry(edge, f1, f2, distance, segments)
          return false unless geo

          arc_s, arc_e, offs1, offs2 = geo
          poly1 = rebuilt_polygon(f1, v_start, v_end, offs1)
          poly2 = rebuilt_polygon(f2, v_start, v_end, offs2)
          return false unless poly1 && poly2

          section_faces = []
          (0...(arc_s.length - 1)).each do |i|
            section_faces << [arc_s[i], arc_s[i + 1], arc_e[i + 1], arc_e[i]]
          end
        end

        # 記下原法向，供刪除後校正新面朝向
        normal1 = f1.normal
        normal2 = f2.normal

        safe_erase(f1)
        safe_erase(f2)
        safe_erase(edge)

        added = 0
        added += add_oriented_face(poly1, normal1)
        added += add_oriented_face(poly2, normal2)
        section_faces.each { |pts| added += add_oriented_face(pts, nil) }

        # 兩個重建面 + 至少一個截面都成功才算完成
        added >= 3
      rescue StandardError => e
        @logger&.warn("EdgeRefiner: #{e.message}")
        false
      end

      # ── Chamfer：面內把邊平移 distance，與端點上的相鄰邊求交 ──
      def chamfer_offset_points(face, edge, distance)
        edge_dir = (edge.end.position - edge.start.position).normalize
        n = face.normal
        perp = (edge_dir * n).normalize  # 在面內、垂直於 edge

        # 決定 perp 朝面內的方向（以面中心為探測點）
        probe = face.bounds.center - edge.start.position
        perp = perp.reverse if perp.dot(probe) < 0

        result = {}
        { start: edge.start, end: edge.end }.each do |key, vertex|
          adj = face.edges.select { |e| e != edge && (e.start == vertex || e.end == vertex) }
          return nil if adj.empty?

          adj_edge = adj.first
          other = adj_edge.start == vertex ? adj_edge.end : adj_edge.start
          adj_vec = other.position - vertex.position
          adj_len = adj_vec.length
          adj_dir = adj_vec.normalize

          offset_line = [vertex.position.offset(perp, distance), edge_dir]
          adj_line = [vertex.position, adj_dir]
          pt = Geom.intersect_line_line(offset_line, adj_line)
          return nil unless pt

          # 交點必須落在相鄰邊上（不能超出面）
          along = (pt - vertex.position).dot(adj_dir)
          return nil if along < EPSILON || along > adj_len - EPSILON

          result[key] = pt
        end
        result
      end

      # ── Fillet：每個端點求圓角圓心與切點，生成圓弧點列 ──
      # 回傳 [arc_start_pts, arc_end_pts, offs1, offs2]
      # offs1/2 格式：{ start: t1_s, end: t1_e } —— 每個 face 的弧端點
      def build_fillet_geometry(edge, face1, face2, distance, segments)
        corner_s = fillet_corner(edge, face1, face2, distance, edge.start)
        return nil unless corner_s
        corner_e = fillet_corner(edge, face1, face2, distance, edge.end)
        return nil unless corner_e

        c_s, t1_s, t2_s = corner_s
        c_e, t1_e, t2_e = corner_e

        arc_s = arc_points(c_s, t1_s, t2_s, edge.start.position, segments)
        return nil unless arc_s
        arc_e = arc_points(c_e, t1_e, t2_e, edge.end.position, segments)
        return nil unless arc_e

        offs1 = { start: t1_s, end: t1_e }
        offs2 = { start: t2_s, end: t2_e }
        [arc_s, arc_e, offs1, offs2]
      end

      # 單一角點的圓角幾何：回傳 [圓心, f1 切點, f2 切點]
      def fillet_corner(edge, face1, face2, distance, vertex)
        n1 = face1.normal
        n2 = face2.normal
        edge_dir = (edge.end.position - edge.start.position).normalize

        # 兩面各內縮 distance 的平面之交線
        p1 = face1.vertices.first.position
        p2 = face2.vertices.first.position
        plane1 = [p1.offset(n1, -distance), n1]
        plane2 = [p2.offset(n2, -distance), n2]
        line = Geom.intersect_plane_plane(plane1, plane2)
        return nil unless line

        # 交線與「垂直於邊、過角點」的截面平面求交 → 圓心
        cross_plane = [vertex.position, edge_dir]
        c = Geom.intersect_line_plane(line, cross_plane)
        return nil unless c

        # 切點 = 圓心沿面法向外推 distance（精確落在面平面上）
        t1 = Geom::Point3d.new(c.x + n1.x * distance, c.y + n1.y * distance, c.z + n1.z * distance)
        t2 = Geom::Point3d.new(c.x + n2.x * distance, c.y + n2.y * distance, c.z + n2.z * distance)

        # 切點必須落在面內：距角點小於端點上最短相鄰邊長
        [[face1, t1], [face2, t2]].each do |face, t|
          min_len = face.edges
                       .reject { |e| e == edge }
                       .select { |e| e.start == vertex || e.end == vertex }
                       .map(&:length)
                       .map { |l| l.to_f }
                       .min
          return nil if min_len.nil? || min_len < EPSILON || t.distance(vertex.position).to_f >= min_len
        end

        [c, t1, t2]
      end

      # 在截面平面上生成圓弧點列（選擇經過角點附近的那條弧）
      def arc_points(center, start_pt, end_pt, corner_pt, segments)
        va = start_pt - center
        r = va.length
        return nil if r < EPSILON
        va.normalize!
        vb = end_pt - center
        return nil if vb.length < EPSILON
        vb.normalize!

        axis = va * vb
        return nil if axis.length < 1.0e-4
        axis.normalize!
        total = va.angle_between(vb)
        return nil if total < EPSILON

        # 兩條候選弧（短弧/長弧）的中點互為對徑，選靠近角點的
        half_rot = Geom::Transformation.rotation(center, axis, total / 2.0)
        mid_ccw = start_pt.transform(half_rot)
        mid_cw = Geom::Point3d.new(
          2 * center.x - mid_ccw.x,
          2 * center.y - mid_ccw.y,
          2 * center.z - mid_ccw.z
        )
        ccw_closer = mid_ccw.distance(corner_pt) <= mid_cw.distance(corner_pt)

        pts = []
        (0..segments).each do |i|
          if ccw_closer
            ang = total * i / segments
            rot = Geom::Transformation.rotation(center, axis, ang)
          else
            ang = (2 * Math::PI - total) * i / segments
            rot = Geom::Transformation.rotation(center, axis.reverse, ang)
          end
          pts << start_pt.transform(rot)
        end
        pts
      end

      # 重建面的多邊形：外環頂點序列中把原端點換成取代點
      # mode: :chamfer → 單點；:fillet → 兩點（需由上層處理順序）
      def rebuilt_polygon(face, v_start, v_end, offs)
        poly = []
        face.outer_loop.vertices.each do |v|
          if v == v_start
            poly << offs[:start]
          elsif v == v_end
            poly << offs[:end]
          else
            poly << v.position
          end
        end
        poly.length >= 3 ? poly : nil
      rescue StandardError
        nil
      end

      # 加面並校正朝向：有參考法向用參考法向，否則用「背離質心」原則
      def add_oriented_face(pts, ref_normal)
        face = @entities.add_face(pts)
        return 0 unless face

        if ref_normal
          face.reverse! if face.normal.dot(ref_normal) < 0
        elsif @centroid
          center = face.bounds.center
          outward = center - @centroid
          face.reverse! if face.normal.dot(outward) < 0
        end
        1
      rescue StandardError => e
        @logger&.warn("EdgeRefiner add_face failed: #{e.message}")
        0
      end

      def safe_erase(entity)
        entity.erase! if entity.valid?
      rescue StandardError
        nil
      end
    end
  end
end