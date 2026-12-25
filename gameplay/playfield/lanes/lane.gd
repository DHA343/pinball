@tool
class_name Lane
extends PlayfieldElement
## 盤面の領域を広げる一定幅の通路要素。ローカル X 軸を入口、+Y 方向を延長方向とし、左右の壁を構築する。

signal geometry_changed

const DEFAULT_SURFACE = preload("res://gameplay/playfield/default_surface.tres")

@export_range(8.0, 1024.0, 1.0, "suffix:px") var width: float = 84.0:
	set(value):
		if is_equal_approx(width, value):
			return
		width = value
		if Engine.is_editor_hint() and is_node_ready():
			_rebuild(false)

@export_range(8.0, 1024.0, 1.0, "suffix:px") var length: float = 160.0:
	set(value):
		if is_equal_approx(length, value):
			return
		length = value
		if Engine.is_editor_hint() and is_node_ready():
			_rebuild(false)

@export var surface: PlayfieldSurface = DEFAULT_SURFACE:
	set(value):
		if surface == value:
			return
		surface = value
		if Engine.is_editor_hint() and is_node_ready():
			_watch_surface()
			_rebuild(false)

var _fatal_error: String = ""
var _built_valid: bool = false
var _watched_surface: PlayfieldSurface


func _ready() -> void:
	if Engine.is_editor_hint():
		set_notify_transform(true)
		_watch_surface()
		_rebuild(false)


func _exit_tree() -> void:
	_unwatch_surface()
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
	if is_inside_tree() and not PlayfieldGeometry.has_rigid_transform(global_transform):
		warnings.append("Scale or skew is not allowed.")
	if not _fatal_error.is_empty():
		warnings.append(_fatal_error)
	return warnings


## パラメータを検証し、左右壁の衝突形状を構築する。
func build() -> void:
	if Engine.is_editor_hint():
		_watch_surface()
	_rebuild(not Engine.is_editor_hint())


## パラメータと剛体変換が有効であるかを返す。
func is_valid() -> bool:
	if not _built_valid:
		return false
	return not is_inside_tree() or PlayfieldGeometry.has_rigid_transform(global_transform)


## ローカル座標系の矩形ポリゴン（時計回り）を返す。
func get_local_polygon() -> PackedVector2Array:
	var half := width * 0.5
	return PackedVector2Array(
		[
			Vector2(-half, 0.0),
			Vector2(half, 0.0),
			Vector2(half, length),
			Vector2(-half, length),
		]
	)


## ワールド座標系の矩形ポリゴン（時計回り）を返す。
func get_world_polygon() -> PackedVector2Array:
	return PlayfieldGeometry.normalize_clockwise(global_transform * get_local_polygon())


## ローカル座標系の左右壁ポリライン配列を返す。
func get_wall_polylines() -> Array[PackedVector2Array]:
	var half := width * 0.5
	return [
		PackedVector2Array([Vector2(-half, 0.0), Vector2(-half, length)]),
		PackedVector2Array([Vector2(half, 0.0), Vector2(half, length)]),
	]


func _on_surface_changed() -> void:
	if Engine.is_editor_hint() and is_node_ready():
		_rebuild(false)


func _get_body() -> ContactBody:
	return get_node_or_null("Body") as ContactBody


func _rebuild(report_runtime_errors: bool) -> void:
	_clear_generated()
	_fatal_error = _validate_inputs()
	if _fatal_error.is_empty():
		_build_collision_shapes()
		_built_valid = true
	else:
		_built_valid = false
		if report_runtime_errors:
			push_error(_fatal_error)

	if Engine.is_editor_hint():
		update_configuration_warnings()
	geometry_changed.emit()


func _validate_inputs() -> String:
	if (
		not Engine.is_editor_hint()
		and is_inside_tree()
		and not PlayfieldGeometry.has_rigid_transform(global_transform)
	):
		return "Scale or skew is not allowed."
	if not is_finite(width) or width <= PlayfieldGeometry.EPSILON:
		return "Width must be positive."
	if not is_finite(length) or length <= PlayfieldGeometry.EPSILON:
		return "Length must be positive."
	if surface == null:
		return "Surface is required."
	if not surface.is_valid():
		return "Surface has invalid values."
	return ""


func _build_collision_shapes() -> void:
	var body := _get_body()
	if not is_instance_valid(body):
		return

	var half := width * 0.5
	var shape := ConcavePolygonShape2D.new()
	shape.segments = PackedVector2Array(
		[
			Vector2(-half, 0.0),
			Vector2(-half, length),
			Vector2(half, 0.0),
			Vector2(half, length),
		]
	)
	var response := ContactResponse.new()
	response.mode = ContactResponse.Mode.BOUNCE
	response.restitution = surface.restitution
	response.min_normal_speed = surface.min_normal_speed
	body.register_shape(shape, response)


func _clear_generated() -> void:
	var body := _get_body()
	if is_instance_valid(body):
		body.clear_shapes()


func _watch_surface() -> void:
	_unwatch_surface()
	if surface != null and not surface.changed.is_connected(_on_surface_changed):
		surface.changed.connect(_on_surface_changed)
		_watched_surface = surface


func _unwatch_surface() -> void:
	if _watched_surface != null and _watched_surface.changed.is_connected(_on_surface_changed):
		_watched_surface.changed.disconnect(_on_surface_changed)
	_watched_surface = null
