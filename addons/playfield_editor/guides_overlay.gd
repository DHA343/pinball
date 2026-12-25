@tool
extends RefCounted
## 2D オーバーレイ全面の半透明暗幕・要素ガイド・頂点ハンドル・スナッププレビューを描画する。

const EditorGeometry = preload("res://addons/playfield_editor/editor_geometry.gd")
const VertexEditTool = preload("res://addons/playfield_editor/vertex_edit_tool.gd")
const FlipperSnapTool = preload("res://addons/playfield_editor/flipper_snap_tool.gd")

const COLOR_AXIS: Color = Color(0.75, 0.84, 0.92, 0.35)
const COLOR_WALL: Color = Color("#78c5d6")
const COLOR_OPEN_EDGE: Color = Color("#64e4a4")
const COLOR_BLOCK: Color = Color("#86b8d8")
const COLOR_FLIPPER: Color = Color("#f0bd75")
const COLOR_BUMPER: Color = Color("#6fd099")
const COLOR_SELECTED: Color = Color("#ffda62")
const COLOR_ERROR: Color = Color("#ff6060")
const COLOR_SNAP_PREVIEW: Color = Color("#54f0c4")
const COLOR_SYMMETRY: Color = Color(0.95, 0.72, 1.0, 0.85)
const COLOR_HANDLE_FILL: Color = Color("#f5f6f7")
const COLOR_HANDLE_BORDER: Color = Color("#171a20")


## オーバーレイ全面の暗幕と対象要素群・選択ハンドル・スナッププレビューを描画する。
func draw(
	overlay: Control,
	dim_opacity: float,
	playfield: Playfield,
	targets: Array[Node2D],
	selected_target: Node2D,
	vertex_tool: VertexEditTool,
	edge_snap_candidate: FlipperSnapTool.Candidate,
	symmetry_markers_field: PackedVector2Array,
	has_symmetry_snap: bool,
	symmetry_snap_field: Vector2,
) -> void:
	if dim_opacity > 0.0:
		(
			overlay
			. draw_rect(
				Rect2(Vector2.ZERO, overlay.size),
				Color(0.0, 0.0, 0.0, clampf(dim_opacity, 0.0, 1.0)),
			)
		)

	var viewport_to_screen := EditorInterface.get_editor_viewport_2d().global_canvas_transform
	var scale := EditorInterface.get_editor_scale()

	if playfield != null:
		_draw_symmetry_axis(overlay, playfield, viewport_to_screen, scale)

	for item in targets:
		if not is_instance_valid(item) or not item.is_visible_in_tree():
			continue
		var is_selected := item == selected_target
		_draw_target_guide(overlay, item, is_selected, viewport_to_screen, scale)

	if is_instance_valid(selected_target) and selected_target == vertex_tool.target_node:
		if selected_target is Boundary:
			_draw_boundary_handles(
				overlay,
				selected_target as Boundary,
				vertex_tool,
				viewport_to_screen,
				scale,
			)
		elif selected_target is Block:
			_draw_block_handles(
				overlay,
				selected_target as Block,
				vertex_tool,
				viewport_to_screen,
				scale,
			)

	if playfield != null:
		var field_to_screen := viewport_to_screen * playfield.get_global_transform_with_canvas()
		_draw_symmetry_markers(
			overlay,
			field_to_screen,
			symmetry_markers_field,
			has_symmetry_snap,
			symmetry_snap_field,
			scale,
		)
		if edge_snap_candidate != null:
			_draw_edge_snap_preview(overlay, field_to_screen, edge_snap_candidate, scale)


func _draw_symmetry_axis(
	overlay: Control,
	playfield: Playfield,
	viewport_to_screen: Transform2D,
	scale: float,
) -> void:
	var field_to_screen := viewport_to_screen * playfield.get_global_transform_with_canvas()
	if is_zero_approx(field_to_screen.determinant()):
		return
	var inv := field_to_screen.affine_inverse()
	var corners := [
		inv * Vector2.ZERO,
		inv * Vector2(overlay.size.x, 0.0),
		inv * Vector2(0.0, overlay.size.y),
		inv * overlay.size,
	]
	var min_y := INF
	var max_y := -INF
	for pt: Vector2 in corners:
		min_y = minf(min_y, pt.y)
		max_y = maxf(max_y, pt.y)
	(
		overlay
		. draw_dashed_line(
			field_to_screen * Vector2(0.0, min_y),
			field_to_screen * Vector2(0.0, max_y),
			COLOR_AXIS,
			1.2 * scale,
			8.0 * scale,
		)
	)


