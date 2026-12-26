@tool
class_name Block
extends PlayfieldElement
## 頂点列・一律角丸・表面設定・左右反転から凸分割衝突形状を構築する静的ブロック要素。

@export var vertices: PackedVector2Array = PackedVector2Array(
	[
		Vector2(-48.0, -24.0),
		Vector2(48.0, -24.0),
		Vector2(0.0, 48.0),
	]
):
	set(value):
		vertices = value
		_request_editor_rebuild()

@export_range(0.0, 256.0, 0.5, "suffix:px") var corner_radius: float = 0.0:
	set(value):
		if is_equal_approx(corner_radius, value):
			return
		corner_radius = value
		_request_editor_rebuild()

@export var surface: PlayfieldSurface:
	set(value):
		if surface == value:
			return
		surface = value
		_request_editor_rebuild(true)

@export var mirrored: bool = false:
	set(value):
		if mirrored == value:
			return
		mirrored = value
		_request_editor_rebuild()

var _outline_loop: PackedVector2Array
var _convex_polygons: Array[PackedVector2Array] = []

@onready var _body: ContactBody = $Body


func get_contact_body() -> ContactBody:
	return _body


## 反転・角丸適用後の閉じた外周ループ（先頭と末尾が一致）を返す。
func get_outline_loop() -> PackedVector2Array:
	return _outline_loop.duplicate()


func get_convex_polygons() -> Array[PackedVector2Array]:
	var copy: Array[PackedVector2Array] = []
	for part in _convex_polygons:
		copy.append(part.duplicate())
	return copy


func _build_element() -> String:
	if surface == null:
		return "Surface is required."
	if not surface.is_valid():
		return "Surface has invalid values."
	if not is_finite(corner_radius) or corner_radius < 0.0:
		return "Corner radius must be non-negative."

	var count := vertices.size()
	if count < 3:
		return "At least 3 vertices are required."

	var working := PackedVector2Array()
	working.resize(count)
	for i in count:
		var point := vertices[i]
		if not point.is_finite():
			return "Vertex position must be finite."
		working[i] = Vector2(-point.x, point.y) if mirrored else point

	for i in count:
		if working[i].distance_to(working[(i + 1) % count]) <= PlayfieldGeometry.EPSILON:
			return "Zero-length edge is not allowed."

	working = PlayfieldGeometry.normalize_clockwise(working)

	var radii := PackedFloat32Array()
	radii.resize(count)
	radii.fill(corner_radius)

	var bulges := PackedFloat32Array()
	bulges.resize(count)
	bulges.fill(0.0)

	var roundable: Array[bool] = []
	roundable.resize(count)
	for i in count:
		var prev := posmod(i - 1, count)
		var next := (i + 1) % count
		roundable[i] = (
			corner_radius > 0.0
			and PlayfieldGeometry.has_valid_corner_angle(working[prev], working[i], working[next])
		)

	var tess := PlayfieldGeometry.tessellate_closed(working, radii, bulges, roundable)
	var loop_error := PlayfieldGeometry.validate_closed_loop(tess.loop)
	if not loop_error.is_empty():
		return loop_error

	var normalized_polygon := PlayfieldGeometry.normalize_clockwise(tess.polygon)
	var convex_parts := Geometry2D.decompose_polygon_in_convex(normalized_polygon)
	if convex_parts.is_empty():
		return "Convex polygon decomposition failed."
	for part in convex_parts:
		if part.size() < 3:
			return "Convex polygon decomposition produced a degenerate shape."

	var shapes: Array[Shape2D] = []
	for part in convex_parts:
		var clean_part := PlayfieldGeometry.normalize_clockwise(part)
		var shape := ConvexPolygonShape2D.new()
		shape.points = clean_part
		shapes.append(shape)
		_convex_polygons.append(clean_part)

	_body.register_shapes(shapes, surface.create_contact_response())
	_outline_loop = normalized_polygon.duplicate()
	_outline_loop.append(normalized_polygon[0])
	return ""


func _clear_generated() -> void:
	_body.clear_shapes()
	_outline_loop = PackedVector2Array()
	_convex_polygons.clear()


func _get_watched_resources() -> Array[Resource]:
	return [surface]
