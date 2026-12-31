## 反射後に法線方向へ一定速度を加算するバンパー。
extends Node2D

signal hit(point: Vector2)

const BallVelocityScript = preload("ball_velocity.gd")
const ContactBodyScript = preload("contact_body.gd")

const _FLASH_DURATION: float = 0.14

@export_range(12.0, 120.0, 1.0, "suffix:px") var radius: float = 40.0
@export_range(0.0, 2.0, 0.01) var restitution: float = 0.8
## 法線反射のあとに法線方向へ加算する押し出し速度。
@export_range(0.0, 2000.0, 10.0, "suffix:px/s") var push_speed: float = 450.0

var _flash_time: float = 0.0

@onready var _contact_body: ContactBodyScript = $ContactBody


func _ready() -> void:
	_rebuild_shape()


func _process(delta: float) -> void:
	if _flash_time <= 0.0:
		return

	_flash_time = maxf(_flash_time - delta, 0.0)
	queue_redraw()


func _draw() -> void:
	var ratio := _flash_time / _FLASH_DURATION
	var draw_radius := radius * (1.0 + 0.12 * ratio)
	var fill_color := Color(0.82, 0.28, 0.36).lerp(Color(1.0, 0.92, 0.55), ratio)
	var rim_color := Color(1.0, 0.72, 0.68).lerp(Color.WHITE, ratio)
	draw_circle(Vector2.ZERO, draw_radius, fill_color)
	draw_arc(Vector2.ZERO, draw_radius, 0.0, TAU, 32, rim_color, 3.0, true)
	draw_circle(Vector2.ZERO, draw_radius * 0.45, rim_color * Color(1.0, 1.0, 1.0, 0.35))


func _rebuild_shape() -> void:
	_contact_body.clear_shapes()
	var shape := CircleShape2D.new()
	shape.radius = radius
	_contact_body.register_shape(shape, _on_contact)
	queue_redraw()


func _on_contact(velocity: BallVelocityScript, point: Vector2, normal: Vector2) -> void:
	velocity.bounce(normal, restitution)
	velocity.add_velocity(normal * push_speed)
	_flash_time = _FLASH_DURATION
	queue_redraw()
	hit.emit(point)
