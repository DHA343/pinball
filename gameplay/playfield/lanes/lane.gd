@tool
class_name Lane
extends PlayfieldElement
## 盤面の領域を広げる一定幅の通路要素。ローカル X 軸を入口、+Y 方向を延長方向とし、左右の壁を構築する。

@export_range(8.0, 1024.0, 1.0, "suffix:px") var width: float = 84.0:
	set(value):
		if is_equal_approx(width, value):
			return
		width = value
		_request_editor_rebuild()

@export_range(8.0, 1024.0, 1.0, "suffix:px") var length: float = 160.0:
	set(value):
		if is_equal_approx(length, value):
			return
		length = value
		_request_editor_rebuild()

@export var surface: PlayfieldSurface:
	set(value):
		if surface == value:
			return
		surface = value
		_request_editor_rebuild(true)

@onready var _body: ContactBody = $Body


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


## ローカル座標系の左右壁ポリライン配列を返す。
func get_wall_polylines() -> Array[PackedVector2Array]:
	var half := width * 0.5
	return [
		PackedVector2Array([Vector2(-half, 0.0), Vector2(-half, length)]),
		PackedVector2Array([Vector2(half, 0.0), Vector2(half, length)]),
	]


func _on_surface_contact(
	velocity: BallVelocity,
	_point: Vector2,
	normal: Vector2,
	edge_restitution: float,
) -> void:
	velocity.bounce(normal, edge_restitution)


func _build_element() -> String:
	if not is_finite(width) or width <= PlayfieldGeometry.EPSILON:
		return "Width must be positive."
	if not is_finite(length) or length <= PlayfieldGeometry.EPSILON:
		return "Length must be positive."
	if surface == null:
		return "Surface is required."
	if not surface.is_valid():
		return "Surface has invalid values."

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
	_body.register_shape(shape, _on_surface_contact.bind(surface.restitution))
	return ""


func _clear_generated() -> void:
	_body.clear_shapes()


func _get_watched_resources() -> Array[Resource]:
	return [surface]
