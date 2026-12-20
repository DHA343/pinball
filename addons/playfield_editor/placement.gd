@tool
extends RefCounted

enum Place {
	NONE,
	WALL,
	FLIPPER,
	BUMPER,
	EXTEND,
	BOUNDARY,
}


const Wall = preload("res://pinball/playfield/walls/wall.gd")
const Boundary = preload("res://pinball/playfield/boundary/boundary.gd")
const Outline = preload("res://pinball/playfield/outline.gd")
const Flipper = preload("res://pinball/playfield/flippers/flipper.gd")
const Mirrors = preload("res://addons/playfield_editor/mirrors.gd")
const Guides = preload("res://addons/playfield_editor/guides.gd")

const Snapping = preload("res://addons/playfield_editor/snapping.gd")

var plugin: EditorPlugin
var snapping: Snapping
var mode: Place = Place.NONE
var replacing: Boundary
var draft: PackedVector2Array = PackedVector2Array()
var cursor: Vector2
var has_cursor: bool = false
var candidate: Dictionary
var preview_item: Node2D
var _last_screen: Vector2
var selected: Node2D:
	get: return plugin.selection.selected
var vertex: int:
	get: return plugin.selection.vertex
var _extend_first: bool = false


func reset() -> void:
	replacing = null
	if is_instance_valid(preview_item):
		preview_item.free()
	preview_item = null
	mode = Place.NONE
	draft.clear()
	candidate.clear()
	has_cursor = false


func start_placement(kind: int, origin: Vector2) -> void:
	if not plugin.can_place(plugin.field) or (kind == Place.BOUNDARY and plugin.field.has_boundary()):
		return
	_start(kind, plugin.new_item(kind), origin)
	plugin.canvas_overlay.grab_focus()
	plugin.selection.clear_element()
	plugin.refresh()


func redraw_boundary(item: Boundary) -> void:
	if not plugin.can_place(plugin.field) or plugin.field.get_boundary() != item or not plugin.can_select_canvas(item):
		return
	_start(Place.BOUNDARY, Boundary.new())
	replacing = item
	plugin.selection.clear_element()
	plugin.canvas_overlay.grab_focus()
	plugin.refresh()


func placement_transform() -> Transform2D:
	var angle := 0.0
	if mode == Place.FLIPPER and candidate:
		angle = candidate.tangent.angle()
	return Transform2D(angle, cursor)


func can_extend() -> bool:
	if selected is not Wall or not plugin.can_edit_canvas(selected) or plugin.sync.source_for(selected):
		return false
	var wall := selected as Wall
	return not wall.closed and (vertex == 0 or (
		plugin.sync.half_for(wall).is_empty() and vertex == wall.outline.points.size() - 1
	))


func begin_extension() -> bool:
	if not can_extend():
		return false
	_extend_first = vertex == 0
	_start(Place.EXTEND)
	return true


func place(screen: Vector2, shift: bool) -> void:
	update_cursor(screen, shift)
	match mode:
		Place.WALL, Place.BOUNDARY:
			if draft.size() >= 3 and cursor.is_equal_approx(draft[0]):
				finish_wall(true)
				return
			if draft.is_empty() or not draft[-1].is_equal_approx(cursor):
				draft.append(cursor)
			plugin.update_overlays()
		Place.EXTEND:
			if not can_extend():
				plugin.cancel_operation()
				return
			var wall := selected as Wall
			var data := _extension_at(wall, cursor)
			if data.is_empty():
				return
			if plugin.editing.commit_edit("Extend Wall", wall, data):
				plugin.selection.set_element(0 if _extend_first else plugin.walls.vertex_count(wall) - 1, -1)
				mode = Place.NONE
				candidate.clear()
				plugin.refresh()
		Place.FLIPPER, Place.BUMPER:
			var item := preview_item
			var chosen := mode
			var transform := placement_transform()
			preview_item = null
			mode = Place.NONE
			candidate.clear()
			_place_item(item, chosen, transform)


