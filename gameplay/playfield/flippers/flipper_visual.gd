@tool
extends Node2D
## Flipper の凸包ポリゴンと2区間補間角度を参照して描画する Visual 子ノード。

@export var fill_color: Color = Color("#edb66f"):
	set(value):
		fill_color = value
		queue_redraw()

var _flipper: Flipper


func _enter_tree() -> void:
	_flipper = get_parent() as Flipper
	if _flipper != null and not _flipper.shape_changed.is_connected(_on_shape_changed):
		_flipper.shape_changed.connect(_on_shape_changed)


func _ready() -> void:
	var is_runtime := not Engine.is_editor_hint()
	set_process(is_runtime)
	if is_runtime:
		rotation = 0.0
	queue_redraw()


func _process(_delta: float) -> void:
	if _flipper == null:
		return
	# 親 Flipper の物理確定 rotation を打ち消しつつ補間角へ合わせる。
	rotation = _flipper.get_interpolated_rotation() - _flipper.rotation


func _exit_tree() -> void:
	if is_instance_valid(_flipper) and _flipper.shape_changed.is_connected(_on_shape_changed):
		_flipper.shape_changed.disconnect(_on_shape_changed)
	_flipper = null


func _draw() -> void:
	if _flipper == null:
		return
	var polygon := _flipper.get_hull_polygon()
	if polygon.size() >= 3:
		draw_colored_polygon(polygon, fill_color)


func _on_shape_changed() -> void:
	queue_redraw()
