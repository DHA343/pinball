class_name BallVelocity
extends RefCounted
## ボールの速度を保持し、最大速度制限を一元適用する操作窓口。

var _velocity: Vector2 = Vector2.ZERO
var _max_speed: float = 0.0


func _init(max_speed: float, initial_velocity: Vector2 = Vector2.ZERO) -> void:
	assert(max_speed > 0.0, "max_speed must be positive.")
	_max_speed = max_speed
	_velocity = initial_velocity
	_clamp_speed()


func get_velocity() -> Vector2:
	return _velocity


## 法線方向へ反発係数に従って反射する。表面速度がある場合は相対速度で計算する。
func bounce(
	normal: Vector2,
	restitution: float,
	surface_velocity: Vector2 = Vector2.ZERO,
) -> void:
	assert(normal.length_squared() > 0.0, "normal must be non-zero.")
	var unit_normal := normal.normalized()
	var relative_velocity := _velocity - surface_velocity
	var normal_speed := relative_velocity.dot(unit_normal)
	if normal_speed >= 0.0:
		return

	_velocity -= (1.0 + restitution) * normal_speed * unit_normal
	_clamp_speed()


func add_velocity(delta_velocity: Vector2) -> void:
	_velocity += delta_velocity
	_clamp_speed()


func _clamp_speed() -> void:
	_velocity = _velocity.limit_length(_max_speed)
