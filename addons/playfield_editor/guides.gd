@tool
extends RefCounted

enum Handle {
	CIRCLE,
	DIAMOND,
	SQUARE,
}

const Boundary = preload("res://gameplay/playfield/boundary/playfield_boundary.gd")
const Wall = preload("res://gameplay/playfield/walls/wall.gd")
const Flipper = preload("res://gameplay/playfield/flippers/flipper.gd")
const Bumper = preload("res://gameplay/playfield/bumpers/bumper.gd")

const POINT := Color("#f5f6f7")
const ACTIVE := Color("#ffda62")
const BORDER := Color("#171a20")
const TARGET := Color("#b3c1cd")
const AXIS := Color(0.78, 0.84, 0.91, 0.65)
const KINDS := ["Wall", "Passage", "Gap", "Flipper"]
const SECTION_COLORS := [Color("#78b6ca"), Color("#64e4a4"), Color("#efac70"), Color("#f7adf3")]
const COLORS := {
	"Boundary": Color("#78b6ca"),
	"Wall": Color("#546f7a"),
	"Flipper": Color("#897550"),
	"Bumper": Color("#52785f"),
}


static func projection(item: Node2D) -> Transform2D:
	var view := EditorInterface.get_editor_viewport_2d().global_canvas_transform
	return view * item.get_global_transform_with_canvas()


static func wall(overlay: Control, node: Wall, edge: int) -> void:
	var view := projection(node)
	var outline := node.outline
	var trims := outline.corner_trims(node.closed)
	var tint := Color(TARGET, 0.55)
	for index in outline.edge_count(node.closed):
		var next := (index + 1) % outline.points.size()
		var a := outline.points[index]
		var b := outline.points[next]
		var direction := a.direction_to(b)
		if trims[index] > 0:
			overlay.draw_dashed_line(view * a, view * (a + direction * trims[index]), tint, 1, 4)
		if trims[next] > 0:
			overlay.draw_dashed_line(view * b, view * (b - direction * trims[next]), tint, 1, 4)
		if edge == index and outline.bulges[index] != 0:
			overlay.draw_dashed_line(view * a, view * b, tint, 1, 5)


static func sweep(overlay: Control, node: Flipper) -> void:
	if node.travel <= 0 or node.polygon.size() < 3:
		return
	var view := projection(node)
	var pivot := node.pivot()
	var angle := deg_to_rad(node.travel) * node.direction
	var tip := node.polygon[0]
	for point in node.polygon:
		if point.distance_squared_to(pivot) > tip.distance_squared_to(pivot):
			tip = point
	var scale := EditorInterface.get_editor_scale()
	var tint := Color(TARGET, 0.62)
	var pose := view * _rotated(node.polygon, pivot, angle)
	var dash := 9.0 * scale
	var period := dash + 5.0 * scale
	var phase := 0.0
	# 短い辺が連続する先端でも破線の周期を保つ。
	for i in pose.size():
		phase = _dashes(overlay, pose[i - 1], pose[i], tint, scale, dash, period, phase)
	var arm := tip - pivot
	var arc_length := absf(angle) * arm.length() * maxf(view.x.length(), view.y.length())
	# 両端に短い線を置き、間隔を円弧の長さに合わせて均等にする。
	var count := maxi(1, roundi((arc_length - 4.0 * scale) / (16.0 * scale)) + 1)
	var span := 4.0 * scale / arc_length if count > 1 else 1.0
	for i in count:
		var t := (1.0 - span) * i / maxi(1, count - 1)
		var start := pivot + arm.rotated(angle * t)
		var end := pivot + arm.rotated(angle * (t + span))
		overlay.draw_line(view * start, view * end, tint, scale, true)


static func pivot_mark(overlay: Control, node: Flipper) -> void:
	var scale := EditorInterface.get_editor_scale()
	var center := projection(node) * node.pivot()
	overlay.draw_arc(center, 5 * scale, 0, TAU, 24, TARGET, 1.5 * scale, true)
	overlay.draw_circle(center, 1.8 * scale, TARGET)


static func flipper_handles(node: Flipper) -> Dictionary:
	var side := -1.0 if node.body_above_edge else 1.0
	return {
		&"length": Vector2(node.length, 0),
		&"root_diameter": Vector2(0, node.root_diameter * side),
		&"tip_diameter": Vector2(node.length, node.tip_diameter * side),
	}


static func axes(overlay: Control, view: Transform2D) -> void:
	if absf(view.determinant()) < 0.000001:
		return
	var bounds := view.affine_inverse() * Rect2(Vector2.ZERO, overlay.size)
	for dim in 2:
		_ticks(overlay, view, bounds, dim)


