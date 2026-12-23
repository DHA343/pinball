@tool
extends StaticBody2D

signal edited

const DIMENSION_STEP := 1.0
const DEFAULT_RESTITUTION: float = 0.1

# 保存対象外。盤面編集を終了すると各ノードの通常描画に戻す。
var editor_outline := false:
	set(value):
		if editor_outline != value:
			editor_outline = value
			_editor_outline_changed()
			queue_redraw()


func _editor_outline_changed() -> void:
	pass


# 旧シーンのノードに保存された独自プロパティだけを読み替える。
func _set(property: StringName, value: Variant) -> bool:
	if property != &"bounce" or not &"restitution" in self:
		return false
	set(&"restitution", value)
	return true


func get_playfield() -> Playfield:
	var parent := get_parent()
	while parent and parent is not Playfield:
		parent = parent.get_parent()
	return parent as Playfield


func apply_transform(value: Transform2D) -> void:
	transform = value
	# Godot 4.7.2 の _edit_get_position() は分解前のキャッシュを直接参照する。
	get_position()


func on_ball_contact(
	ball: Ball,
	normal: Vector2,
	_point: Vector2,
	_incoming_speed: float,
	_shape_index: int,
) -> void:
	ball.bounce(normal, DEFAULT_RESTITUTION)


func _ready() -> void:
	if Engine.is_editor_hint():
		set_notify_transform(true)
		set_notify_local_transform(true)


func _notification(what: int) -> void:
	if (
		Engine.is_editor_hint()
		and (what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED or what == NOTIFICATION_TRANSFORM_CHANGED)
	):
		edited.emit()
