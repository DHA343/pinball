@tool
extends RefCounted

enum Drag {
	NONE,
	VERTEX,
	ARC,
	MOVE,
	ROTATE,
	DIMENSION,
}
enum Place {
	NONE,
	WALL,
	FLIPPER,
	BUMPER,
	EXTEND,
	BOUNDARY,
}

const PlayfieldObject = preload("res://pinball/playfield/playfield_object.gd")
const Boundary = preload("res://pinball/playfield/boundary/boundary.gd")
const Wall = preload("res://pinball/playfield/walls/wall.gd")
const Outline = preload("res://pinball/playfield/outline.gd")
const Flipper = preload("res://pinball/playfield/flippers/flipper.gd")
const Bumper = preload("res://pinball/playfield/bumpers/bumper.gd")
const Mirrors = preload("res://addons/playfield_workbench/mirrors.gd")
const Guides = preload("res://addons/playfield_workbench/guides.gd")

var plugin: EditorPlugin
var selected: Node2D
var selection: Array[Node2D] = []
var vertex := -1
var edge := -1
var placement := Place.NONE
var replacing: Boundary
var draft := PackedVector2Array()
var cursor: Vector2
var has_cursor := false
var candidate: Dictionary
var preview_item: Node2D
var hover: Dictionary
var rotation_pending := false

var _extend_first := false
var _slider: EditorSpinSlider
var _interrupted_slider: EditorSpinSlider
var _drag := Drag.NONE
var _group_start: Dictionary
var _group_center: Vector2
var _dimension: StringName
var _start_screen: Vector2
var _last_screen: Vector2
var _anchor_offset: Vector2
var _start_field: Transform2D
var _start_angle: float
var _start_local: Vector2
var _changed := false
var _owns_press := false


func set_selection(nodes: Array[Node2D]) -> void:
	if nodes == selection:
		return
	cancel()
	selection = nodes
	selected = nodes[0] if nodes.size() == 1 else null
	clear_element()


func clear_element() -> void:
	vertex = -1
	edge = -1


func validate_selection() -> void:
	if not is_instance_valid(selected) or selected is not Wall or not plugin.can_edit_canvas(selected) or plugin.source_for(selected):
		clear_element()
		return
	var wall := selected as Wall
	if vertex >= _vertex_count(wall):
		vertex = -1
	if edge >= 0 and not _can_edit_edge(wall, edge):
		edge = -1


func editable_selection(include_boundary := false) -> Array[Node2D]:
	var items: Array[Node2D] = []
	for item in selection:
		if not is_instance_valid(item) or (not include_boundary and item is Boundary):
			continue
		if plugin.transform_problem(item):
			return []
		if plugin.can_edit_canvas(item) and not plugin.source_for(item):
			items.append(item)
	var roots: Array[Node2D] = []
	for item in items:
		if not items.any(func(other: Node2D): return other != item and other.is_ancestor_of(item)):
			roots.append(item)
	return roots


func group_pivot() -> Vector2:
	var items := editable_selection()
	if items.size() < 2:
		return Vector2.INF
	var pivot := Vector2.ZERO
	for item in items:
		pivot += _relative(item).origin
	return pivot / items.size()


func rotation_center() -> Vector2:
	if selection.size() > 1:
		return group_pivot()
	if selected is Boundary or selected is Bumper or not plugin.can_edit_canvas(selected) or plugin.source_for(selected):
		return Vector2.INF
	return _relative(selected).origin


func request_rotation(screen: Vector2) -> void:
	if not rotation_center().is_finite():
		return
	clear_element()
	hover = {}
	_last_screen = screen
	rotation_pending = true
	plugin.refresh()


func draw_rotation(overlay: Control) -> void:
	if not rotation_pending and _drag != Drag.ROTATE:
		return
	var center := rotation_center()
	if not center.is_finite():
		return
	var origin := Guides.projection(plugin.field) * center
	var reference := _last_screen if rotation_pending else _start_screen
	overlay.draw_dashed_line(origin, reference, Color(Guides.TARGET, 0.65), 1, 5)
	if _drag == Drag.ROTATE:
		overlay.draw_line(origin, _last_screen, Color(Guides.ACTIVE, 0.8), 1.5, true)
	Guides.anchor(overlay, origin, Guides.ACTIVE)


func _begin_rotation(screen: Vector2) -> void:
	var center := rotation_center()
	if not center.is_finite():
		cancel()
		return
	if screen.distance_to(Guides.projection(plugin.field) * center) < _pick_radius():
		return
	rotation_pending = false
	if selection.size() > 1:
		_begin_group(Drag.ROTATE, screen, center)
	else:
		_begin(selected, Drag.ROTATE, screen)
	plugin.update_overlays()


func start_placement(
	mode: Place, item: Node2D = null, screen := Vector2.INF
) -> void:
	cancel()
	placement = mode
	preview_item = item
	if item is Flipper:
		item.polygon = item.contour()
	if screen.is_finite():
		_placement_cursor(screen, Input.is_key_pressed(KEY_SHIFT))
	plugin.refresh()