static func _ticks(overlay: Control, view: Transform2D, bounds: Rect2, dim: int) -> void:
	var unit := view[dim]
	var normal := Vector2.DOWN if dim == 0 else Vector2.RIGHT
	var low := bounds.position[dim]
	var high := bounds.end[dim]
	var origin := view.origin
	var scale := EditorInterface.get_editor_scale()
	var font := overlay.get_theme_default_font()
	var size := roundi(11 * scale)
	var digits := str(ceili(maxf(absf(low), absf(high)))).length()
	var label_width := (
		font.get_string_size("-" + "0".repeat(digits + 2), HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	)
	var spacing := maxf(72 * scale, label_width)
	var step := 1.0
	while step * unit.length() < spacing:
		if step * 2 * unit.length() >= spacing:
			step *= 2
		elif step * 5 * unit.length() >= spacing:
			step *= 5
		else:
			step *= 10
	overlay.draw_line(origin + low * unit, origin + high * unit, AXIS, 1.2 * scale, true)
	for index in range(ceili(low / step), floori(high / step) + 1):
		if index == 0 and dim == 1:
			continue
		var point := origin + index * step * unit
		var tick := normal * 4 * scale
		overlay.draw_line(point - tick, point + tick, AXIS, scale, true)
		var offset := Vector2(7, 15) if dim == 0 else Vector2(7, 4)
		overlay.draw_string(
			font, point + offset * scale, str(roundi(index * step)), 0, -1, size, AXIS
		)


static func area(overlay: Control, boundary: Boundary, view: Transform2D) -> void:
	var polygon := boundary.play_area()
	if polygon.size() >= 3 and view.is_finite() and not is_zero_approx(view.determinant()):
		overlay.draw_colored_polygon(view * polygon, Color("#5cb9d00e"))


static func _boundary(overlay: Control, node: Boundary, view: Transform2D, selected: bool) -> void:
	if node.line.size() < 2:
		return
	var line := view * node.line
	if not node.problem.is_empty():
		overlay.draw_polyline(line, Color("#ff6060"), 3.0, true)
		return
	var half: Dictionary = node.get_meta(&"_playfield_half", {})
	var phase := 0.0
	var previous := -1
	for i in node.contour.sources.size():
		var edge := node.contour.sources[i]
		var kind := node.outline.kind(edge)
		var color: Color = SECTION_COLORS[kind]
		if selected:
			color = color.lightened(0.25)
			if (
				half
				and edge >= half.outline.points.size() - int(half.last)
				and (half.first or edge != node.outline.points.size() - 1)
			):
				color.a = 0.5
		if kind == 0 or kind == Boundary.Outline.Kind.FLIPPER:
			overlay.draw_line(line[i], line[i + 1], color, 2.5, true)
		else:
			if previous != edge:
				phase = 0.0
			var dash := 7.0 if kind == 1 else 4.0
			phase = _dashes(overlay, line[i], line[i + 1], color, 2.5, dash, dash * 2, phase)
			previous = edge


static func _dashes(
	overlay: Control,
	start: Vector2,
	end: Vector2,
	color: Color,
	width: float,
	dash: float,
	period: float,
	phase: float
) -> float:
	var length := start.distance_to(end)
	var direction := start.direction_to(end)
	var offset := -phase
	while offset < length:
		if offset + dash > 0.0:
			overlay.draw_line(
				start + direction * maxf(0, offset),
				start + direction * minf(length, offset + dash),
				color,
				width,
				true
			)
		offset += period
	return fposmod(phase + length, period)


static func shape(overlay: Control, item: Node2D, view: Transform2D, color: Color) -> void:
	if item is Boundary:
		_boundary(overlay, item, view, color == TARGET)
		return
	if item is Wall:
		if item.line.size() > 1:
			overlay.draw_polyline(view * item.line, color, 2.5, true)
		return
	var points := PackedVector2Array()
	if item is Flipper:
		points = view * item.polygon
	elif item is Bumper:
		for index in 64:
			points.append(view * (Vector2.from_angle(TAU * index / 64.0) * item.radius))
	if points.size() >= 3:
		overlay.draw_colored_polygon(points, Color(color, 0.22))
		_outline(overlay, points, color, 2.0)


static func anchor(overlay: Control, point: Vector2, color := TARGET) -> void:
	for axis in [Vector2.RIGHT, Vector2.DOWN]:
		var arm: Vector2 = axis * 6 * EditorInterface.get_editor_scale()
		overlay.draw_line(point - arm, point + arm, color, 1.5, true)


static func handle(
	overlay: Control, point: Vector2, style: Handle, solid: bool, selected: bool, highlight: bool
) -> void:
	var scale := EditorInterface.get_editor_scale()
	var color := ACTIVE if selected else POINT
	var radius := 5.0 if solid else 6.0
	if highlight:
		overlay.draw_arc(point, 9 * scale, 0, TAU, 32, color, 1.5 * scale, true)
	if style == Handle.CIRCLE:
		var outer := radius + 1.5 if solid else radius
		overlay.draw_circle(point, outer * scale, BORDER, solid, -1 if solid else 4 * scale, true)
		overlay.draw_circle(point, radius * scale, color, solid, -1 if solid else 1.5 * scale, true)
		return
	var offset := PI * 0.25 if style == Handle.SQUARE else 0.0
	var polygon := PackedVector2Array()
	for index in 4:
		polygon.append(point + Vector2.from_angle(offset + index * PI * 0.5) * 6.5 * scale)
	_outline(overlay, polygon, BORDER, 3.0 * scale)
	if solid:
		overlay.draw_colored_polygon(polygon, color)
	else:
		_outline(overlay, polygon, color, 1.5 * scale)


static func _rotated(
	polygon: PackedVector2Array, pivot: Vector2, angle: float
) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in polygon:
		result.append(pivot + (point - pivot).rotated(angle))
	return result


static func _outline(
	overlay: Control, points: PackedVector2Array, color: Color, width := 1.5
) -> void:
	if points.size() < 2:
		return
	points = points.duplicate()
	points.append(points[0])
	overlay.draw_polyline(points, color, width, true)
