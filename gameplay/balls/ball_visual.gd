@tool
extends Node2D

const MAX_ROLL_SPEED: float = 36.0

@export_range(2.0, 64.0, 0.5, "suffix:px") var radius: float = 8.0:
	set(value):
		radius = value
		queue_redraw()
## ノックバック有効時に差し替える本体色。アルファが 0 のときは色を差し替えない。
@export var knockback_color: Color = Color.TRANSPARENT

var _orientation: Quaternion = Quaternion.IDENTITY
var _segments: PackedVector2Array
var _distance: float
var _knockback_color_active: bool
var _base_body_color: Color

@onready var _surface: ShaderMaterial = material


func _draw() -> void:
	var extent := Vector2.ONE * radius
	draw_rect(Rect2(-extent, extent * 2.0), Color.WHITE)


func record_travel(start: Vector2, end: Vector2, _start_time: float, _end_time: float) -> void:
	var travel := end - start
	_segments.append(travel)
	_distance += travel.length()


func finish_step(delta: float) -> void:
	if _segments.is_empty():
		return
	var factor := minf(1.0, radius * MAX_ROLL_SPEED * delta / _distance)
	for travel in _segments:
		var distance := travel.length()
		# カメラ座標系では +Z が視点側を向き、画面の +Y は 3D の -Y を向く。
		var axis := Vector3(travel.y, travel.x, 0.0) / distance
		var angle := distance / radius * factor
		_orientation = (Quaternion(axis, angle) * _orientation).normalized()
	_segments.clear()
	_distance = 0.0
	_update_surface_basis()


func reset_roll() -> void:
	_segments.clear()
	_distance = 0.0
	_orientation = Quaternion.IDENTITY
	_update_surface_basis()
	set_knockback_active(false)


func set_knockback_active(active: bool) -> void:
	var show_knockback_color := active and knockback_color.a > 0.0
	if show_knockback_color == _knockback_color_active:
		return
	if show_knockback_color:
		_base_body_color = _surface.get_shader_parameter(&"body_color")
	_surface.set_shader_parameter(
		&"body_color", knockback_color if show_knockback_color else _base_body_color
	)
	_knockback_color_active = show_knockback_color


func _update_surface_basis() -> void:
	_surface.set_shader_parameter(&"surface_basis", Basis(_orientation).transposed())
