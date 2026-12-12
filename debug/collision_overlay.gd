extends Node2D

const Commands = preload("res://debug/commands.gd")
const STROKE: Color = Color(1.0, 0.73, 0.28)
const FILL: Color = Color(1.0, 0.73, 0.28, 0.25)
const STROKE_WIDTH: float = 3.0

@export var playfield_visual: Node2D
@export var boundary_visual: CanvasItem
@export var enemy_visuals: Node2D
@export var background_visual: CanvasLayer

var _display_mode: Commands.CollisionMode = Commands.CollisionMode.NORMAL
var _collisions: Array[CollisionShape2D]
var _boundary_alpha: float
var _playfield_visible: bool
var _background_visible: bool


func _ready() -> void:
	visible = false
	set_process(false)


func _exit_tree() -> void:
	set_display_mode(Commands.CollisionMode.NORMAL)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var to_overlay := global_transform.affine_inverse()
	for collision in _collisions:
		_draw_collision(collision, to_overlay)
	for child: Node in enemy_visuals.get_children():
		var enemy := child as Enemy
		if enemy == null or not enemy.active:
			continue
		for collision: CollisionShape2D in enemy.find_children("*", "CollisionShape2D", true, false):
			_draw_collision(collision, to_overlay)


func get_display_mode() -> Commands.CollisionMode:
	return _display_mode


func set_display_mode(mode: Commands.CollisionMode) -> void:
	if _display_mode == mode:
		return
	if _display_mode == Commands.CollisionMode.NORMAL:
		_collisions.assign(playfield_visual.find_children("*", "CollisionShape2D"))
		_boundary_alpha = boundary_visual.self_modulate.a
		_playfield_visible = playfield_visual.visible
		_background_visible = background_visual.visible
	_display_mode = mode
	_apply_display_mode()


func _draw_collision(collision: CollisionShape2D, to_overlay: Transform2D) -> void:
	if not is_instance_valid(collision) or collision.disabled:
		return
	var body := collision.get_parent()
	if body is PinballBall and not body.active:
		return
	draw_set_transform_matrix(to_overlay * collision.global_transform)
	_draw_shape(collision.shape)


func _apply_display_mode() -> void:
	var collision_only := _display_mode == Commands.CollisionMode.COLLISION_ONLY
	visible = _display_mode != Commands.CollisionMode.NORMAL
	set_process(visible)
	# 通常の壁はオーバーレイと同じ線分を描画する。
	boundary_visual.self_modulate.a = 0.0 if visible else _boundary_alpha
	playfield_visual.visible = _playfield_visible and not collision_only
	background_visual.visible = _background_visible and not collision_only


func _draw_shape(shape: Shape2D) -> void:
	if shape is CircleShape2D:
		draw_circle(Vector2.ZERO, shape.radius, FILL, true, -1.0, true)
		draw_circle(Vector2.ZERO, shape.radius, STROKE, false, STROKE_WIDTH, true)
	elif shape is ConvexPolygonShape2D:
		var points: PackedVector2Array = shape.points
		if points.size() < 3:
			return
		draw_colored_polygon(points, FILL)
		points.append(points[0])
		draw_polyline(points, STROKE, STROKE_WIDTH, true)
	elif shape is ConcavePolygonShape2D and not shape.segments.is_empty():
		draw_multiline(shape.segments, STROKE, STROKE_WIDTH, true)
