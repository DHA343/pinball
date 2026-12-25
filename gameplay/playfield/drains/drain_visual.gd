@tool
extends Node2D
## エディタ上で Drain の開口線分と退出方向矢印を描画する Visual 子ノード。

const LINE_COLOR: Color = Color(0.39, 0.89, 0.64, 0.85)
const LINE_WIDTH: float = 2.0
const ARROW_LENGTH: float = 16.0
const ARROW_HEAD: float = 6.0

var _drain: Drain


func _enter_tree() -> void:
	_drain = get_parent() as Drain
	if _drain != null and not _drain.shape_changed.is_connected(_on_shape_changed):
		_drain.shape_changed.connect(_on_shape_changed)


func _ready() -> void:
	queue_redraw()


func _exit_tree() -> void:
	if is_instance_valid(_drain) and _drain.shape_changed.is_connected(_on_shape_changed):
		_drain.shape_changed.disconnect(_on_shape_changed)
	_drain = null


func _draw() -> void:
	if not Engine.is_editor_hint() or _drain == null or not _drain.is_valid():
		return
	var half := _drain.width * 0.5
	draw_dashed_line(Vector2(-half, 0.0), Vector2(half, 0.0), LINE_COLOR, LINE_WIDTH, 8.0)
	var tip := Vector2(0.0, ARROW_LENGTH)
	draw_line(Vector2.ZERO, tip, LINE_COLOR, LINE_WIDTH, true)
	draw_line(tip, tip + Vector2(-ARROW_HEAD, -ARROW_HEAD), LINE_COLOR, LINE_WIDTH, true)
	draw_line(tip, tip + Vector2(ARROW_HEAD, -ARROW_HEAD), LINE_COLOR, LINE_WIDTH, true)


func _on_shape_changed() -> void:
	queue_redraw()