func finish_wall(closed := false) -> void:
	if not plugin.can_place(plugin.field):
		plugin.cancel_operation()
		return
	if draft.size() < 2:
		return
	if mode == Place.BOUNDARY:
		if not closed or draft.size() < 3:
			return
		if not _prepare_boundary(preview_item, draft):
			return
	var data := draft.duplicate()
	var wall := preview_item as Wall
	preview_item = null
	mode = Place.NONE
	draft.clear()
	candidate.clear()
	if wall is Boundary and is_instance_valid(replacing):
		plugin.editing.commit_edit("Redraw Boundary", replacing, {&"outline": wall.outline, Mirrors.HALF: null})
		replacing = null
		wall.free()
	elif wall is Boundary:
		_place_item(wall, Place.BOUNDARY, Transform2D.IDENTITY)
	else:
		_place_wall(wall, data, closed)


func undo_point(shift: bool) -> void:
	if not draft.is_empty():
		draft.remove_at(draft.size() - 1)
		update_snap(shift)
		plugin.update_overlays()


func update_snap(shift: bool) -> void:
	update_cursor(_last_screen, shift)


func update_cursor(screen: Vector2, shift: bool) -> void:
	var destination: Node2D = selected if mode == Place.EXTEND else plugin.field
	if not plugin.can_place(destination) or (mode == Place.EXTEND and not can_extend()):
		plugin.cancel_operation()
		return
	_last_screen = screen
	cursor = snapping.position(snapping.field_point(screen), shift)
	candidate.clear()
	if snapping.endpoints_enabled(shift) and mode != Place.BUMPER:
		candidate = snapping.near_endpoint(screen, selected if mode == Place.EXTEND else null, func(point: Dictionary):
			if mode == Place.FLIPPER:
				return not point.tangent.is_zero_approx()
			if mode == Place.EXTEND:
				var data := _extension_at(selected, point.position)
				return not data.is_empty() and plugin.editing.valid_edit(selected, data)
			return true)
		if candidate:
			cursor = candidate.position
	if mode in [Place.WALL, Place.BOUNDARY] and draft.size() >= 3:
		if screen.distance_to(Guides.projection(plugin.field) * draft[0]) < snapping.pick_radius():
			cursor = draft[0]
			candidate.clear()
	has_cursor = true


func _prepare_boundary(boundary: Boundary, points: PackedVector2Array) -> bool:
	if plugin.field.has_boundary() and (not is_instance_valid(replacing) or plugin.field.get_boundary() != replacing):
		EditorInterface.get_editor_toaster().push_toast("外周は盤面ごとに1つだけ作成できる")
		return false
	var shape := Outline.new()
	shape.points = points.duplicate()
	shape.radii.resize(points.size())
	shape.bulges.resize(points.size())
	shape.init_sections()
	var error := boundary.prepare(shape)
	if not error.is_empty():
		EditorInterface.get_editor_toaster().push_toast(error)
		return false
	boundary.outline = shape
	return true


func _place_wall(wall: Wall, points: PackedVector2Array, closed: bool) -> void:
	var outline := Outline.new()
	outline.points.clear()
	outline.radii.clear()
	outline.bulges.clear()
	for point in points:
		outline.append(point - points[0])
	wall.outline = outline
	wall.closed = closed
	plugin.editing.add_object(wall, "Wall", Transform2D(0.0, points[0]))


func _place_item(item: Node2D, kind: int, transform: Transform2D) -> void:
	plugin.editing.add_object(item, plugin.CATALOG[kind].name, transform)


func _start(
	kind: Place, item: Node2D = null, screen := Vector2.INF
) -> void:
	plugin.cancel_operation()
	mode = kind
	preview_item = item
	if item is Flipper:
		item.polygon = item.contour()
	if screen.is_finite():
		update_cursor(screen, Input.is_key_pressed(KEY_SHIFT))
	plugin.refresh()


func _extension_at(wall: Wall, point: Vector2) -> Dictionary:
	var data: Dictionary = plugin.walls.edit_wall(wall)
	var outline: Outline = plugin.walls.source_outline(data)
	var local: Vector2 = snapping.relative(wall).affine_inverse() * point
	if local.is_equal_approx(outline.points[0 if _extend_first else -1]):
		return {}
	outline.extend(local, _extend_first)
	return data
