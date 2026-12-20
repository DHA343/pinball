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

const PlayfieldObject = preload("res://pinball/playfield/playfield_object.gd")
const Boundary = preload("res://pinball/playfield/boundary/boundary.gd")
const Wall = preload("res://pinball/playfield/walls/wall.gd")
const Outline = preload("res://pinball/playfield/outline.gd")
const Flipper = preload("res://pinball/playfield/flippers/flipper.gd")
const Bumper = preload("res://pinball/playfield/bumpers/bumper.gd")
const Mirrors = preload("res://addons/playfield_editor/mirrors.gd")
const Guides = preload("res://addons/playfield_editor/guides.gd")

const Placement = preload("res://addons/playfield_editor/placement.gd")
const WallEdit = preload("res://addons/playfield_editor/wall_edit.gd")

var plugin: EditorPlugin
var walls: WallEdit
var placement_tool: Placement
var selected: Node2D
var selection: Array[Node2D] = []
var vertex := -1
var edge := -1
var hover: Dictionary
var rotation_pending := false

var candidate: Dictionary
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
	if not is_instance_valid(selected) or selected is not Wall or not plugin.can_edit_canvas(selected) or plugin.sync.source_for(selected):
		clear_element()
		return
	var wall := selected as Wall
	if vertex >= walls.vertex_count(wall):
		vertex = -1
	if edge >= 0 and not walls.can_edit_edge(wall, edge):
		edge = -1


func editable_selection(include_boundary := false) -> Array[Node2D]:
	var items: Array[Node2D] = []
	for item in selection:
		if not is_instance_valid(item) or (not include_boundary and item is Boundary):
			continue
		if plugin.sync.transform_problem(item):
			return []
		if plugin.can_edit_canvas(item) and not plugin.sync.source_for(item):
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
		pivot += relative(item).origin
	return pivot / items.size()


func rotation_center() -> Vector2:
	if selection.size() > 1:
		return group_pivot()
	if selected is Boundary or selected is Bumper or not plugin.can_edit_canvas(selected) or plugin.sync.source_for(selected):
		return Vector2.INF
	return relative(selected).origin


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
	if screen.distance_to(Guides.projection(plugin.field) * center) < pick_radius():
		return
	rotation_pending = false
	if selection.size() > 1:
		_begin_group(Drag.ROTATE, screen, center)
	else:
		_begin(selected, Drag.ROTATE, screen)
	plugin.update_overlays()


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
	return rotation_pending or is_dragging() or placement_tool.mode != Placement.Place.NONE


func cancel() -> void:
	_owns_press = false
	rotation_pending = false
	placement_tool.reset()
	hover = {}
	plugin.editing.cancel_slider()
	if _drag != Drag.NONE:
		plugin.editing.finish_preview(false)
	_drag = Drag.NONE
	_group_start.clear()
	candidate.clear()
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
		if placement_tool.mode != Placement.Place.NONE:
			placement_tool.update_cursor(mouse.position, mouse.shift_pressed)
			plugin.update_overlays()
		if _drag != Drag.NONE:
			if mouse.button_mask & MOUSE_BUTTON_MASK_LEFT:
				_move(mouse.position, mouse.shift_pressed)
			else:
				cancel()
			return true
		if _owns_press and mouse.button_mask & MOUSE_BUTTON_MASK_LEFT:
			return true
		if placement_tool.mode == Placement.Place.NONE:
			var next: Dictionary
			if plugin.can_edit_canvas(selected) and not plugin.sync.source_for(selected):
				next = _handle_at(selected, mouse.position)
			if next != hover:
				hover = next
				plugin.update_overlays()
		return placement_tool.mode != Placement.Place.NONE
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
		plugin.editing.finish_preview(_changed)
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
	if placement_tool.mode != Placement.Place.NONE:
		placement_tool.place(button.position, button.shift_pressed)
		return true
	_owns_press = _press(button)
	return _owns_press