func placement_transform() -> Transform2D:
	var angle := 0.0
	if placement == Place.FLIPPER and candidate:
		angle = candidate.tangent.angle()
	return Transform2D(angle, cursor)


func is_rotating() -> bool:
	return _drag == Drag.ROTATE


func is_moving() -> bool:
	return _changed and _drag == Drag.MOVE


func is_active(handle: Dictionary) -> bool:
	if not _changed or _drag != handle.kind:
		return false
	match _drag:
		Drag.VERTEX:
			return vertex == handle.index
		Drag.ARC:
			return edge == handle.index
		Drag.DIMENSION:
			return _dimension == handle.key
	return true


func is_dragging() -> bool:
	return _drag != Drag.NONE


func is_operating() -> bool:
	return rotation_pending or is_dragging() or placement != Place.NONE


func begin_slider(slider: EditorSpinSlider, wall: Wall) -> void:
	if wall != selected or _drag != Drag.NONE or _slider or not plugin.can_edit_canvas(wall):
		_interrupted_slider = slider
		return
	_interrupted_slider = null
	_slider = slider
	var items: Array[Node2D] = [wall]
	plugin.begin_preview(items)


func finish_slider(slider: EditorSpinSlider, commit: bool) -> void:
	if slider == _interrupted_slider:
		_interrupted_slider = null
		plugin.refresh()
		return
	if _slider != slider:
		return
	_slider = null
	plugin.finish_preview(commit)


func change_slider(value: float, slider: EditorSpinSlider, edit: Callable) -> void:
	# 履歴操作などで中断したドラッグは、ボタンを離すまで通常入力に戻さない。
	if slider != _interrupted_slider and (not _slider or slider == _slider):
		edit.call(value)


func _edit_segment(title: String, wall: Wall, state: Dictionary) -> void:
	if _slider:
		plugin.preview(wall, state)
	else:
		plugin.commit_edit(title, wall, state)


func cancel() -> void:
	replacing = null
	_owns_press = false
	rotation_pending = false
	if is_instance_valid(preview_item):
		preview_item.free()
	preview_item = null
	hover = {}
	if _slider:
		_interrupted_slider = _slider
		_slider = null
		plugin.finish_preview(false)
	elif _drag != Drag.NONE:
		plugin.finish_preview(false)
	_drag = Drag.NONE
	_group_start.clear()
	placement = Place.NONE
	draft.clear()
	candidate.clear()
	has_cursor = false
	plugin.refresh()


func input(event: InputEvent) -> bool:
	if event is InputEventKey:
		return _key(event)
	if event is InputEventMouseMotion:
		var mouse := event as InputEventMouseMotion
		if is_operating() and (
			mouse.button_mask & MOUSE_BUTTON_MASK_MIDDLE or Input.is_key_pressed(KEY_SPACE)
		):
			return false
		if rotation_pending:
			_last_screen = mouse.position
			plugin.update_overlays()
			return true
		if placement != Place.NONE:
			_placement_cursor(mouse.position, mouse.shift_pressed)
			plugin.refresh()
		if _drag != Drag.NONE:
			if mouse.button_mask & MOUSE_BUTTON_MASK_LEFT:
				_move(mouse.position, mouse.shift_pressed)
			else:
				cancel()
			return true
		if _owns_press and mouse.button_mask & MOUSE_BUTTON_MASK_LEFT:
			return true
		if placement == Place.NONE:
			var next: Dictionary
			if plugin.can_edit_canvas(selected) and not plugin.source_for(selected):
				next = _handle_at(selected, mouse.position)
			if next != hover:
				hover = next
				plugin.update_overlays()
		return placement != Place.NONE
	if event is not InputEventMouseButton:
		return false
	var button := event as InputEventMouseButton
	if button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
		return _right_click(button.position)
	if button.button_index != MOUSE_BUTTON_LEFT:
		return false
	if not button.pressed:
		var owned := _owns_press
		_owns_press = false
		if _drag == Drag.NONE:
			return owned or is_operating()
		_move(button.position, button.shift_pressed)
		plugin.finish_preview(_changed)
		_drag = Drag.NONE
		_group_start.clear()
		candidate.clear()
		plugin.refresh()
		return true
	_owns_press = false
	if Input.is_key_pressed(KEY_SPACE):
		return false
	_owns_press = true
	if rotation_pending:
		_begin_rotation(button.position)
		return true
	if placement != Place.NONE:
		_place(button.position, button.shift_pressed)
		return true
	_owns_press = _press(button)
	return _owns_press


func point_in_field(wall: Wall) -> Vector2:
	return _relative(wall) * wall.outline.points[vertex]


func set_vertex_component(wall: Wall, value: float, component: int) -> void:
	if wall != selected or vertex < 0 or plugin.source_for(wall) or plugin.transform_problem(wall):
		return
	var desired := point_in_field(wall)
	desired[component] = value
	plugin.commit_edit("Move Vertex", wall, _vertex_edit(wall, {}, desired))


func shared_vertex(wall: Wall) -> bool:
	var half: Dictionary = plugin.half_for(wall)
	return not half.is_empty() and _shared(half, vertex)


