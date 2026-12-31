## 辺ごとに反発係数を設定できる試作用の静的壁。
extends Node2D

const BallVelocityScript = preload("ball_velocity.gd")
const ContactBodyScript = preload("contact_body.gd")

var _starts: PackedVector2Array = PackedVector2Array()
var _ends: PackedVector2Array = PackedVector2Array()
var _restitutions: PackedFloat32Array = PackedFloat32Array()

@onready var _contact_body: ContactBodyScript = $ContactBody


func _draw() -> void:
	for i in range(_starts.size()):
		var color := _color_for_restitution(_restitutions[i])
		draw_line(_starts[i], _ends[i], color, 4.0, true)


func clear_segments() -> void:
	_starts.clear()
	_ends.clear()
	_restitutions.clear()
	_contact_body.clear_shapes()
	queue_redraw()


## 指定した線分と反発係数を持つ壁辺を追加する。
func add_segment(start_point: Vector2, end_point: Vector2, edge_restitution: float) -> void:
	_starts.append(start_point)
	_ends.append(end_point)
	_restitutions.append(edge_restitution)

	var shape := SegmentShape2D.new()
	shape.a = start_point
	shape.b = end_point
	_contact_body.register_shape(shape, _on_edge_contact.bind(edge_restitution))
	queue_redraw()


func _on_edge_contact(
	velocity: BallVelocityScript,
	_point: Vector2,
	normal: Vector2,
	edge_restitution: float,
) -> void:
	velocity.bounce(normal, edge_restitution)


func _color_for_restitution(edge_restitution: float) -> Color:
	var t := clampf(edge_restitution, 0.0, 1.0)
	return Color(0.35, 0.55, 0.72).lerp(Color(0.95, 0.75, 0.35), t)