func _draw_target_guide(
	overlay: Control,
	item: Node2D,
	is_selected: bool,
	viewport_to_screen: Transform2D,
	scale: float,
) -> void:
	var view := viewport_to_screen * item.get_global_transform_with_canvas()

	if item is Boundary:
		_draw_boundary_guide(overlay, item as Boundary, view, is_selected, scale)
	elif item is Block:
		_draw_block_guide(overlay, item as Block, view, is_selected, scale)
	elif item is Flipper:
		_draw_flipper_guide(overlay, item as Flipper, view, is_selected, scale)
	elif item is Bumper:
		_draw_bumper_guide(overlay, item as Bumper, view, is_selected, scale)
	elif item is Drain:
		_draw_drain_guide(overlay, item as Drain, view, is_selected, scale)


func _draw_boundary_guide(
	overlay: Control,
	boundary: Boundary,
	view: Transform2D,
	is_selected: bool,
	scale: float,
) -> void:
	if not boundary.is_valid():
		var raw := PackedVector2Array()
		for vertex in boundary.vertices:
			if vertex != null:
				raw.append(view * vertex.position)
		if raw.size() >= 2:
			if raw.size() >= 3:
				raw.append(raw[0])
			overlay.draw_polyline(raw, COLOR_ERROR, 2.5 * scale, true)
		return

	var wall_color := COLOR_SELECTED if is_selected else COLOR_WALL
	for line in boundary.get_wall_polylines():
		if line.size() >= 2:
			var screen_line: PackedVector2Array = view * line
			overlay.draw_polyline(screen_line, wall_color, 2.2 * scale, true)

	var count := boundary.vertices.size()
	for i in count:
		var curr := boundary.vertices[i]
		var next := boundary.vertices[(i + 1) % count]
		if curr == null or next == null or not curr.open:
			continue
		var start_s := view * curr.position
		var end_s := view * next.position
		(
			overlay
			. draw_dashed_line(
				start_s,
				end_s,
				COLOR_OPEN_EDGE,
				2.4 * scale,
				8.0 * scale,
			)
		)


func _draw_block_guide(
	overlay: Control,
	block: Block,
	view: Transform2D,
	is_selected: bool,
	scale: float,
) -> void:
	if not block.is_valid():
		var raw := PackedVector2Array()
		for i in block.vertices.size():
			raw.append(view * VertexEditTool.block_display_local_point(block, i))
		if raw.size() >= 2:
			if raw.size() >= 3:
				raw.append(raw[0])
			overlay.draw_polyline(raw, COLOR_ERROR, 2.5 * scale, true)
		return

	var color := COLOR_SELECTED if is_selected else COLOR_BLOCK
	var loop := block.get_outline_loop()
	if loop.size() >= 2:
		var screen_loop: PackedVector2Array = view * loop
		overlay.draw_polyline(screen_loop, color, 2.2 * scale, true)


func _draw_flipper_guide(
	overlay: Control,
	flipper: Flipper,
	view: Transform2D,
	is_selected: bool,
	scale: float,
) -> void:
	var hull := flipper.get_hull_polygon()
	var color := COLOR_SELECTED if is_selected else COLOR_FLIPPER
	if hull.size() >= 3:
		var screen_hull: PackedVector2Array = view * hull
		overlay.draw_colored_polygon(screen_hull, Color(color, 0.16))
		screen_hull.append(screen_hull[0])
		overlay.draw_polyline(screen_hull, color, 2.0 * scale, true)

		if is_selected and flipper.config != null and flipper.config.travel > 0.0:
			var swing_sign := 1.0 if flipper.mirrored else -1.0
			var swing_angle := swing_sign * deg_to_rad(flipper.config.travel)
			var raised_hull := PackedVector2Array()
			for pt in hull:
				raised_hull.append(view * pt.rotated(swing_angle))
			raised_hull.append(raised_hull[0])
			for i in range(raised_hull.size() - 1):
				(
					overlay
					. draw_dashed_line(
						raised_hull[i],
						raised_hull[i + 1],
						Color(color, 0.55),
						1.4 * scale,
						6.0 * scale,
					)
				)

	var pivot_screen := view * Vector2.ZERO
	overlay.draw_arc(pivot_screen, 5.0 * scale, 0.0, TAU, 24, color, 1.5 * scale, true)
	overlay.draw_circle(pivot_screen, 2.0 * scale, color)


func _draw_bumper_guide(
	overlay: Control,
	bumper: Bumper,
	view: Transform2D,
	is_selected: bool,
	scale: float,
) -> void:
	var color := COLOR_SELECTED if is_selected else COLOR_BUMPER
	var ring := PackedVector2Array()
	for i in 48:
		ring.append(view * (Vector2.from_angle(TAU * float(i) / 48.0) * bumper.radius))
	overlay.draw_colored_polygon(ring, Color(color, 0.16))
	ring.append(ring[0])
	overlay.draw_polyline(ring, color, 2.0 * scale, true)