func set_radius(wall: Wall, value: float) -> void:
	if wall != selected or vertex < 0 or (value != 0 and not wall.outline.can_round(vertex, wall.closed)):
		return
	var data := _edit_wall(wall)
	var outline := _source_outline(data)
	if is_equal_approx(value, outline.radii[vertex]):
		return
	outline.radii[vertex] = value
	plugin.commit_edit("Change Corner Radius", wall, data)


func sagitta_limit(wall: Wall) -> float:
	var points := wall.outline.points
	return points[edge].distance_to(points[(edge + 1) % points.size()]) * 0.5


func set_sagitta(wall: Wall, value: float) -> void:
	if wall != selected or not _can_edit_edge(wall, edge):
		return
	if wall.outline.kind(edge) == Outline.Kind.FLIPPER:
		return
	var limit := sagitta_limit(wall)
	if limit > 0.000001:
		_edit_segment("Change Sagitta", wall, _arc_edit(wall, {}, value / limit))


func can_remove_vertex() -> bool:
	if selected is not Wall or vertex < 0 or not plugin.can_edit_canvas(selected):
		return false
	var wall := selected as Wall
	if wall is Boundary:
		if wall.outline.kind(vertex) == Outline.Kind.FLIPPER or wall.outline.kind(vertex - 1) == Outline.Kind.FLIPPER:
			return false
		var sections := wall.outline.sections
		if wall.outline.points.size() <= 3 or sections[vertex - 1] != sections[vertex]:
			return false
	return _vertex_count(wall) > (3 if wall.closed and plugin.half_for(wall).is_empty() else 2)


func flipper_restriction(boundary: Boundary, index: int) -> String:
	var shape := boundary.outline
	var half: Dictionary = plugin.half_for(boundary)
	if half and not Mirrors.seam(half, true, index, shape.points.size()).is_empty():
		return "内部ミラーの中央接続は対象外。先にミラーを解除する"
	if shape.bulges[index] != 0:
		return "先に「Straighten」を選ぶ"
	var length := shape.points[index].distance_to(shape.points[(index + 1) % shape.points.size()])
	var limits := Flipper.LENGTH_RANGE
	if length < limits.x or length > limits.y:
		return "区間の長さを %d〜%d px にする" % [limits.x, limits.y]
	return ""


func set_section(
	kind: int, coefficient: Variant = null, change_override := false, changes: Dictionary = {}
) -> void:
	var boundary := selected as Boundary
	if not boundary or not plugin.can_edit_canvas(boundary) or not _can_edit_edge(boundary, edge):
		return
	# ドラッグ中に既定値へ戻したときも、元の省略設定を保つ。
	var start: Dictionary = plugin.preview_start(boundary) if _slider else {}
	var state := _edit_wall(boundary, start)
	var source := _source_outline(state)
	var half: Variant = state[Mirrors.HALF]
	var section: Dictionary = state.outline.sections[edge].duplicate(true)
	if change_override:
		if coefficient == null:
			section.erase("restitution")
		else:
			section.restitution = coefficient
	elif kind == Outline.Kind.FLIPPER:
		var reason := flipper_restriction(boundary, edge)
		if not reason.is_empty():
			EditorInterface.get_editor_toaster().push_toast(reason)
			return
		if section.kind != kind:
			section.flipper = Flipper.defaults(boundary.contour.clockwise)
		section.kind = kind
		if changes.has("root_at_end") and section.flipper.root_at_end != changes.root_at_end:
			section.flipper.direction = -section.flipper.direction
		for key: String in changes:
			if section.flipper.has(key) or changes[key] != Flipper.SHOT_DEFAULTS.get(key):
				section.flipper[key] = changes[key]
	else:
		section.erase("flipper")
		section.kind = kind
	if half and Mirrors.seam(half, true, edge, boundary.outline.points.size()) == &"begin":
		half.begin_section = section
	else:
		source.sections[edge] = section
	_edit_segment("Change Boundary Segment", boundary, state)


func remove_vertex() -> void:
	if not can_remove_vertex():
		if selected is Boundary:
			EditorInterface.get_editor_toaster().push_toast("隣の区間設定を揃え、3頂点以上を残す")
		return
	var wall := selected as Wall
	var data := _edit_wall(wall)
	var outline := _source_outline(data)
	var half: Variant = data[Mirrors.HALF]
	if half:
		Mirrors.remove_shared(half, vertex)
	else:
		outline.remove_vertex(vertex, wall.closed)
	var next := mini(vertex, outline.points.size() - 1)
	if plugin.commit_edit("Delete Vertex", wall, data):
		vertex = next
		plugin.refresh()


func can_extend() -> bool:
	if selected is not Wall or not plugin.can_edit_canvas(selected) or plugin.source_for(selected):
		return false
	var wall := selected as Wall
	return not wall.closed and (vertex == 0 or (
		plugin.half_for(wall).is_empty() and vertex == wall.outline.points.size() - 1
	))


func begin_extension() -> bool:
	if not can_extend():
		return false
	_extend_first = vertex == 0
	start_placement(Place.EXTEND)
	return true


