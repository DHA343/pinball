extends Node2D
## 物理ボディの ShapeOwner を走査して衝突形状を描画し、モードに応じた通常描画抑制をデバッグ側で完結させる。

const Commands = preload("res://debug/debug_commands.gd")
const STROKE: Color = Color(1.0, 0.73, 0.28)
const FILL: Color = Color(1.0, 0.73, 0.28, 0.25)
const HURTBOX_STROKE: Color = Color(0.28, 0.85, 1.0)
const HURTBOX_FILL: Color = Color(0.28, 0.85, 1.0, 0.2)
const HITBOX_STROKE: Color = Color(1.0, 0.32, 0.32)
const HITBOX_FILL: Color = Color(1.0, 0.32, 0.32, 0.2)
const STROKE_WIDTH: float = 3.0

@export var playfield_visual: Playfield
@export var actors: CanvasItem
@export var extra_roots: Array[CanvasItem] = []
@export var background_visual: CanvasItem

var _session: GameSession
var _display_mode: Commands.CollisionMode = Commands.CollisionMode.NORMAL
var _actors_visible: bool = true
var _extra_roots_visible: Array[bool] = []
var _playfield_visible: bool = true
var _background_visible: bool = true
var _boundary_visuals: Array[CanvasItem] = []
var _boundary_alphas: Array[float] = []


func _enter_tree() -> void:
	_session = get_parent() as GameSession
	if _session != null:
		_session.playfield_changed.connect(set_playfield)


func _ready() -> void:
	visible = false
	set_process(false)
	set_playfield(playfield_visual)


func _process(_delta: float) -> void:
	queue_redraw()


func _exit_tree() -> void:
	if _session != null:
		_session.playfield_changed.disconnect(set_playfield)
		_session = null
	set_display_mode(Commands.CollisionMode.NORMAL)


func _draw() -> void:
	var to_overlay := global_transform.affine_inverse()
	if is_instance_valid(playfield_visual):
		_draw_collisions(playfield_visual, to_overlay)
	if is_instance_valid(actors):
		_draw_collisions(actors, to_overlay)
	for root in extra_roots:
		if is_instance_valid(root):
			_draw_collisions(root, to_overlay)


func get_display_mode() -> Commands.CollisionMode:
	return _display_mode


## 監視対象の Playfield を差し替え、現在モードの表示抑制を再適用する。
func set_playfield(target_field: Playfield) -> void:
	var previous_field := playfield_visual
	if _display_mode != Commands.CollisionMode.NORMAL:
		_restore_boundary_visuals()
		if previous_field != target_field and is_instance_valid(previous_field):
			previous_field.visible = _playfield_visible

	playfield_visual = target_field
	_capture_boundary_visuals(target_field)
	if _display_mode != Commands.CollisionMode.NORMAL:
		if previous_field != target_field:
			_playfield_visible = (
				playfield_visual.visible if is_instance_valid(playfield_visual) else true
			)
		_apply_display_mode()


func set_display_mode(mode: Commands.CollisionMode) -> void:
	if _display_mode == mode:
		return
	if _display_mode == Commands.CollisionMode.NORMAL:
		_actors_visible = actors.visible if is_instance_valid(actors) else true
		_extra_roots_visible.clear()
		for root in extra_roots:
			_extra_roots_visible.append(root.visible if is_instance_valid(root) else true)
		_playfield_visible = (
			playfield_visual.visible if is_instance_valid(playfield_visual) else true
		)
		_background_visible = (
			background_visual.visible if is_instance_valid(background_visual) else true
		)
		_capture_boundary_visuals(playfield_visual)
	_display_mode = mode
	_apply_display_mode()


func _capture_boundary_visuals(target_field: Playfield) -> void:
	_boundary_visuals.clear()
	_boundary_alphas.clear()
	if not is_instance_valid(target_field):
		return
	for element in target_field.get_elements():
		if element is Boundary:
			var visual := element.get_node_or_null("Visual") as CanvasItem
			if visual != null:
				_boundary_visuals.append(visual)
				_boundary_alphas.append(visual.self_modulate.a)


