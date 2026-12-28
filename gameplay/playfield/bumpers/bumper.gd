@tool
class_name Bumper
extends PlayfieldElement
## 円形衝突形状と最小法線反発速度を保証する反発要素。

signal hit(point: Vector2)

@export_group("Shape")
@export_range(4.0, 120.0, 1.0, "suffix:px") var radius: float = 22.0:
	set(value):
		if is_equal_approx(radius, value):
			return
		radius = value
		_request_editor_rebuild()

@export_group("Physics")
@export_range(0.0, 3600.0, 10.0, "suffix:px/s") var min_rebound_speed: float = 1000.0:
	set(value):
		if is_equal_approx(min_rebound_speed, value):
			return
		min_rebound_speed = value
		_request_editor_rebuild()

@export_group("Feedback")
@export var hit_sound: SoundCue
@export_range(0.0, 2.0, 0.05) var hit_shake: float = 0.35

@onready var _body: ContactBody = $Body


func _ready() -> void:
	_body.contacted.connect(_on_body_contacted)
	super._ready()


func get_contact_body() -> ContactBody:
	return _body


func _on_body_contacted(point: Vector2) -> void:
	if hit_sound != null:
		Sound.request(SoundRequest.new(hit_sound, point, self))
	if hit_shake > 0.0:
		CameraShake.request(hit_shake)
	hit.emit(point)


func _build_element() -> String:
	if not is_finite(radius) or radius <= 0.0:
		return "Radius must be positive."
	if not is_finite(min_rebound_speed) or min_rebound_speed < 0.0:
		return "Minimum rebound speed must be non-negative."

	var circle := CircleShape2D.new()
	circle.radius = radius
	var response := ContactResponse.new()
	response.mode = ContactResponse.Mode.BOUNCE
	response.restitution = 1.0
	response.min_normal_speed = min_rebound_speed
	_body.register_shape(circle, response)
	return ""


func _clear_generated() -> void:
	_body.clear_shapes()
