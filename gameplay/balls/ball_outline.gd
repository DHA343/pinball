@tool
extends Node2D
## 親 Visual と Ball の設定値を参照して輪郭リングを描画するノード。

var radius: float = 24.0:
	set(value):
		radius = value
		queue_redraw()

var tint: Color = Color("#62edc4"):
	set(value):
		tint = value
		queue_redraw()


func _draw() -> void:
	if tint.a <= 0.0 or radius <= 0.0:
		return
	var thickness := radius * 0.16
	draw_arc(Vector2.ZERO, radius + thickness * 0.6, 0.0, TAU, 40, tint, thickness)
