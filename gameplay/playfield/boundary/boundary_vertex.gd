@tool
class_name BoundaryVertex
extends Resource
## Boundary の1頂点と次の頂点へ向かう1辺の設定を保持するリソース。

@export var position: Vector2 = Vector2.ZERO:
	set(value):
		if position.is_equal_approx(value):
			return
		position = value
		emit_changed()

@export_range(0.0, 512.0, 0.5, "suffix:px") var corner_radius: float = 0.0:
	set(value):
		if is_equal_approx(corner_radius, value):
			return
		corner_radius = value
		emit_changed()

@export_range(-1.0, 1.0, 0.001) var bulge: float = 0.0:
	set(value):
		if is_equal_approx(bulge, value):
			return
		bulge = value
		emit_changed()

@export var open: bool = false:
	set(value):
		if open == value:
			return
		open = value
		emit_changed()

@export var surface: PlayfieldSurface:
	set(value):
		if surface == value:
			return
		surface = value
		emit_changed()
