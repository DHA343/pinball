## フリッパーの2点間角度補間に追従する簡易描画ノード。
extends Node2D

const FlipperScript = preload("flipper.gd")

var _outline: PackedVector2Array = PackedVector2Array()

@onready var _flipper: FlipperScript = get_parent() as FlipperScript


func _ready() -> void:
	assert(_flipper != null, "Parent must be a Flipper node.")
	_outline = _flipper.get_capsule_outline()
	queue_redraw()


func _process(_delta: float) -> void:
	rotation = _flipper.get_interpolated_angle()


func _draw() -> void:
	draw_colored_polygon(_outline, Color(0.24, 0.72, 0.88))
	var closed := PackedVector2Array(_outline)
	closed.append(_outline[0])
	draw_polyline(closed, Color(0.84, 0.96, 1.0), 2.5, true)
	draw_circle(Vector2.ZERO, 5.0, Color(0.08, 0.14, 0.2))