func near_endpoint(screen: Vector2, source: Node2D, accepts := Callable()) -> Dictionary:
	var best := 14.0 * EditorInterface.get_editor_scale()
	var match_point: Dictionary
	var target: Node2D = plugin.target_for(source) if source else null
	for node: Node2D in plugin.objects:
		if node == source or node == target or node is not Wall or not node.is_visible_in_tree():
			continue
		var wall := node as Wall
		if wall.closed or wall.outline.points.size() < 2 or plugin.transform_problem(wall):
			continue
		var view := Guides.projection(wall)
		for index: int in [0, wall.outline.points.size() - 1]:
			var point := wall.outline.points[index]
			var distance := screen.distance_to(view * point)
			if distance < best:
				var option := {
					"screen": view * point,
					"position": plugin.field.to_local(wall.to_global(point)),
					"tangent": _relative(wall).basis_xform(-wall.outline.inward_at(index)),
				}
				if not accepts.is_valid() or accepts.call(option):
					best = distance
					match_point = option
	return match_point


func _press(event: InputEventMouseButton) -> bool:
	var screen := event.position
	var item := selected
	if event.meta_pressed or (event.ctrl_pressed and event.alt_pressed):
		return not selection.is_empty() or _object_at(screen) != null
	if event.shift_pressed:
		var hit := _object_at(screen)
		if hit:
			plugin.select_object(hit, true)
			return true
		return not selection.is_empty() and (event.ctrl_pressed or event.alt_pressed)
	if selection.size() > 1:
		if not event.alt_pressed:
			var pivot := group_pivot()
			for member in selection:
				if plugin.can_edit_canvas(member) and _hits(member, screen):
					if member is Boundary:
						return true
					if plugin.source_for(member) and not selection.has(plugin.source_for(member)):
						return true
					if not editable_selection().is_empty():
						_begin_group(Drag.MOVE, screen, pivot)
					return true
	elif plugin.can_edit_canvas(item) and not plugin.source_for(item):
		var wall := item as Wall
		var handle := _handle_at(item, screen)
		if wall and event.alt_pressed and not event.ctrl_pressed:
			if handle.get("kind") == Drag.VERTEX:
				_set_element(handle.index, -1)
				if begin_extension():
					_placement_cursor(screen, false)
				plugin.refresh()
				return true
			if insert_vertex(screen):
				return true
		if not handle.is_empty() and not event.alt_pressed:
			if event.ctrl_pressed and item is not Boundary:
				_begin(item, Drag.MOVE, screen)
				return true
			match int(handle.kind):
				Drag.VERTEX:
					_set_element(handle.index, -1)
				Drag.ARC:
					_set_element(-1, handle.index)
				Drag.DIMENSION:
					_dimension = handle.key
			_begin(item, handle.kind, screen)
			plugin.refresh()
			return true
		if not event.alt_pressed and _hits(item, screen):
			clear_element()
			if item is Boundary:
				_select_section(item, screen)
			else:
				_begin(item, Drag.MOVE, screen)
			plugin.refresh()
			return true

	var hit := _object_at(screen)
	if event.alt_pressed or (event.ctrl_pressed and not hit):
		return hit != null or not selection.is_empty()
	if hit:
		plugin.select_object(hit)
		if hit is Boundary and plugin.can_edit_canvas(hit):
			_select_section(hit, screen)
		elif plugin.can_edit_canvas(hit) and not plugin.source_for(hit):
			_begin(hit, Drag.MOVE, screen)
		return true
	if not selection.is_empty():
		plugin.select_object(null)
	return false


func _select_section(boundary: Boundary, screen: Vector2) -> void:
	var view := Guides.projection(boundary)
	for index in boundary.flippers:
		if _hits(boundary.flippers[index], screen):
			var source: int = index
			if not _can_edit_edge(boundary, index):
				var half: Dictionary = plugin.half_for(boundary)
				source = boundary.outline.points.size() - 2 - index + int(half.first)
			_set_element(-1, source)
			plugin.refresh()
			return
	var best := _pick_radius()
	for i in boundary.contour.sources.size():
		var near := Geometry2D.get_closest_point_to_segment(
			screen, view * boundary.line[i], view * boundary.line[i + 1]
		)
		var distance := screen.distance_to(near)
		var index := boundary.contour.sources[i]
		if distance < best and _can_edit_edge(boundary, index):
			best = distance
			_set_element(-1, index)
	plugin.refresh()


func _set_element(point: int, segment: int) -> void:
	vertex = point
	edge = segment


