@tool
extends RefCounted
## Block の2Dビューポート頂点編集と Undo 記録を担うハンドラ。

signal selection_changed
signal edit_committed
signal hover_changed

const Settings = preload("res://addons/playfield_editor/editor_settings.gd")
const HANDLE_PICK_RADIUS: float = 10.0
const EDGE_PICK_DISTANCE: float = 8.0

var undo_redo: EditorUndoRedoManager
var settings: Settings

var target: Block
var selected_vertex: int = -1
var hovered_vertex: int = -1
var hovered_edge: int = -1

var _dragging: bool = false
var _drag_start_vertices: PackedVector2Array
var _drag_modified: bool = false


## Block の表示ローカル座標頂点（mirrored 適用後）を返す。
static func display_local_point(block: Block, index: int) -> Vector2:
	var raw := block.vertices[index]
	return Vector2(-raw.x, raw.y) if block.mirrored else raw


## Block の表示ローカル座標を正規データ座標（mirrored 逆変換）へ戻す。
static func canonical_local_point(block: Block, display_local: Vector2) -> Vector2:
	return Vector2(-display_local.x, display_local.y) if block.mirrored else display_local


func set_target(block: Block) -> void:
	if target == block:
		validate_selection()
		return
	cancel_drag()
	target = block
	selected_vertex = -1
	hovered_vertex = -1
	hovered_edge = -1


func is_dragging() -> bool:
	return _dragging


func get_dragged_position(playfield: Playfield) -> Variant:
	if (
		not _dragging
		or not is_instance_valid(target)
		or selected_vertex < 0
		or selected_vertex >= target.vertices.size()
	):
		return null
	var local_pt := display_local_point(target, selected_vertex)
	return playfield.to_local(target.to_global(local_pt)) if playfield != null else local_pt


func validate_selection() -> void:
	var count := target.vertices.size() if is_instance_valid(target) else 0
	if selected_vertex >= count:
		selected_vertex = -1
		selection_changed.emit()


func cancel_drag() -> void:
	if not _dragging:
		return
	if _drag_modified and is_instance_valid(target):
		target.vertices = _drag_start_vertices.duplicate()
		target.build()
	_dragging = false
	_drag_modified = false


func handle_input(
	event: InputEvent,
	playfield: Playfield,
	viewport_to_screen: Transform2D,
) -> bool:
	if not is_instance_valid(target):
		return false

	if event is InputEventKey:
		return _handle_key(event as InputEventKey)
	elif event is InputEventMouseMotion:
		return _handle_mouse_motion(
			event as InputEventMouseMotion,
			playfield,
			viewport_to_screen,
		)
	elif event is InputEventMouseButton:
		return _handle_mouse_button(
			event as InputEventMouseButton,
			playfield,
			viewport_to_screen,
		)
	else:
		return false


func _handle_key(event: InputEventKey) -> bool:
	if not event.pressed or event.echo:
		return false
	if event.keycode == KEY_ESCAPE:
		if _dragging:
			cancel_drag()
			edit_committed.emit()
			return true
		elif selected_vertex != -1:
			selected_vertex = -1
			selection_changed.emit()
			return true
		else:
			return false
	elif event.keycode in [KEY_DELETE, KEY_BACKSPACE] and not _dragging:
		if selected_vertex != -1:
			if target.vertices.size() > 3:
				_remove_vertex(selected_vertex)
			return true
	return false


func _handle_mouse_button(
	event: InputEventMouseButton,
	playfield: Playfield,
	viewport_to_screen: Transform2D,
) -> bool:
	if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and _dragging:
		cancel_drag()
		edit_committed.emit()
		return true

	if event.button_index != MOUSE_BUTTON_LEFT:
		return false

	if not event.pressed:
		if _dragging:
			_finish_drag()
			return true
		return false

	return _handle_left_press(event, playfield, viewport_to_screen)


func _handle_mouse_motion(
	event: InputEventMouseMotion,
	playfield: Playfield,
	viewport_to_screen: Transform2D,
) -> bool:
	if not _dragging:
		_update_hover(event.position, viewport_to_screen)
		return false

	if selected_vertex >= 0:
		var bypass := settings.is_bypass_pressed(event)
		var canonical := _snap_screen_to_canonical(
			playfield,
			event.position,
			viewport_to_screen,
			bypass,
		)
		var updated := target.vertices.duplicate()
		updated[selected_vertex] = canonical
		target.vertices = updated
		target.build()
		_drag_modified = true
		edit_committed.emit()
		return true
	return false


func _handle_left_press(
	event: InputEventMouseButton,
	playfield: Playfield,
	viewport_to_screen: Transform2D,
) -> bool:
	var scale := EditorInterface.get_editor_scale()
	var pick_radius := HANDLE_PICK_RADIUS * scale
	var node_to_screen := viewport_to_screen * target.get_global_transform_with_canvas()
	var count := target.vertices.size()

	var hit_vertex := _pick_vertex(event.position, node_to_screen, pick_radius)
	if hit_vertex != -1:
		selected_vertex = hit_vertex
		_dragging = true
		_drag_start_vertices = target.vertices.duplicate()
		_drag_modified = false
		selection_changed.emit()
		return true

	if count < 3:
		var bypass := settings.is_bypass_pressed(event)
		var canonical := _snap_screen_to_canonical(
			playfield,
			event.position,
			viewport_to_screen,
			bypass,
		)
		_append_vertex(canonical)
		return true

	if event.double_click:
		var edge_hit := _pick_edge(event.position, node_to_screen, EDGE_PICK_DISTANCE * scale)
		if edge_hit != null:
			_insert_vertex(edge_hit.edge, edge_hit.local_point)
			return true

	# 頂点ハンドル外での通常ドラッグは Godot 標準のノード移動・回転へ委ねる。
	if selected_vertex != -1:
		selected_vertex = -1
		selection_changed.emit()
	return false


