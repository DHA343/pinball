@tool
extends Node2D

@export var full_health_color: Color = Color(0.2, 0.7, 1.0):
	set(value):
		full_health_color = value
		queue_redraw()
@export var low_health_color: Color = Color(1.0, 0.3, 0.3):
	set(value):
		low_health_color = value
		queue_redraw()
@export_range(1.0, 2.0, 0.05) var spawn_peak: float = 1.3
@export_range(0.0, 1.0, 0.05) var hit_scale_pull: float = 0.25
@export_range(10.0, 500.0, 10.0) var spring_stiffness: float = 200.0
@export_range(0.0, 40.0, 1.0) var spring_damping: float = 10.0

var radius: float = 30.0:
	set(value):
		radius = value
		queue_redraw()
var health_ratio: float = 1.0:
	set(value):
		health_ratio = clampf(value, 0.0, 1.0)
		queue_redraw()

var _scale_factor: float = 1.0
var _spring_velocity: float = 0.0


func _draw() -> void:
	draw_circle(
		Vector2.UP * radius,
		radius * _scale_factor,
		low_health_color.lerp(full_health_color, health_ratio),
	)


func reset(editor_hint: bool) -> void:
	_scale_factor = 1.0 if editor_hint else 0.1
	_spring_velocity = 0.0
	queue_redraw()


func advance(delta: float, spawn_elapsed: float, grow_duration: float) -> void:
	if spawn_elapsed < grow_duration:
		var ratio := clampf(spawn_elapsed / grow_duration, 0.0, 1.0)
		_scale_factor = lerpf(0.1, spawn_peak, 1.0 - (1.0 - ratio) * (1.0 - ratio))
	else:
		_spring_velocity += (
			(-spring_stiffness * (_scale_factor - 1.0) - spring_damping * _spring_velocity) * delta
		)
		_spring_velocity = clampf(_spring_velocity, -10.0, 10.0)
		_scale_factor += _spring_velocity * delta
	queue_redraw()


func play_hit() -> void:
	_scale_factor = 1.0 + hit_scale_pull
	_spring_velocity = 0.0
	queue_redraw()
