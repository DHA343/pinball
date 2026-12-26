@tool
extends Node2D
## Lane の左右壁と任意の領域背景を描画する Visual 子ノード。

@export var line_color: Color = Color(0.45, 0.62, 0.68, 0.55):
	set(value):
		line_color = value
		queue_redraw()

@export_range(0.5, 12.0, 0.5, "suffix:px") var line_width: float = 2.5:
	set(value):
		line_width = value
		queue_redraw()

@export var fill_color: Color = Color(0.0, 0.0, 0.0, 0.0):
	set(value):
		fill_color = value
		queue_redraw()

var _lane: Lane


func _enter_tree() -> void:
	_lane = get_parent() as Lane
	if _lane != null:
		_lane.shape_changed.connect(_on_shape_changed)


func _ready() -> void:
	queue_redraw()


func _exit_tree() -> void:
	if _lane != null:
		_lane.shape_changed.disconnect(_on_shape_changed)
	_lane = null


func _draw() -> void:
	if _lane == null or not _lane.is_valid():
		return
	if fill_color.a > 0.0:
		draw_colored_polygon(_lane.get_local_polygon(), fill_color)
	if line_color.a > 0.0:
		for line in _lane.get_wall_polylines():
			draw_polyline(line, line_color, line_width, true)


func _on_shape_changed() -> void:
	queue_redraw()
