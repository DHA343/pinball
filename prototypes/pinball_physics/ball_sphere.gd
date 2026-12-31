## 2点間移動ベクトルから球体の転がり回転を積算して簡易描画するノード。
extends Node2D

const _MARKERS: Array[Vector3] = [
	Vector3(1.0, 0.0, 0.0),
	Vector3(-1.0, 0.0, 0.0),
	Vector3(0.0, 1.0, 0.0),
	Vector3(0.0, -1.0, 0.0),
	Vector3(0.0, 0.0, 1.0),
	Vector3(0.0, 0.0, -1.0),
]

@export_range(8.0, 64.0, 1.0, "suffix:px") var radius: float = 24.0

var _previous_orientation: Quaternion = Quaternion.IDENTITY
var _current_orientation: Quaternion = Quaternion.IDENTITY
var _display_orientation: Quaternion = Quaternion.IDENTITY


func _draw() -> void:
	draw_circle(Vector2.ZERO, radius, Color(0.86, 0.90, 0.95))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 32, Color(0.18, 0.24, 0.32), 2.5, true)

	# 視線側半球（z < 0）にある基準点だけを描画し、転がり方向を視認できるようにする。
	for i in range(_MARKERS.size()):
		var rotated := _display_orientation * _MARKERS[i]
		if rotated.z >= 0.0:
			continue
		var screen_pos := Vector2(rotated.x, rotated.y) * (radius * 0.85)
		var dot_radius := lerpf(2.0, 5.5, -rotated.z)
		var dot_color := Color(0.95, 0.35, 0.25) if i < 2 else Color(0.18, 0.32, 0.55)
		draw_circle(screen_pos, dot_radius, dot_color)


## 1物理ステップの2点間変位ベクトルから転がり回転を積算する。
func roll(displacement: Vector2) -> void:
	_previous_orientation = _current_orientation
	if displacement.is_zero_approx():
		return

	var roll_axis := Vector3(displacement.y, -displacement.x, 0.0).normalized()
	var roll_angle := displacement.length() / radius
	var step_rot := Quaternion(roll_axis, roll_angle)
	_current_orientation = (step_rot * _current_orientation).normalized()


func update_display(fraction: float) -> void:
	_display_orientation = _previous_orientation.slerp(_current_orientation, fraction)
	queue_redraw()


func reset() -> void:
	_previous_orientation = Quaternion.IDENTITY
	_current_orientation = Quaternion.IDENTITY
	_display_orientation = Quaternion.IDENTITY
	queue_redraw()