func _key(event: InputEventKey) -> bool:
	var key := event.keycode if event.keycode != KEY_NONE else event.physical_keycode
	var focus := EditorInterface.get_base_control().get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return false
	if key == KEY_SHIFT:
		if _drag != Drag.NONE:
			_move(_last_screen, event.pressed)
			return true
		if placement != Place.NONE and has_cursor:
			_placement_cursor(_last_screen, event.pressed)
			plugin.refresh()
			return true
	if not event.pressed:
		return false
	if is_dragging() and (event.ctrl_pressed or event.meta_pressed) and key in [KEY_Z, KEY_Y]:
		# ドラッグだけを先に取り消し、履歴操作は Godot に渡す。
		cancel()
		return false
	if key == KEY_ESCAPE:
		if event.echo:
			return true
		if is_operating():
			cancel()
			return true
		if vertex >= 0 or edge >= 0:
			clear_element()
			plugin.refresh()
			return true
		if not selection.is_empty():
			plugin.select_object(null)
			return true
	if key == KEY_BACKSPACE and placement in [Place.WALL, Place.BOUNDARY]:
		if not draft.is_empty():
			draft.remove_at(draft.size() - 1)
			_placement_cursor(_last_screen, event.shift_pressed)
			plugin.refresh()
		return true
	if key in [KEY_ENTER, KEY_KP_ENTER] and placement == Place.BOUNDARY:
		EditorInterface.get_editor_toaster().push_toast("3点以上を置き、始点をクリックして外周を閉じる")
		return true
	if key in [KEY_ENTER, KEY_KP_ENTER] and placement == Place.WALL:
		_finish_wall()
		return true
	if is_operating():
		return key in [KEY_DELETE, KEY_D, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]
	if not selection.is_empty() and (event.ctrl_pressed or event.alt_pressed or event.meta_pressed) and (
		key in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]
	):
		return true
	if selection.is_empty() or event.alt_pressed:
		return false
	if event.ctrl_pressed or event.meta_pressed:
		if key != KEY_D or event.shift_pressed:
			return false
		if not event.echo:
			plugin.duplicate_selection()
		return true
	if key == KEY_DELETE:
		if not event.echo:
			if vertex >= 0:
				remove_vertex()
			elif edge < 0:
				plugin.delete_selection()
		return true
	var shifts := {
		KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT,
		KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN,
	}
	if not shifts.has(key) or selection.is_empty():
		return false
	var items := editable_selection()
	if items.is_empty():
		return true
	var snapping: bool = plugin.position_snap != event.shift_pressed
	var step: Vector2 = shifts[key] * (plugin.interval if snapping else 1.0)
	plugin.begin_preview(items)
	var deltas: Dictionary
	for item in items:
		var transform := _relative(item)
		transform.origin += step
		if selection.size() == 1:
			transform.origin = _snap(transform.origin, event.shift_pressed)
		deltas[item] = {&"transform": _local(item, transform)}
	plugin.preview_many(deltas)
	plugin.finish_preview(true)
	return true


func _right_click(screen: Vector2) -> bool:
	if placement == Place.WALL and draft.size() >= 2:
		_finish_wall()
		return true
	if is_operating():
		cancel()
		return true
	var handle: Dictionary
	if plugin.can_edit_canvas(selected) and not plugin.source_for(selected):
		handle = _handle_at(selected, screen)
	var item := selected if handle else _object_at(screen)
	if not item:
		return plugin.open_catalog(screen)
	if plugin.transform_problem(item):
		plugin.select_object(item)
		return true
	if selection.size() > 1 and selection.has(item):
		return plugin.open_context(screen)
	if item != selected:
		plugin.select_object(item)
	clear_element()
	var insert_at := Vector2.INF
	if item is Boundary and plugin.can_edit_canvas(item) and not handle:
		_select_section(item, screen)
	if item is Wall and plugin.can_edit_canvas(item) and not plugin.source_for(item):
		if handle.get("kind") == Drag.VERTEX:
			vertex = handle.index
		elif not handle or handle.kind == Drag.ARC:
			var hit := _insertion_at(item, screen)
			if handle:
				edge = handle.index
			elif hit:
				edge = hit.edge
			if hit and hit.edge == edge:
				insert_at = screen
	plugin.refresh()
	return plugin.open_context(screen, insert_at)


func _begin(item: Node2D, mode: Drag, screen: Vector2) -> void:
	_start_drag(mode, screen)
	_start_field = _relative(item)
	var in_field := _field_point(screen)
	_anchor_offset = _start_field.origin - in_field
	_start_angle = (in_field - _start_field.origin).angle()
	_start_local = Guides.projection(item).affine_inverse() * screen
	var items: Array[Node2D] = [item]
	plugin.begin_preview(items)


func _begin_group(mode: Drag, screen: Vector2, pivot: Vector2) -> void:
	_start_drag(mode, screen)
	_group_center = pivot
	_group_start.clear()
	var items := editable_selection()
	for item in items:
		_group_start[item] = _relative(item)
	plugin.begin_preview(items)


func _start_drag(mode: Drag, screen: Vector2) -> void:
	_drag = mode
	_start_screen = screen
	_last_screen = screen
	_changed = false


func _move_group(screen: Vector2, shift: bool) -> void:
	for item in _group_start:
		if not plugin.can_edit_canvas(item):
			cancel()
			return
	var start := _field_point(_start_screen)
	var current := _field_point(screen)
	var movement := _snap(current - start, shift)
	var angle := 0.0
	if _drag == Drag.ROTATE:
		angle = (start - _group_center).angle_to(current - _group_center)
		if plugin.angle_snap != shift:
			angle = snappedf(angle, deg_to_rad(plugin.angle_step))
	var deltas: Dictionary
	for item: Node2D in _group_start:
		var transform: Transform2D = _group_start[item]
		if _drag == Drag.MOVE:
			transform.origin += movement
		else:
			transform = _turned(transform, angle)
			transform.origin = _group_center + (transform.origin - _group_center).rotated(angle)
		deltas[item] = {&"transform": _local(item, transform)}
	plugin.preview_many(deltas)


