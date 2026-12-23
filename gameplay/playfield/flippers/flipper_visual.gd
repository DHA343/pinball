@tool
extends Node2D

var polygon: PackedVector2Array:
	set(value):
		polygon = value
		queue_redraw()
var color: Color = Color("#edb66f"):
	set(value):
		color = value
		queue_redraw()


func _draw() -> void:
	if not polygon.is_empty():
		draw_colored_polygon(polygon, color)
