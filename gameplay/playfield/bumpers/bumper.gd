@tool
class_name Bumper
extends PlayfieldElement
## 円形衝突形状と最小法線反発速度を保証する反発要素。

signal hit(point: Vector2)
signal shape_changed

const OBSTACLE_SEGMENTS: int = 32
const HIT_SPEED_THRESHOLD: float = 30.0

@export_group("Shape")
@export_range(4.0, 120.0, 1.0, "suffix:px") var radius: float = 22.0:
	set(value):
		if is_equal_approx(radius, value):
			return
		radius = value
		_sync_shape()

@export_group("Physics")
@export_range(0.0, 3600.0, 10.0, "suffix:px/s") var min_rebound_speed: float = 1000.0

var _shape_owner_id: int = -1
var _circle_shape: CircleShape2D


func _ready() -> void:
	if Engine.is_editor_hint():
		_sync_shape()


func _exit_tree() -> void:
	_clear_collision()


## 非保存の円形衝突形状を構築する。
func build() -> void:
	_sync_shape()


## ボール接触時に完全反発と法線下限速度保証を行い、作動イベントを発火する。
func on_ball_contact(
	ball: Ball,
	point: Vector2,
	normal: Vector2,
	incoming_velocity: Vector2,
	_shape_index: int,
) -> void:
	ball.bounce(normal, 1.0)
	ball.ensure_min_normal_speed(normal, min_rebound_speed)
	if -incoming_velocity.dot(normal) > HIT_SPEED_THRESHOLD:
		hit.emit(point)


## ローカル座標系における円近似の静的占有ポリゴンを返す。
func get_static_obstacle_polygons() -> Array[PackedVector2Array]:
	var polygon := PackedVector2Array()
	polygon.resize(OBSTACLE_SEGMENTS)
	for index in OBSTACLE_SEGMENTS:
		var angle := TAU * float(index) / float(OBSTACLE_SEGMENTS)
		polygon[index] = Vector2.RIGHT.rotated(angle) * radius
	return [polygon]


func _clear_collision() -> void:
	if _shape_owner_id != -1:
		if _shape_owner_id in get_shape_owners():
			remove_shape_owner(_shape_owner_id)
		_shape_owner_id = -1
	_circle_shape = null


func _sync_shape() -> void:
	if is_inside_tree():
		if _shape_owner_id == -1 or _shape_owner_id not in get_shape_owners():
			_shape_owner_id = create_shape_owner(self)
			_circle_shape = CircleShape2D.new()
			shape_owner_add_shape(_shape_owner_id, _circle_shape)
		_circle_shape.radius = radius
	shape_changed.emit()
