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
	if _lane != null and not _lane.geometry_changed.is_connected(_on_geometry_changed):
		_lane.geometry_changed.connect(_on_geometry_changed)


func _ready() -> void:
	queue_redraw()


func _exit_tree() -> void:
	if is_instance_valid(_lane) and _lane.geometry_changed.is_connected(_on_geometry_changed):
		_lane.geometry_changed.disconnect(_on_geometry_changed)
	_lane = null


func _draw() -> void:
	if _lane == null or not _lane.is_valid():
		return
	if fill_color.a > 0.0:
		var poly := _lane.get_local_polygon()
		if poly.size() >= 3:
			draw_colored_polygon(poly, fill_color)
	if line_color.a > 0.0:
		for line in _lane.get_wall_polylines():
			if line.size() >= 2:
				draw_polyline(line, line_color, line_width, true)


func _on_geometry_changed() -> void:
	queue_redraw()