func _draw_drain_guide(
	overlay: Control,
	drain: Drain,
	view: Transform2D,
	is_selected: bool,
	scale: float,
) -> void:
	var color := COLOR_SELECTED if is_selected else COLOR_OPEN_EDGE
	var half := drain.width * 0.5
	var start_s := view * Vector2(-half, 0.0)
	var end_s := view * Vector2(half, 0.0)
	overlay.draw_dashed_line(start_s, end_s, color, 2.4 * scale, 8.0 * scale)
	var mid := (start_s + end_s) * 0.5
	var out_dir := view.basis_xform(Vector2.DOWN).normalized()
	var tip := mid + out_dir * 14.0 * scale
	overlay.draw_line(mid, tip, color, 1.8 * scale, true)
	var perp := out_dir.orthogonal()
	overlay.draw_line(
		tip, tip - out_dir * 5.0 * scale + perp * 4.0 * scale, color, 1.8 * scale, true
	)
	overlay.draw_line(
		tip, tip - out_dir * 5.0 * scale - perp * 4.0 * scale, color, 1.8 * scale, true
	)


func _draw_boundary_handles(
	overlay: Control,
	boundary: Boundary,
	vertex_tool: VertexEditTool,
	viewport_to_screen: Transform2D,
	scale: float,
) -> void:
	var view := viewport_to_screen * boundary.get_global_transform_with_canvas()
	var count := boundary.vertices.size()

	# ホバー中および選択中の辺ハイライト
	if (
		vertex_tool.hovered_edge >= 0
		and vertex_tool.hovered_edge < count
		and vertex_tool.hovered_edge != vertex_tool.selected_edge
	):
		_draw_boundary_edge_highlight(
			overlay,
			boundary,
			vertex_tool.hovered_edge,
			view,
			Color(COLOR_SELECTED, 0.55),
			scale,
		)
	if vertex_tool.selected_edge >= 0 and vertex_tool.selected_edge < count:
		_draw_boundary_edge_highlight(
			overlay,
			boundary,
			vertex_tool.selected_edge,
			view,
			COLOR_SELECTED,
			scale,
		)

	# 選択中の壁あり辺のみ Bulge ダイヤモンドハンドルを描画
	if count >= 3 and vertex_tool.selected_edge >= 0 and vertex_tool.selected_edge < count:
		var sel_curr := boundary.vertices[vertex_tool.selected_edge]
		var sel_next := boundary.vertices[(vertex_tool.selected_edge + 1) % count]
		if sel_curr != null and not sel_curr.open and sel_next != null:
			var mid_screen := (
				view * VertexEditTool.boundary_edge_midpoint(boundary, vertex_tool.selected_edge)
			)
			var is_curved := absf(sel_curr.bulge) >= PlayfieldGeometry.ARC_EPSILON
			var hovered := (
				vertex_tool.hovered_bulge_edge == vertex_tool.selected_edge
				or vertex_tool.is_dragging_bulge()
			)
			_draw_diamond_handle(overlay, mid_screen, is_curved, hovered, scale)

	# 頂点サークルハンドル
	for i in count:
		var vertex := boundary.vertices[i]
		if vertex == null:
			continue
		var pt_screen := view * vertex.position
		var chosen := i == vertex_tool.selected_vertex
		var hovered := i == vertex_tool.hovered_vertex
		_draw_circle_handle(overlay, pt_screen, chosen, hovered, scale)


func _draw_block_handles(
	overlay: Control,
	block: Block,
	vertex_tool: VertexEditTool,
	viewport_to_screen: Transform2D,
	scale: float,
) -> void:
	var view := viewport_to_screen * block.get_global_transform_with_canvas()
	var count := block.vertices.size()

	if vertex_tool.hovered_edge >= 0 and vertex_tool.hovered_edge < count and count >= 3:
		var a := view * VertexEditTool.block_display_local_point(block, vertex_tool.hovered_edge)
		var b := (
			view
			* (
				VertexEditTool
				. block_display_local_point(
					block,
					(vertex_tool.hovered_edge + 1) % count,
				)
			)
		)
		overlay.draw_line(a, b, Color(COLOR_SELECTED, 0.6), 3.0 * scale, true)

	for i in count:
		var pt_screen := view * VertexEditTool.block_display_local_point(block, i)
		var chosen := i == vertex_tool.selected_vertex
		var hovered := i == vertex_tool.hovered_vertex
		_draw_circle_handle(overlay, pt_screen, chosen, hovered, scale)