func near_endpoint(screen: Vector2, source: Node2D, accepts := Callable()) -> Dictionary:
	var best := 14.0 * EditorInterface.get_editor_scale()
	var match_point: Dictionary
	var target: Node2D = plugin.sync.target_for(source) if source else null
	for node: Node2D in plugin.sync.objects:
		if node == source or node == target or node is not Wall or not node.is_visible_in_tree():
			continue
		var wall := node as Wall
		if wall.closed or wall.outline.points.size() < 2 or plugin.sync.transform_problem(wall):
			continue
		var view := Guides.projection(wall)
		for index: int in [0, wall.outline.points.size() - 1]:
			var point := wall.outline.points[index]
			var distance := screen.distance_to(view * point)
			if distance < best:
				var option := {
					"screen": view * point,
					"position": plugin.field.to_local(wall.to_global(point)),
					"tangent": relative(wall).basis_xform(-wall.outline.inward_at(index)),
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
					if plugin.sync.source_for(member) and not selection.has(plugin.sync.source_for(member)):
						return true
					if not editable_selection().is_empty():
						_begin_group(Drag.MOVE, screen, pivot)
					return true
	elif plugin.can_edit_canvas(item) and not plugin.sync.source_for(item):
		var wall := item as Wall
		var handle := _handle_at(item, screen)
		if wall and event.alt_pressed and not event.ctrl_pressed:
			if handle.get("kind") == Drag.VERTEX:
				set_element(handle.index, -1)
				if placement_tool.begin_extension():
					placement_tool.update_cursor(screen, false)
				plugin.refresh()
				return true
			if walls.insert_vertex(screen):
				return true
		if not handle.is_empty() and not event.alt_pressed:
			if event.ctrl_pressed and item is not Boundary:
				_begin(item, Drag.MOVE, screen)
				return true
			match int(handle.kind):
				Drag.VERTEX:
					set_element(handle.index, -1)
				Drag.ARC:
					set_element(-1, handle.index)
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
		elif plugin.can_edit_canvas(hit) and not plugin.sync.source_for(hit):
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
			if not walls.can_edit_edge(boundary, index):
				var half: Dictionary = plugin.sync.half_for(boundary)
				source = boundary.outline.points.size() - 2 - index + int(half.first)
			set_element(-1, source)
			plugin.refresh()
			return
	var best := pick_radius()
	for i in boundary.contour.sources.size():
		var near := Geometry2D.get_closest_point_to_segment(
			screen, view * boundary.line[i], view * boundary.line[i + 1]
		)
		var distance := screen.distance_to(near)
		var index := boundary.contour.sources[i]
		if distance < best and walls.can_edit_edge(boundary, index):
			best = distance
			set_element(-1, index)
	plugin.refresh()


func set_element(point: int, segment: int) -> void:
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
		if placement_tool.mode != Placement.Place.NONE and placement_tool.has_cursor:
			placement_tool.update_snap(event.pressed)
			plugin.update_overlays()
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
	if key == KEY_BACKSPACE and placement_tool.mode in [Placement.Place.WALL, Placement.Place.BOUNDARY]:
		placement_tool.undo_point(event.shift_pressed)
		return true
	if key in [KEY_ENTER, KEY_KP_ENTER] and placement_tool.mode == Placement.Place.BOUNDARY:
		EditorInterface.get_editor_toaster().push_toast("3点以上を置き、始点をクリックして外周を閉じる")
		return true
	if key in [KEY_ENTER, KEY_KP_ENTER] and placement_tool.mode == Placement.Place.WALL:
		placement_tool.finish_wall()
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
			plugin.editing.duplicate_selection()
		return true
	if key == KEY_DELETE:
		if not event.echo:
			if vertex >= 0:
				walls.remove_vertex()
			elif edge < 0:
				plugin.editing.delete_selection()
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
	plugin.editing.begin_preview(items)
	var deltas: Dictionary
	for item in items:
		var transform := relative(item)
		transform.origin += step
		if selection.size() == 1:
			transform.origin = snap(transform.origin, event.shift_pressed)
		deltas[item] = {&"transform": _local(item, transform)}
	plugin.editing.preview_many(deltas)
	plugin.editing.finish_preview(true)
	return true


func _right_click(screen: Vector2) -> bool:
	if placement_tool.mode == Placement.Place.WALL and placement_tool.draft.size() >= 2:
		placement_tool.finish_wall()
		return true
	if is_operating():
		cancel()
		return true
	var handle: Dictionary
	if plugin.can_edit_canvas(selected) and not plugin.sync.source_for(selected):
		handle = _handle_at(selected, screen)
	var item := selected if handle else _object_at(screen)
	if not item:
		return plugin.menus.open_catalog(screen)
	if plugin.sync.transform_problem(item):
		plugin.select_object(item)
		return true
	if selection.size() > 1 and selection.has(item):
		return plugin.menus.open_context(screen)
	if item != selected:
		plugin.select_object(item)
	clear_element()
	var insert_at := Vector2.INF
	if item is Boundary and plugin.can_edit_canvas(item) and not handle:
		_select_section(item, screen)
	if item is Wall and plugin.can_edit_canvas(item) and not plugin.sync.source_for(item):
		if handle.get("kind") == Drag.VERTEX:
			vertex = handle.index
		elif not handle or handle.kind == Drag.ARC:
			var hit := walls.insertion_at(item, screen)
			if handle:
				edge = handle.index
			elif hit:
				edge = hit.edge
			if hit and hit.edge == edge:
				insert_at = screen
	plugin.refresh()
	return plugin.menus.open_context(screen, insert_at)


func _begin(item: Node2D, mode: Drag, screen: Vector2) -> void:
	_start_drag(mode, screen)
	_start_field = relative(item)
	var in_field := field_point(screen)
	_anchor_offset = _start_field.origin - in_field
	_start_angle = (in_field - _start_field.origin).angle()
	_start_local = Guides.projection(item).affine_inverse() * screen
	var items: Array[Node2D] = [item]
	plugin.editing.begin_preview(items)


func _begin_group(mode: Drag, screen: Vector2, pivot: Vector2) -> void:
	_start_drag(mode, screen)
	_group_center = pivot
	_group_start.clear()
	var items := editable_selection()
	for item in items:
		_group_start[item] = relative(item)
	plugin.editing.begin_preview(items)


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
	var start := field_point(_start_screen)
	var current := field_point(screen)
	var movement := snap(current - start, shift)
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
	plugin.editing.preview_many(deltas)


func _move(screen: Vector2, shift: bool) -> void:
	if _drag == Drag.ROTATE:
		var origin := _group_center if not _group_start.is_empty() else _start_field.origin
		if screen.distance_to(Guides.projection(plugin.field) * origin) < pick_radius():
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
	var initial: Dictionary = plugin.editing.preview_start(item)
	match _drag:
		Drag.VERTEX:
			var wall := item as Wall
			var full := initial.outline as Outline
			var desired := _start_field * (local + full.points[vertex] - _start_local)
			var half: Variant = initial[Mirrors.HALF]
			if plugin.endpoint_snap and not shift and not walls.shared_vertex(wall) and (
				wall is Boundary or (not wall.closed and (vertex == 0 or (not half and vertex == full.points.size() - 1)))
			):
				candidate = near_endpoint(Guides.projection(plugin.field) * desired, item, func(point: Dictionary):
					return plugin.editing.valid_edit(wall, walls.vertex_edit(wall, initial, point.position)))
			data = walls.vertex_edit(wall, initial, candidate.position if candidate else snap(desired, shift))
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
			data = walls.arc_edit(item, initial, bulge)
		Drag.MOVE:
			var transform := _start_field
			var desired := field_point(screen) + _anchor_offset
			transform.origin = snap(desired, shift)
			if item is Flipper and plugin.endpoint_snap and not shift:
				var anchor := Guides.projection(plugin.field) * desired
				candidate = near_endpoint(anchor, item, func(point: Dictionary):
					return not point.tangent.is_zero_approx())
				if candidate:
					transform.origin = candidate.position
					transform = _turned(transform, candidate.tangent.angle() - transform.x.angle())
			data = {&"transform": _local(item, transform)}
		Drag.ROTATE:
			var pointer := field_point(screen) - _start_field.origin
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
	if not plugin.editing.preview(item, data):
		candidate.clear()
		plugin.refresh()


func _object_at(screen: Vector2) -> Node2D:
	var boundary: Node2D
	for index in range(plugin.sync.objects.size() - 1, -1, -1):
		var item := plugin.sync.objects[index] as Node2D
		if plugin.can_select_canvas(item) and _hits(item, screen):
			if item is Boundary:
				boundary = item
			else:
				return item
	return boundary


func _hits(item: Node2D, screen: Vector2) -> bool:
	var view := Guides.projection(item)
	if not view.is_finite() or is_zero_approx(view.determinant()):
		return screen.distance_to(view.origin) < pick_radius()
	if item is Boundary:
		for generated in item.flippers.values():
			if _hits(generated, screen):
				return true
	if item is Wall:
		var line: PackedVector2Array = view * item.line
		for index in range(1, line.size()):
			if screen.distance_to(Geometry2D.get_closest_point_to_segment(
				screen, line[index - 1], line[index]
			)) < pick_radius():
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
		for index in walls.vertex_count(item):
			handles.append({"kind": Drag.VERTEX, "index": index, "point": view * shape.points[index]})
		for index in shape.edge_count(item.closed):
			if shape.kind(index) == Outline.Kind.FLIPPER or not walls.can_edit_edge(item, index):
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
	var best := pick_radius()
	var result: Dictionary
	for handle in handles:
		var distance := screen.distance_to(handle.point)
		if distance < best:
			best = distance
			result = handle
	return result


func _local(node: Node2D, transform: Transform2D) -> Transform2D:
	return Mirrors.parent_transform(node).affine_inverse() * plugin.field.global_transform * transform


func relative(node: Node2D) -> Transform2D:
	return Mirrors.relative(plugin.field, node, node.transform)


func field_point(screen: Vector2) -> Vector2:
	return Guides.projection(plugin.field).affine_inverse() * screen


func snap(point: Vector2, shift: bool) -> Vector2:
	return point.snapped(Vector2.ONE * plugin.interval) if plugin.position_snap != shift else point


func pick_radius() -> float:
	return 9.0 * EditorInterface.get_editor_scale()


static func _turned(transform: Transform2D, radians: float) -> Transform2D:
	return Transform2D(transform.x.rotated(radians), transform.y.rotated(radians), transform.origin)