func _move(screen: Vector2, shift: bool) -> void:
	if _drag == Drag.ROTATE:
		var origin := _group_center if not _group_start.is_empty() else _start_field.origin
		if screen.distance_to(Guides.projection(plugin.field) * origin) < _pick_radius():
			return
	_last_screen = screen
	if not _changed and _start_screen.distance_to(screen) < 4.0 * EditorInterface.get_editor_scale():
		return
	_changed = true
	candidate.clear()
	if not _group_start.is_empty():
		_move_group(screen, shift)
		return
	var data: Dictionary
	var item := selected
	if not plugin.can_edit_canvas(item):
		cancel()
		return
	var local := Guides.projection(item).affine_inverse() * screen
	var initial: Dictionary = plugin.preview_start(item)
	match _drag:
		Drag.VERTEX:
			var wall := item as Wall
			var full := initial.outline as Outline
			var desired := _start_field * (local + full.points[vertex] - _start_local)
			var half: Variant = initial[Mirrors.HALF]
			if plugin.endpoint_snap and not shift and not shared_vertex(wall) and (
				wall is Boundary or (not wall.closed and (vertex == 0 or (not half and vertex == full.points.size() - 1)))
			):
				candidate = near_endpoint(Guides.projection(plugin.field) * desired, item, func(point: Dictionary):
					return plugin.valid_edit(wall, _vertex_edit(wall, initial, point.position)))
			data = _vertex_edit(wall, initial, candidate.position if candidate else _snap(desired, shift))
		Drag.ARC:
			var full := initial.outline as Outline
			var next := (edge + 1) % full.points.size()
			var midpoint := Outline.arc_point(full.points[edge], full.points[next], full.bulges[edge], 0.5)
			var a := full.points[edge]
			var b := full.points[next]
			var bulge := Outline.bulge_at(a, b, midpoint + local - _start_local)
			var height := Guides.projection(item).basis_xform((b - a).orthogonal() * bulge * 0.5)
			if not shift and height.length() <= 5.0 * EditorInterface.get_editor_scale():
				bulge = 0.0
			data = _arc_edit(item, initial, bulge)
		Drag.MOVE:
			var transform := _start_field
			var desired := _field_point(screen) + _anchor_offset
			transform.origin = _snap(desired, shift)
			if item is Flipper and plugin.endpoint_snap and not shift:
				var anchor := Guides.projection(plugin.field) * desired
				candidate = near_endpoint(anchor, item, func(point: Dictionary):
					return not point.tangent.is_zero_approx())
				if candidate:
					transform.origin = candidate.position
					transform = _turned(transform, candidate.tangent.angle() - transform.x.angle())
			data = {&"transform": _local(item, transform)}
		Drag.ROTATE:
			var pointer := _field_point(screen) - _start_field.origin
			var initial_angle := _start_field.x.angle()
			var angle := initial_angle + angle_difference(_start_angle, pointer.angle())
			if plugin.angle_snap != shift:
				angle = snappedf(angle, deg_to_rad(plugin.angle_step))
			data = {&"transform": _local(item, _turned(_start_field, angle - initial_angle))}
		Drag.DIMENSION:
			var delta := local - _start_local
			var change := delta.x
			var limits: Vector2
			if item is Bumper:
				limits = Bumper.RADIUS_RANGE
			elif _dimension == &"length":
				limits = Flipper.LENGTH_RANGE
			else:
				limits = Flipper.LIMITS[_dimension]
				change = -delta.y if item.body_above_edge else delta.y
			var size := float(initial[_dimension])
			if not is_zero_approx(change):
				size = snappedf(size + change, PlayfieldObject.DIMENSION_STEP)
			data = {_dimension: clampf(size, limits.x, limits.y)}
	if not plugin.preview(item, data):
		candidate.clear()
		plugin.refresh()


func _vertex_edit(wall: Wall, start: Dictionary, desired: Vector2) -> Dictionary:
	var data := _edit_wall(wall, start)
	var outline := _source_outline(data)
	var transform := Mirrors.relative(plugin.field, wall, data.transform)
	var half: Variant = data[Mirrors.HALF]
	if half and _shared(half, vertex):
		desired.x = 0.0
	outline.points[vertex] = transform.affine_inverse() * desired
	return data


func _arc_edit(wall: Wall, start: Dictionary, bulge: float) -> Dictionary:
	var data := _edit_wall(wall, start)
	var half: Variant = data[Mirrors.HALF]
	var full := (wall.outline if start.is_empty() else start.outline) as Outline
	var key := Mirrors.seam(half, wall.closed, edge, full.points.size()) if half else &""
	if key.is_empty():
		_source_outline(data).bulges[edge] = clampf(bulge, -1.0, 1.0)
	else:
		half[key] = clampf(bulge, -1.0, 1.0)
	return data


