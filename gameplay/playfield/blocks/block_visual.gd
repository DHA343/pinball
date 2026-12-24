@tool
extends Node2D
## Block が構築した凸ポリゴン群と外周ループを参照して描画する Visual 子ノード。

@export var fill_color: Color = Color(0.16, 0.25, 0.30, 0.85):
	set(value):
		fill_color = value
		queue_redraw()

@export var line_color: Color = Color("#93ced8"):
	set(value):
		line_color = value
		queue_redraw()

@export_range(1.0, 24.0, 0.5, "suffix:px") var line_width: float = 5.0:
	set(value):
		line_width = value
		queue_redraw()

var _block: Block


func _enter_tree() -> void:
	_block = get_parent() as Block
	if _block != null and not _block.geometry_changed.is_connected(_on_geometry_changed):
		_block.geometry_changed.connect(_on_geometry_changed)


func _ready() -> void:
	queue_redraw()


func _exit_tree() -> void:
	if is_instance_valid(_block) and _block.geometry_changed.is_connected(_on_geometry_changed):
		_block.geometry_changed.disconnect(_on_geometry_changed)
	_block = null


func _draw() -> void:
	if _block == null or not _block.is_valid():
		return
	if fill_color.a > 0.0:
		for part in _block.get_convex_polygons():
			if part.size() >= 3:
				draw_colored_polygon(part, fill_color)
	var loop := _block.get_outline_loop()
	if loop.size() >= 2 and line_color.a > 0.0:
		draw_polyline(loop, line_color, line_width, true)


func _on_geometry_changed() -> void:
	queue_redraw()