func _finish_drag() -> void:
	_dragging = false
	if not _drag_modified or not is_instance_valid(target):
		_drag_modified = false
		return
	_drag_modified = false

	var final_vertices := target.vertices.duplicate()
	if final_vertices == _drag_start_vertices:
		return
	target.vertices = _drag_start_vertices.duplicate()
	_commit_vertices("Move Block Vertex", _drag_start_vertices, final_vertices)


func _append_vertex(canonical_point: Vector2) -> void:
	var before := target.vertices.duplicate()
	var after := target.vertices.duplicate()
	after.append(canonical_point)
	_commit_vertices("Add Block Vertex", before, after)
	selected_vertex = after.size() - 1
	selection_changed.emit()


func _insert_vertex(edge_index: int, display_local: Vector2) -> void:
	var before := target.vertices.duplicate()
	var after := target.vertices.duplicate()
	after.insert(edge_index + 1, canonical_local_point(target, display_local))
	_commit_vertices("Insert Block Vertex", before, after)
	selected_vertex = edge_index + 1
	selection_changed.emit()


func _remove_vertex(vertex_index: int) -> void:
	if target.vertices.size() <= 3 or vertex_index < 0 or vertex_index >= target.vertices.size():
		return
	var before := target.vertices.duplicate()
	var after := target.vertices.duplicate()
	after.remove_at(vertex_index)
	_commit_vertices("Remove Block Vertex", before, after)
	selected_vertex = -1
	selection_changed.emit()


func _update_hover(screen_pos: Vector2, viewport_to_screen: Transform2D) -> void:
	var scale := EditorInterface.get_editor_scale()
	var pick_radius := HANDLE_PICK_RADIUS * scale
	var prev_v := hovered_vertex
	var prev_e := hovered_edge
	hovered_vertex = -1
	hovered_edge = -1

	var node_to_screen := viewport_to_screen * target.get_global_transform_with_canvas()
	hovered_vertex = _pick_vertex(screen_pos, node_to_screen, pick_radius)
	if hovered_vertex == -1 and target.vertices.size() >= 3:
		var hit := _pick_edge(screen_pos, node_to_screen, EDGE_PICK_DISTANCE * scale)
		if hit != null:
			hovered_edge = hit.edge

	if prev_v != hovered_vertex or prev_e != hovered_edge:
		hover_changed.emit()


func _snap_screen_to_canonical(
	playfield: Playfield,
	screen_pos: Vector2,
	viewport_to_screen: Transform2D,
	bypass: bool,
) -> Vector2:
	var world_point := viewport_to_screen.affine_inverse() * screen_pos
	var snapped_world := world_point
	if playfield != null and target.get_parent() == playfield:
		var field_point := playfield.to_local(world_point)
		field_point = settings.snap_vertex_to_grid(field_point, bypass)
		snapped_world = playfield.to_global(field_point)
	else:
		snapped_world = settings.snap_vertex_to_grid(world_point, bypass)
	return canonical_local_point(target, target.to_local(snapped_world))


func _pick_vertex(
	screen_pos: Vector2,
	node_to_screen: Transform2D,
	max_dist: float,
) -> int:
	var best_index := -1
	var best_dist := max_dist
	for i in target.vertices.size():
		var local_pt := display_local_point(target, i)
		var dist := screen_pos.distance_to(node_to_screen * local_pt)
		if dist <= best_dist:
			best_dist = dist
			best_index = i
	return best_index


func _pick_edge(
	screen_pos: Vector2,
	node_to_screen: Transform2D,
	max_dist: float,
) -> EdgeHit:
	var count := target.vertices.size()
	if count < 3:
		return null
	var best_edge := -1
	var best_local := Vector2.ZERO
	var best_dist := max_dist

	for i in count:
		var a_local := display_local_point(target, i)
		var b_local := display_local_point(target, (i + 1) % count)
		var a_screen := node_to_screen * a_local
		var b_screen := node_to_screen * b_local
		var closest := Geometry2D.get_closest_point_to_segment(screen_pos, a_screen, b_screen)
		var dist := screen_pos.distance_to(closest)
		if dist <= best_dist:
			best_dist = dist
			best_edge = i
			var len_sq := a_screen.distance_squared_to(b_screen)
			var t := (
				clampf((closest - a_screen).dot(b_screen - a_screen) / len_sq, 0.05, 0.95)
				if len_sq > 0.0001
				else 0.5
			)
			best_local = a_local.lerp(b_local, t)

	return EdgeHit.new(best_edge, best_local) if best_edge != -1 else null


func _commit_vertices(
	action_name: String,
	before: PackedVector2Array,
	after: PackedVector2Array,
) -> void:
	undo_redo.create_action(action_name)
	undo_redo.add_do_property(target, &"vertices", after)
	undo_redo.add_undo_property(target, &"vertices", before)
	undo_redo.add_do_method(target, &"build")
	undo_redo.add_undo_method(target, &"build")
	undo_redo.commit_action()
	edit_committed.emit()


class EdgeHit:
	var edge: int
	var local_point: Vector2

	func _init(hit_edge: int, hit_point: Vector2) -> void:
		edge = hit_edge
		local_point = hit_point