func insert_vertex(screen: Vector2) -> bool:
	var wall := selected as Wall
	if not wall or not plugin.can_edit_canvas(wall) or plugin.source_for(wall):
		return false
	var hit := _insertion_at(wall, screen)
	if hit.is_empty():
		return false
	var full := wall.outline
	var data := _edit_wall(wall)
	var outline := _source_outline(data)
	var half: Variant = data[Mirrors.HALF]
	var chosen: int = hit.edge
	var next_vertex: int
	if hit.seam.is_empty():
		outline.split(chosen, hit.parameter)
		next_vertex = chosen + 1
	else:
		var next := (chosen + 1) % full.points.size()
		Mirrors.split_seam(half, hit.seam, Outline.arc_point(
			full.points[chosen], full.points[next], full.bulges[chosen], 0.5
		))
		next_vertex = 0 if hit.seam == &"begin" else outline.points.size() - 1
	if plugin.commit_edit("Insert Vertex", wall, data):
		_set_element(next_vertex, -1)
		plugin.refresh()
	return true


func _insertion_at(wall: Wall, screen: Vector2) -> Dictionary:
	var full := wall.outline
	var half: Dictionary = plugin.half_for(wall)
	var view := Guides.projection(wall)
	var local := view.affine_inverse() * screen
	var trims := full.corner_trims(wall.closed)
	var best := _pick_radius()
	var hit: Dictionary
	for index in full.edge_count(wall.closed):
		if full.kind(index) == Outline.Kind.FLIPPER or not _can_edit_edge(wall, index):
			continue
		var key := Mirrors.seam(half, wall.closed, index, full.points.size()) if half else &""
		var next := (index + 1) % full.points.size()
		var length := full.points[index].distance_to(full.points[next])
		var t := full.edge_parameter(index, local)
		if length < 0.001 or t <= (trims[index] + 0.001) / length or t >= 1.0 - (trims[next] + 0.001) / length:
			continue
		var point := Outline.arc_point(full.points[index], full.points[next], full.bulges[index], t)
		var distance := screen.distance_to(view * point)
		if distance < best:
			best = distance
			hit = {"edge": index, "parameter": t, "seam": key}
	return hit


func _place(screen: Vector2, shift: bool) -> void:
	_placement_cursor(screen, shift)
	match placement:
		Place.WALL, Place.BOUNDARY:
			if draft.size() >= 3 and cursor.is_equal_approx(draft[0]):
				_finish_wall(true)
				return
			if draft.is_empty() or not draft[-1].is_equal_approx(cursor):
				draft.append(cursor)
			plugin.refresh()
		Place.EXTEND:
			if not can_extend():
				cancel()
				return
			var wall := selected as Wall
			var data := _extension_at(wall, cursor)
			if data.is_empty():
				return
			if plugin.commit_edit("Extend Wall", wall, data):
				_set_element(0 if _extend_first else _vertex_count(wall) - 1, -1)
				placement = Place.NONE
				candidate.clear()
				plugin.refresh()
		Place.FLIPPER, Place.BUMPER:
			var item := preview_item
			var mode := placement
			var transform := placement_transform()
			preview_item = null
			placement = Place.NONE
			candidate.clear()
			plugin.place_item(item, mode, transform)


func _finish_wall(closed := false) -> void:
	if not plugin.can_place(plugin.field):
		cancel()
		return
	if draft.size() < 2:
		return
	if placement == Place.BOUNDARY:
		if not closed or draft.size() < 3:
			return
		if not plugin.prepare_boundary(preview_item, draft):
			return
	var data := draft.duplicate()
	var wall := preview_item as Wall
	preview_item = null
	placement = Place.NONE
	draft.clear()
	candidate.clear()
	if wall is Boundary and is_instance_valid(replacing):
		plugin.commit_edit("Redraw Boundary", replacing, {&"outline": wall.outline, Mirrors.HALF: null})
		replacing = null
		wall.free()
	elif wall is Boundary:
		plugin.place_item(wall, Place.BOUNDARY, Transform2D.IDENTITY)
	else:
		plugin.place_wall(wall, data, closed)


func _placement_cursor(screen: Vector2, shift: bool) -> void:
	var destination: Node2D = selected if placement == Place.EXTEND else plugin.field
	if not plugin.can_place(destination) or (placement == Place.EXTEND and not can_extend()):
		cancel()
		return
	_last_screen = screen
	cursor = _snap(_field_point(screen), shift)
	candidate.clear()
	if plugin.endpoint_snap and not shift and placement != Place.BUMPER:
		candidate = near_endpoint(screen, selected if placement == Place.EXTEND else null, func(point: Dictionary):
			if placement == Place.FLIPPER:
				return not point.tangent.is_zero_approx()
			if placement == Place.EXTEND:
				var data := _extension_at(selected, point.position)
				return not data.is_empty() and plugin.valid_edit(selected, data)
			return true)
		if candidate:
			cursor = candidate.position
	if placement in [Place.WALL, Place.BOUNDARY] and draft.size() >= 3:
		if screen.distance_to(Guides.projection(plugin.field) * draft[0]) < _pick_radius():
			cursor = draft[0]
			candidate.clear()
	has_cursor = true


