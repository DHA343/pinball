@tool
extends Node2D

@export_range(2.0, 64.0, 0.5, "suffix:px") var radius: float = 8.0:
	set(value):
		radius = value
		queue_redraw()
@export var tint: Color = Color("#62edc4"):
	set(value):
		tint = value
		queue_redraw()


func _draw() -> void:
	if tint.a <= 0.0:
		return
	var thickness := radius * 0.16
	draw_arc(Vector2.ZERO, radius + thickness * 0.6, 0.0, TAU, 40, tint, thickness)
