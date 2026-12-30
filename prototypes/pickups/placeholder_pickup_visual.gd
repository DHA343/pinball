@tool
class_name PlaceholderPickupVisual
extends Node2D

@export_range(2.0, 64.0, 0.5, "suffix:px") var radius: float = 8.0:
	set(value):
		if is_equal_approx(radius, value):
			return
		radius = value
		queue_redraw()

@export var fill_color: Color = Color(1.0, 0.86, 0.32, 1.0):
	set(value):
		if fill_color == value:
			return
		fill_color = value
		queue_redraw()

@export var outline_color: Color = Color(1.0, 0.96, 0.78, 1.0):
	set(value):
		if outline_color == value:
			return
		outline_color = value
		queue_redraw()

@export_range(0.0, 8.0, 0.5, "suffix:px") var outline_width: float = 1.5:
	set(value):
		if is_equal_approx(outline_width, value):
			return
		outline_width = value
		queue_redraw()


func _draw() -> void:
	draw_circle(Vector2.ZERO, radius, fill_color, true, -1.0, true)
	if outline_width > 0.0:
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 24, outline_color, outline_width, true)