func _extension_at(wall: Wall, point: Vector2) -> Dictionary:
	var data := _edit_wall(wall)
	var outline := _source_outline(data)
	var local := _relative(wall).affine_inverse() * point
	if local.is_equal_approx(outline.points[0 if _extend_first else -1]):
		return {}
	outline.extend(local, _extend_first)
	return data


func _object_at(screen: Vector2) -> Node2D:
	var boundary: Node2D
	for index in range(plugin.objects.size() - 1, -1, -1):
		var item := plugin.objects[index] as Node2D
		if plugin.can_select_canvas(item) and _hits(item, screen):
			if item is Boundary:
				boundary = item
			else:
				return item
	return boundary


func _hits(item: Node2D, screen: Vector2) -> bool:
	var view := Guides.projection(item)
	if not view.is_finite() or is_zero_approx(view.determinant()):
		return screen.distance_to(view.origin) < _pick_radius()
	if item is Boundary:
		for generated in item.flippers.values():
			if _hits(generated, screen):
				return true
	if item is Wall:
		var line: PackedVector2Array = view * item.line
		for index in range(1, line.size()):
			if screen.distance_to(Geometry2D.get_closest_point_to_segment(
				screen, line[index - 1], line[index]
			)) < _pick_radius():
				return true
		return false
	var local := view.affine_inverse() * screen
	if item is Flipper:
		return Geometry2D.is_point_in_polygon(local, item.polygon)
	return local.length() <= item.radius


func handles_for(item: Node2D) -> Array[Dictionary]:
	var view := Guides.projection(item)
	var handles: Array[Dictionary] = []
	if item is Wall:
		var shape := item.outline as Outline
		for index in _vertex_count(item):
			handles.append({"kind": Drag.VERTEX, "index": index, "point": view * shape.points[index]})
		for index in shape.edge_count(item.closed):
			if shape.kind(index) == Outline.Kind.FLIPPER or not _can_edit_edge(item, index):
				continue
			var a := shape.points[index]
			var b := shape.points[(index + 1) % shape.points.size()]
			var midpoint := Outline.arc_point(a, b, shape.bulges[index], 0.5)
			handles.append({"kind": Drag.ARC, "index": index, "point": view * midpoint})
	else:
		var dimensions := Guides.flipper_handles(item) if item is Flipper else {&"radius": Vector2(item.radius, 0)}
		for key: StringName in dimensions:
			handles.append({"kind": Drag.DIMENSION, "key": key, "point": view * dimensions[key]})
	return handles


func _handle_at(item: Node2D, screen: Vector2) -> Dictionary:
	var handles := handles_for(item)
	var best := _pick_radius()
	var result: Dictionary
	for handle in handles:
		var distance := screen.distance_to(handle.point)
		if distance < best:
			best = distance
			result = handle
	return result


func _vertex_count(wall: Wall) -> int:
	var half: Dictionary = plugin.half_for(wall)
	return wall.outline.points.size() if half.is_empty() else half.outline.points.size()


func _can_edit_edge(wall: Wall, index: int) -> bool:
	if index < 0 or index >= wall.outline.edge_count(wall.closed):
		return false
	var points := wall.outline.points
	if points[index].is_equal_approx(points[(index + 1) % points.size()]):
		return false
	var half: Dictionary = plugin.half_for(wall)
	return half.is_empty() or index < half.outline.points.size() - 1 or not Mirrors.seam(
		half, wall.closed, index, points.size()
	).is_empty()


func _shared(half: Dictionary, index: int) -> bool:
	return (half.first and index == 0) or (half.last and index == half.outline.points.size() - 1)


func _edit_wall(wall: Wall, original: Dictionary = {}) -> Dictionary:
	var state := Mirrors.snapshot(wall) if original.is_empty() else original.duplicate()
	if state[Mirrors.HALF] != null:
		var half: Dictionary = state[Mirrors.HALF].duplicate()
		half.outline = half.outline.copy()
		state[Mirrors.HALF] = half
	else:
		state.outline = state.outline.copy()
	return state


func _source_outline(data: Dictionary) -> Outline:
	var half: Variant = data[Mirrors.HALF]
	return (half.outline if half else data.outline) as Outline


func _local(node: Node2D, transform: Transform2D) -> Transform2D:
	return Mirrors.parent_transform(node).affine_inverse() * plugin.field.global_transform * transform


func _relative(node: Node2D) -> Transform2D:
	return Mirrors.relative(plugin.field, node, node.transform)


func _field_point(screen: Vector2) -> Vector2:
	return Guides.projection(plugin.field).affine_inverse() * screen


func _snap(point: Vector2, shift: bool) -> Vector2:
	return point.snapped(Vector2.ONE * plugin.interval) if plugin.position_snap != shift else point


func _pick_radius() -> float:
	return 9.0 * EditorInterface.get_editor_scale()


static func _turned(transform: Transform2D, radians: float) -> Transform2D:
	return Transform2D(transform.x.rotated(radians), transform.y.rotated(radians), transform.origin)
