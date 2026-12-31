@tool
class_name Bumper
extends PlayfieldElement
## 円形衝突形状を持ち、法線反射と一定速度の押し出しを行う反発要素。

signal hit(point: Vector2)

@export_group("Shape")
@export_range(4.0, 120.0, 1.0, "suffix:px") var radius: float = 22.0:
	set(value):
		if is_equal_approx(radius, value):
			return
		radius = value
		_request_editor_rebuild()

@export_group("Physics")
@export_range(0.0, 1.0, 0.01) var restitution: float = 0.8:
	set(value):
		if is_equal_approx(restitution, value):
			return
		restitution = value
		_request_editor_rebuild()

@export_range(0.0, 2000.0, 10.0, "suffix:px/s") var push_speed: float = 450.0:
	set(value):
		if is_equal_approx(push_speed, value):
			return
		push_speed = value
		_request_editor_rebuild()

@export_group("Feedback")
@export var hit_sound: SoundCue
@export_range(0.0, 2.0, 0.01) var hit_shake: float = 0.35

@onready var _body: ContactBody = $Body


func _on_contact(velocity: BallVelocity, point: Vector2, normal: Vector2) -> void:
	velocity.bounce(normal, restitution)
	velocity.add_velocity(normal * push_speed)
	if hit_sound != null:
		Sound.request(SoundRequest.new(hit_sound, point, self))
	if hit_shake > 0.0:
		CameraShake.request(hit_shake)
	hit.emit(point)


func _build_element() -> String:
	if not is_finite(radius) or radius <= 0.0:
		return "Radius must be positive."
	if not is_finite(restitution) or restitution < 0.0 or restitution > 1.0:
		return "Restitution must be between 0.0 and 1.0."
	if not is_finite(push_speed) or push_speed < 0.0:
		return "Push speed must be non-negative."

	var circle := CircleShape2D.new()
	circle.radius = radius
	_body.register_shape(circle, _on_contact)
	return ""


func _clear_generated() -> void:
	_body.clear_shapes()
