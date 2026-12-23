@tool
extends "res://gameplay/playfield/playfield_object.gd"

const Outline = preload("res://gameplay/playfield/playfield_outline.gd")

@export_group("Shape")
@export var closed := false:
	set(value):
		if closed == value or (_always_closed() and not value):
			return
		closed = value
		_rebuild()
		edited.emit()
@export_group("Physics")
@export_range(0, 1, 0.01) var restitution := 0.45:
	set(value):
		if restitution == value:
			return
		restitution = value
		_restitution_changed()
		edited.emit()
@export_group("Appearance")
@export var line_color := Color("#93ced8"):
	set(value):
		line_color = value
		queue_redraw()
		edited.emit()
@export_range(1, 24, 0.5, "suffix:px") var line_width := 5.0:
	set(value):
		line_width = value
		queue_redraw()
		edited.emit()
@export_storage var outline: Outline = Outline.new():
	set(value):
		if outline == value:
			return
		if outline and outline.changed.is_connected(_outline_changed):
			outline.changed.disconnect(_outline_changed)
		outline = value
		if Engine.is_editor_hint() and outline:
			outline.changed.connect(_outline_changed)
		_outline_changed()

var line: PackedVector2Array
var _collider: CollisionShape2D
var _wall_field: Playfield


func _enter_tree() -> void:
	_wall_field = get_playfield()
	if _wall_field:
		_wall_field.register_wall(self)


func _exit_tree() -> void:
	if _wall_field:
		_wall_field.unregister_wall(self)
		_wall_field = null


func _ready() -> void:
	super._ready()

	if Engine.is_editor_hint() and outline and not outline.changed.is_connected(_outline_changed):
		outline.changed.connect(_outline_changed)
	_prepare_collision()
	_rebuild()


func on_ball_contact(
	ball: Ball,
	normal: Vector2,
	_point: Vector2,
	_incoming_speed: float,
	_shape_index: int,
) -> void:
	ball.bounce(normal, restitution)


func _restitution_changed() -> void:
	pass


func _always_closed() -> bool:
	return false


func _outline_changed() -> void:
	_rebuild()
	edited.emit()


func _prepare_collision() -> void:
	if is_instance_valid(_collider):
		return
	_collider = CollisionShape2D.new()
	_collider.debug_color = Color.TRANSPARENT if Engine.is_editor_hint() else Color("#66dff0")
	add_child(_collider, false, Node.INTERNAL_MODE_BACK)


func _draw() -> void:
	if Engine.is_editor_hint() and editor_outline:
		return
	if line.size() > 1:
		draw_polyline(line, line_color, line_width, true)


func _get_configuration_warnings() -> PackedStringArray:
	if not outline:
		return PackedStringArray(["輪郭が未設定"])
	if closed and outline.points.size() < 3:
		return PackedStringArray(["A closed wall needs at least three points."])
	return PackedStringArray()


func _rebuild() -> void:
	if not is_instance_valid(_collider):
		return
	# 各配列の変更通知は別々に届く。揃うまでは古い描画と衝突形状を外す。
	var count := outline.points.size() if outline else 0
	var complete := (
		count >= 2
		and outline.radii.size() == count
		and outline.bulges.size() == count
		and (outline.sections.is_empty() or outline.sections.size() == count)
	)
	line = outline.tessellate(closed) if complete else PackedVector2Array()
	var segments := PackedVector2Array()
	for index in range(1, line.size()):
		if not line[index - 1].is_equal_approx(line[index]):
			segments.append(line[index - 1])
			segments.append(line[index])
	if segments.is_empty():
		_collider.shape = null
	else:
		var shape := ConcavePolygonShape2D.new()
		shape.segments = segments
		_collider.shape = shape
	queue_redraw()
	if Engine.is_editor_hint():
		update_configuration_warnings()
