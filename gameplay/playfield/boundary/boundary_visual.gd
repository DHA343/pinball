@tool
extends Node2D
## Boundary が構築した壁ポリライン群を参照して外周壁を描画する Visual 子ノード。

@export var line_color: Color = Color("#93ced8"):
	set(value):
		line_color = value
		queue_redraw()

@export_range(1.0, 24.0, 0.5, "suffix:px") var line_width: float = 5.0:
	set(value):
		line_width = value
		queue_redraw()

var _boundary: Boundary


func _enter_tree() -> void:
	_boundary = get_parent() as Boundary
	if _boundary != null and not _boundary.geometry_changed.is_connected(_on_geometry_changed):
		_boundary.geometry_changed.connect(_on_geometry_changed)


func _ready() -> void:
	queue_redraw()


func _exit_tree() -> void:
	if (
		is_instance_valid(_boundary)
		and _boundary.geometry_changed.is_connected(_on_geometry_changed)
	):
		_boundary.geometry_changed.disconnect(_on_geometry_changed)
	_boundary = null


func _draw() -> void:
	if _boundary == null or not _boundary.is_valid():
		return
	for line in _boundary.get_wall_polylines():
		if line.size() >= 2:
			draw_polyline(line, line_color, line_width, true)


func _on_geometry_changed() -> void:
	queue_redraw()
