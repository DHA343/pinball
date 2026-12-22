@tool
extends RefCounted

enum Mode {
	NONE,
	WALL,
	FLIPPER,
	BUMPER,
	EXTEND,
	BOUNDARY,
}

const Wall = preload("res://gameplay/playfield/walls/wall.gd")
const Boundary = preload("res://gameplay/playfield/boundary/playfield_boundary.gd")
const Outline = preload("res://gameplay/playfield/playfield_outline.gd")
const Flipper = preload("res://gameplay/playfield/flippers/flipper.gd")
const Mirrors = preload("res://addons/playfield_editor/mirrors.gd")
const Guides = preload("res://addons/playfield_editor/guides.gd")
const Snapping = preload("res://addons/playfield_editor/snapping.gd")
const Selection = preload("res://addons/playfield_editor/selection.gd")
const WallEdit = preload("res://addons/playfield_editor/wall_edit.gd")
const Editing = preload("res://addons/playfield_editor/editing.gd")
const MirrorSync = preload("res://addons/playfield_editor/mirror_sync.gd")

var plugin: EditorPlugin
var mirror_sync: MirrorSync
var editing: Editing
var wall_edit: WallEdit
var selection: Selection
var snapping: Snapping
var mode: Mode = Mode.NONE
var replacing: Boundary
var draft: PackedVector2Array = PackedVector2Array()
var cursor: Vector2
var has_cursor: bool = false
var candidate: Dictionary
var preview_item: Node2D
var selected: Node2D:
	get:
		return selection.selected
var vertex: int:
	get:
		return selection.vertex
var _last_screen: Vector2
var _extend_first: bool = false


func reset() -> void:
	replacing = null
	if is_instance_valid(preview_item):
		preview_item.free()
	preview_item = null
	mode = Mode.NONE
	draft.clear()
	candidate.clear()
	has_cursor = false


func start(kind: Mode, origin: Vector2) -> void:
	if (
		not plugin.can_place(plugin.field)
		or (kind == Mode.BOUNDARY and plugin.field.has_boundary())
	):
		return
	_start(kind, plugin.new_item(kind), origin)
	plugin.canvas_overlay.grab_focus()
	selection.clear_element()
	plugin.refresh()


func redraw_boundary(item: Boundary) -> void:
	if (
		not plugin.can_place(plugin.field)
		or plugin.field.get_boundary() != item
		or not plugin.can_select_canvas(item)
	):
		return
	_start(Mode.BOUNDARY, Boundary.new())
	replacing = item
	selection.clear_element()
	plugin.canvas_overlay.grab_focus()
	plugin.refresh()


func transform() -> Transform2D:
	var angle := 0.0
	if mode == Mode.FLIPPER and candidate:
		angle = candidate.tangent.angle()
	return Transform2D(angle, cursor)


func can_extend() -> bool:
	if (
		selected is not Wall
		or not plugin.can_edit_canvas(selected)
		or mirror_sync.source_for(selected)
	):
		return false
	var wall := selected as Wall
	return (
		not wall.closed
		and (
			vertex == 0
			or (mirror_sync.half_for(wall).is_empty() and vertex == wall.outline.points.size() - 1)
		)
	)


func begin_extension() -> bool:
	if not can_extend():
		return false
	_extend_first = vertex == 0
	_start(Mode.EXTEND)
	return true


func place(screen: Vector2, shift: bool) -> void:
	update_cursor(screen, shift)
	match mode:
		Mode.WALL, Mode.BOUNDARY:
			if draft.size() >= 3 and cursor.is_equal_approx(draft[0]):
				finish_wall(true)
				return
			if draft.is_empty() or not draft[-1].is_equal_approx(cursor):
				draft.append(cursor)
			plugin.update_overlays()
		Mode.EXTEND:
			if not can_extend():
				plugin.cancel_operation()
				return
			var wall := selected as Wall
			var data := _extension_at(wall, cursor)
			if data.is_empty():
				return
			if editing.commit_edit("Extend Wall", wall, data):
				selection.set_element(0 if _extend_first else wall_edit.vertex_count(wall) - 1, -1)
				mode = Mode.NONE
				candidate.clear()
				plugin.refresh()
		Mode.FLIPPER, Mode.BUMPER:
			var item := preview_item
			var chosen := mode
			var pose := transform()
			preview_item = null
			mode = Mode.NONE
			candidate.clear()
			_place_item(item, chosen, pose)


func finish_wall(closed := false) -> void:
	if not plugin.can_place(plugin.field):
		plugin.cancel_operation()
		return
	if draft.size() < 2:
		return
	if mode == Mode.BOUNDARY:
		if not closed or draft.size() < 3:
			return
		if not _prepare_boundary(preview_item, draft):
			return
	var data := draft.duplicate()
	var wall := preview_item as Wall
	preview_item = null
	mode = Mode.NONE
	draft.clear()
	candidate.clear()
	if wall is Boundary and is_instance_valid(replacing):
		editing.commit_edit(
			"Redraw Boundary", replacing, {&"outline": wall.outline, Mirrors.HALF: null}
		)
		replacing = null
		wall.free()
	elif wall is Boundary:
		_place_item(wall, Mode.BOUNDARY, Transform2D.IDENTITY)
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
	var destination: Node2D = selected if mode == Mode.EXTEND else plugin.field
	if not plugin.can_place(destination) or (mode == Mode.EXTEND and not can_extend()):
		plugin.cancel_operation()
		return
	_last_screen = screen
	cursor = snapping.position(snapping.field_point(screen), shift)
	candidate.clear()
	if snapping.endpoints_enabled(shift) and mode != Mode.BUMPER:
		candidate = snapping.near_endpoint(
			screen,
			selected if mode == Mode.EXTEND else null,
			func(point: Dictionary):
				if mode == Mode.FLIPPER:
					return not point.tangent.is_zero_approx()
				if mode == Mode.EXTEND:
					var data := _extension_at(selected, point.position)
					return not data.is_empty() and editing.valid_edit(selected, data)
				return true
		)
		if candidate:
			cursor = candidate.position
	if mode in [Mode.WALL, Mode.BOUNDARY] and draft.size() >= 3:
		if screen.distance_to(Guides.projection(plugin.field) * draft[0]) < snapping.pick_radius():
			cursor = draft[0]
			candidate.clear()
	has_cursor = true


func _prepare_boundary(boundary: Boundary, points: PackedVector2Array) -> bool:
	if (
		plugin.field.has_boundary()
		and (not is_instance_valid(replacing) or plugin.field.get_boundary() != replacing)
	):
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
	editing.add_object(wall, "Wall", Transform2D(0.0, points[0]))


func _place_item(item: Node2D, kind: Mode, pose: Transform2D) -> void:
	editing.add_object(item, plugin.CATALOG[kind].name, pose)


func _start(kind: Mode, item: Node2D = null, screen := Vector2.INF) -> void:
	plugin.cancel_operation()
	mode = kind
	preview_item = item
	if item is Flipper:
		item.polygon = item.contour()
	if screen.is_finite():
		update_cursor(screen, Input.is_key_pressed(KEY_SHIFT))
	plugin.refresh()


func _extension_at(wall: Wall, point: Vector2) -> Dictionary:
	var data: Dictionary = wall_edit.editable_state(wall)
	var outline: Outline = wall_edit.source_outline(data)
	var local: Vector2 = snapping.relative(wall).affine_inverse() * point
	if local.is_equal_approx(outline.points[0 if _extend_first else -1]):
		return {}
	outline.extend(local, _extend_first)
	return data
