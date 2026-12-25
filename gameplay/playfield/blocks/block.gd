@tool
class_name Block
extends PlayfieldElement
## 頂点列・一律角丸・表面設定・左右反転から凸分割衝突形状を構築する静的ブロック要素。

signal geometry_changed

@export var vertices: PackedVector2Array = PackedVector2Array(
	[
		Vector2(-48.0, -24.0),
		Vector2(48.0, -24.0),
		Vector2(0.0, 48.0),
	]
):
	set(value):
		vertices = value
		if Engine.is_editor_hint() and is_node_ready():
			_rebuild(false)

@export_range(0.0, 256.0, 0.5, "suffix:px") var corner_radius: float = 0.0:
	set(value):
		if is_equal_approx(corner_radius, value):
			return
		corner_radius = value
		if Engine.is_editor_hint() and is_node_ready():
			_rebuild(false)

@export var surface: PlayfieldSurface:
	set(value):
		if surface == value:
			return
		_disconnect_surface()
		surface = value
		if Engine.is_editor_hint() and is_node_ready():
			_connect_surface()
			_rebuild(false)

@export var mirrored: bool = false:
	set(value):
		if mirrored == value:
			return
		mirrored = value
		if Engine.is_editor_hint() and is_node_ready():
			_rebuild(false)

var _fatal_error: String = ""
var _built_valid: bool = false
var _outline_loop: PackedVector2Array
var _outline_polygon: PackedVector2Array
var _convex_polygons: Array[PackedVector2Array] = []


func _ready() -> void:
	if Engine.is_editor_hint():
		set_notify_transform(true)
		_connect_surface()
		_rebuild(false)


func _exit_tree() -> void:
	_disconnect_surface()
	_clear_generated()


func _notification(what: int) -> void:
	if (
		Engine.is_editor_hint()
		and is_node_ready()
		and is_inside_tree()
		and what == NOTIFICATION_TRANSFORM_CHANGED
	):
		update_configuration_warnings()


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if not _fatal_error.is_empty():
		warnings.append(_fatal_error)
	if is_inside_tree() and not PlayfieldGeometry.has_rigid_transform(global_transform):
		warnings.append("Scale or skew is not allowed.")
	return warnings


## 幾何検証を実行し、凸分割した衝突形状・描画データを構築する。
func build() -> void:
	if Engine.is_editor_hint():
		_connect_surface()
	_rebuild(not Engine.is_editor_hint())


## 致命的な幾何エラーや非剛体変換がなく有効に構築されているかを返す。
func is_valid() -> bool:
	if not _built_valid:
		return false
	return not is_inside_tree() or PlayfieldGeometry.has_rigid_transform(global_transform)


## 反転・角丸適用後の閉じた外周ループ（先頭と末尾が一致）を返す。
func get_outline_loop() -> PackedVector2Array:
	return _outline_loop.duplicate()


## 反転・角丸適用後の閉じた外周ポリゴンを返す。
func get_outline_polygon() -> PackedVector2Array:
	return _outline_polygon.duplicate()


## 凸分割済みのポリゴン群を返す。
func get_convex_polygons() -> Array[PackedVector2Array]:
	var copy: Array[PackedVector2Array] = []
	for part in _convex_polygons:
		copy.append(part.duplicate())
	return copy


func _on_surface_changed() -> void:
	if Engine.is_editor_hint() and is_inside_tree():
		_rebuild(false)


func _get_body() -> ContactBody:
	return get_node_or_null("Body") as ContactBody


func _connect_surface() -> void:
	if surface != null and not surface.changed.is_connected(_on_surface_changed):
		surface.changed.connect(_on_surface_changed)


func _disconnect_surface() -> void:
	if is_instance_valid(surface) and surface.changed.is_connected(_on_surface_changed):
		surface.changed.disconnect(_on_surface_changed)


func _clear_generated() -> void:
	var body := _get_body()
	if is_instance_valid(body):
		body.clear_shapes()
	_outline_loop = PackedVector2Array()
	_outline_polygon = PackedVector2Array()
	_convex_polygons.clear()
	_built_valid = false


func _rebuild(log_runtime_issues: bool) -> void:
	_clear_generated()
	_fatal_error = _validate_and_build()

	if log_runtime_issues and not _fatal_error.is_empty():
		push_error(_fatal_error)

	if Engine.is_editor_hint():
		update_configuration_warnings()
	geometry_changed.emit()


func _validate_and_build() -> String:
	if (
		not Engine.is_editor_hint()
		and is_inside_tree()
		and not PlayfieldGeometry.has_rigid_transform(global_transform)
	):
		return "Scale or skew is not allowed."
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

	var body := _get_body()
	if is_instance_valid(body):
		var response := ContactResponse.new()
		response.mode = ContactResponse.Mode.BOUNCE
		response.restitution = surface.restitution
		response.min_normal_speed = surface.min_normal_speed
		body.register_shapes(shapes, response)

	_outline_polygon = normalized_polygon
	_outline_loop = normalized_polygon.duplicate()
	_outline_loop.append(normalized_polygon[0])
	_built_valid = true
	return ""