func _draw_symmetry_markers(
	overlay: Control,
	field_to_screen: Transform2D,
	markers_field: PackedVector2Array,
	has_snap: bool,
	snapped_field: Vector2,
	scale: float,
) -> void:
	var arm := 6.0 * scale
	for marker in markers_field:
		var screen_pt := field_to_screen * marker
		var is_active := has_snap and marker.is_equal_approx(snapped_field)
		var color := COLOR_SNAP_PREVIEW if is_active else COLOR_SYMMETRY
		(
			overlay
			. draw_line(
				screen_pt - Vector2(arm, 0.0),
				screen_pt + Vector2(arm, 0.0),
				color,
				1.6 * scale,
				true,
			)
		)
		(
			overlay
			. draw_line(
				screen_pt - Vector2(0.0, arm),
				screen_pt + Vector2(0.0, arm),
				color,
				1.6 * scale,
				true,
			)
		)
		(
			overlay
			. draw_arc(
				screen_pt,
				(9.0 if is_active else 6.5) * scale,
				0.0,
				TAU,
				24,
				color,
				(2.2 if is_active else 1.4) * scale,
				true,
			)
		)


func _draw_edge_snap_preview(
	overlay: Control,
	field_to_screen: Transform2D,
	candidate: FlipperSnapTool.Candidate,
	scale: float,
) -> void:
	if candidate.preview_field_polygon.size() >= 3:
		var poly: PackedVector2Array = field_to_screen * candidate.preview_field_polygon
		overlay.draw_colored_polygon(poly, Color(COLOR_SNAP_PREVIEW, 0.24))
		poly.append(poly[0])
		overlay.draw_polyline(poly, COLOR_SNAP_PREVIEW, 2.4 * scale, true)

	var conn_screen := field_to_screen * candidate.connection_point
	var pivot_screen := field_to_screen * candidate.position
	overlay.draw_circle(conn_screen, 4.5 * scale, COLOR_SNAP_PREVIEW)
	overlay.draw_arc(pivot_screen, 7.0 * scale, 0.0, TAU, 24, COLOR_SNAP_PREVIEW, 2.0 * scale, true)
	overlay.draw_dashed_line(
		conn_screen, pivot_screen, COLOR_SNAP_PREVIEW, 1.5 * scale, 4.0 * scale
	)


func _draw_boundary_edge_highlight(
	overlay: Control,
	boundary: Boundary,
	edge_index: int,
	view: Transform2D,
	edge_color: Color,
	scale: float,
) -> void:
	var count := boundary.vertices.size()
	var curr := boundary.vertices[edge_index]
	var next := boundary.vertices[(edge_index + 1) % count]
	if curr == null or next == null:
		return
	var arc_pts := PackedVector2Array()
	var steps := 20 if absf(curr.bulge) >= PlayfieldGeometry.ARC_EPSILON else 1
	for s in range(steps + 1):
		(
			arc_pts
			. append(
				(
					view
					* (
						EditorGeometry
						. arc_point(
							curr.position,
							next.position,
							curr.bulge,
							float(s) / float(steps),
						)
					)
				)
			)
		)
	overlay.draw_polyline(arc_pts, edge_color, 3.2 * scale, true)


func _draw_circle_handle(
	overlay: Control,
	center: Vector2,
	selected: bool,
	hovered: bool,
	scale: float,
) -> void:
	var fill := COLOR_SELECTED if selected else COLOR_HANDLE_FILL
	if hovered or selected:
		overlay.draw_arc(center, 8.5 * scale, 0.0, TAU, 24, fill, 1.5 * scale, true)
	overlay.draw_circle(center, 6.2 * scale, COLOR_HANDLE_BORDER, true, -1.0, true)
	overlay.draw_circle(center, 4.6 * scale, fill, true, -1.0, true)


func _draw_diamond_handle(
	overlay: Control,
	center: Vector2,
	filled: bool,
	hovered: bool,
	scale: float,
) -> void:
	if hovered:
		overlay.draw_arc(center, 8.5 * scale, 0.0, TAU, 24, COLOR_SELECTED, 1.5 * scale, true)
	var diamond := PackedVector2Array()
	var extent := 5.8 * scale
	for i in 4:
		diamond.append(center + Vector2.from_angle(float(i) * PI * 0.5) * extent)
	var closed := diamond.duplicate()
	closed.append(closed[0])
	overlay.draw_polyline(closed, COLOR_HANDLE_BORDER, 3.0 * scale, true)
	if filled:
		overlay.draw_colored_polygon(diamond, COLOR_SELECTED)
	else:
		overlay.draw_colored_polygon(diamond, COLOR_HANDLE_BORDER)
		overlay.draw_polyline(closed, COLOR_SELECTED, 1.6 * scale, true)