func _restore_boundary_visuals() -> void:
	for i in _boundary_visuals.size():
		var visual := _boundary_visuals[i]
		if is_instance_valid(visual):
			visual.self_modulate.a = _boundary_alphas[i]


func _apply_display_mode() -> void:
	var collision_only := _display_mode == Commands.CollisionMode.COLLISION_ONLY
	visible = _display_mode != Commands.CollisionMode.NORMAL
	set_process(visible)
	for i in _boundary_visuals.size():
		var visual := _boundary_visuals[i]
		if is_instance_valid(visual):
			visual.self_modulate.a = 0.0 if visible else _boundary_alphas[i]
	if is_instance_valid(playfield_visual):
		playfield_visual.visible = _playfield_visible and not collision_only
	if is_instance_valid(actors):
		actors.visible = _actors_visible and not collision_only
	for i in extra_roots.size():
		var root := extra_roots[i]
		if is_instance_valid(root):
			var initial_visible := (
				_extra_roots_visible[i] if i < _extra_roots_visible.size() else true
			)
			root.visible = initial_visible and not collision_only
	if is_instance_valid(background_visual):
		background_visual.visible = _background_visible and not collision_only
	queue_redraw()


func _draw_collisions(node: Node, to_overlay: Transform2D) -> void:
	if node is CollisionObject2D:
		if node is Ball and not (node as Ball).is_active():
			return
		if node is Enemy and not (node as Enemy).is_active:
			return
		if node is Hurtbox and not (node as Hurtbox).is_active():
			return
		if node is Hitbox and not (node as Hitbox).monitoring:
			return
		var body := node as CollisionObject2D
		var stroke := STROKE
		var fill := FILL
		if node is Hurtbox:
			stroke = HURTBOX_STROKE
			fill = HURTBOX_FILL
		elif node is Hitbox:
			stroke = HITBOX_STROKE
			fill = HITBOX_FILL
		var transform_to_overlay: Transform2D = to_overlay * body.global_transform
		for owner_id in body.get_shape_owners():
			if body.is_shape_owner_disabled(owner_id):
				continue
			draw_set_transform_matrix(
				transform_to_overlay * body.shape_owner_get_transform(owner_id)
			)
			for index in body.shape_owner_get_shape_count(owner_id):
				_draw_shape(body.shape_owner_get_shape(owner_id, index), stroke, fill)
	for child in node.get_children(true):
		_draw_collisions(child, to_overlay)


func _draw_shape(shape: Shape2D, stroke: Color, fill: Color) -> void:
	if shape is SegmentShape2D:
		var seg := shape as SegmentShape2D
		draw_line(seg.a, seg.b, stroke, STROKE_WIDTH, true)
	elif shape is CircleShape2D:
		var circle := shape as CircleShape2D
		draw_circle(Vector2.ZERO, circle.radius, fill, true, -1.0, true)
		draw_circle(Vector2.ZERO, circle.radius, stroke, false, STROKE_WIDTH, true)
	elif shape is RectangleShape2D:
		var rect_size := (shape as RectangleShape2D).size
		var rect := Rect2(-rect_size * 0.5, rect_size)
		draw_rect(rect, fill, true)
		draw_rect(rect, stroke, false, STROKE_WIDTH, true)
	elif shape is ConvexPolygonShape2D:
		var points: PackedVector2Array = (shape as ConvexPolygonShape2D).points.duplicate()
		if points.size() < 3:
			return
		draw_colored_polygon(points, fill)
		points.append(points[0])
		draw_polyline(points, stroke, STROKE_WIDTH, true)
	elif shape is ConcavePolygonShape2D:
		var concave := shape as ConcavePolygonShape2D
		if not concave.segments.is_empty():
			draw_multiline(concave.segments, stroke, STROKE_WIDTH, true)
