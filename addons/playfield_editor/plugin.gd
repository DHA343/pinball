@tool
extends EditorPlugin

const PlayfieldObject = preload("res://pinball/playfield/playfield_object.gd")
const Boundary = preload("res://pinball/playfield/boundary/boundary.gd")
const Wall = preload("res://pinball/playfield/walls/wall.gd")
const Flipper = preload("res://pinball/playfield/flippers/flipper.gd")
const BUMPER = preload("res://pinball/playfield/bumpers/bumper.tscn")
const Transforms = preload("res://addons/playfield_editor/transforms.gd")
const Editing = preload("res://addons/playfield_editor/editing.gd")
const MirrorSync = preload("res://addons/playfield_editor/mirror_sync.gd")
const Menus = preload("res://addons/playfield_editor/menus.gd")
const Placement = preload("res://addons/playfield_editor/placement.gd")
const WallEdit = preload("res://addons/playfield_editor/wall_edit.gd")
const Grid = preload("res://addons/playfield_editor/grid.gd")
const Guides = preload("res://addons/playfield_editor/guides.gd")
const Selection = preload("res://addons/playfield_editor/selection.gd")
const Canvas = preload("res://addons/playfield_editor/canvas.gd")
const Inspector = preload("res://addons/playfield_editor/inspector.gd")
const Toolbar = preload("res://addons/playfield_editor/toolbar.gd")

const SETTINGS := "playfield_editor"

const CATALOG := {
	Placement.Place.BOUNDARY: {"category": "Boundary", "label": "Boundary", "name": "Boundary", "type": Boundary},
	Placement.Place.WALL: {"category": "Wall", "label": "Wall", "name": "Wall", "type": Wall},
	Placement.Place.FLIPPER: {"category": "Flipper", "label": "Standard", "name": "Flipper", "type": Flipper},
	Placement.Place.BUMPER: {"category": "Bumper", "label": "Circle", "name": "Bumper", "type": BUMPER},
}

var field: Playfield
var selection: Selection = Selection.new()
var editing: Editing = Editing.new()
var sync: MirrorSync = MirrorSync.new()
var menus: Menus = Menus.new()
var walls: WallEdit = WallEdit.new()
var placement: Placement = Placement.new()
var interval := 16
var angle_step := 5.0
var position_snap := true
var angle_snap := true
var endpoint_snap := true
var show_grid := true
var show_sweep := true
var show_axes := true
var show_area := true

var canvas_active: bool = false
var canvas_overlay: Control

var _canvas: Canvas = Canvas.new()
var _grid: Grid = Grid.new()
var _inspector: Inspector = Inspector.new()
var _native_canvas_input := false


func _enter_tree() -> void:
	editing.plugin = self
	sync.plugin = self
	menus.plugin = self
	walls.plugin = self
	placement.plugin = self
	selection.plugin = self
	_canvas.selection = selection
	_canvas.plugin = self
	_canvas.walls = walls
	_canvas.placement_tool = placement
	_inspector.plugin = self
	_read_settings()
	var settings := EditorInterface.get_editor_settings()
	_grid.register(settings)
	settings.settings_changed.connect(_on_settings_changed)
	menus.build(_canvas)
	add_inspector_plugin(_inspector)
	set_force_draw_over_forwarding_enabled()
	scene_changed.connect(_on_scene_changed)
	main_screen_changed.connect(_on_main_screen_changed)
	canvas_active = true
	menus.set_visible(false)
	get_tree().node_added.connect(_on_node_changed)
	get_tree().node_removed.connect(_on_node_changed)
	get_undo_redo().version_changed.connect(_on_history_changed)
	EditorInterface.get_selection().selection_changed.connect(_on_selection_changed)
	_on_scene_changed(EditorInterface.get_edited_scene_root())


func _exit_tree() -> void:
	editing.watch_history(null)
	EditorInterface.get_editor_settings().settings_changed.disconnect(_on_settings_changed)
	_canvas.cancel()
	sync.clear()
	get_tree().node_added.disconnect(_on_node_changed)
	get_tree().node_removed.disconnect(_on_node_changed)
	get_undo_redo().version_changed.disconnect(_on_history_changed)
	EditorInterface.get_selection().selection_changed.disconnect(_on_selection_changed)
	remove_inspector_plugin(_inspector)
	menus.dispose()
	_canvas.plugin = null
	_inspector.plugin = null


func _handles(object: Object) -> bool:
	return is_instance_valid(field) and object is Node and (
		object == field or (object as Node).owner == field
	)


func _make_visible(visible: bool) -> void:
	_native_canvas_input = visible


func _input(event: InputEvent) -> void:
	# Godot の2D入力転送は、プラグインが扱うオブジェクトの単一選択時に限られる。
	if not canvas_active or not is_instance_valid(field) or not is_instance_valid(canvas_overlay):
		return
	if event is InputEventMouse and not _canvas.is_dragging() and _native_canvas_input and (
		EditorInterface.get_selection().get_selected_nodes().size() == 1
	):
		return
	if not canvas_overlay.is_visible_in_tree() or menus.is_open():
		if _canvas.is_dragging():
			_canvas.cancel()
		return
	var viewport := canvas_overlay.get_viewport()
	var local_event := event
	if event is InputEventMouse:
		if not _canvas.is_dragging():
			if menus.contains(event.position):
				return
			if not canvas_overlay.get_global_rect().has_point(event.position):
				return
			var hovered := viewport.gui_get_hovered_control()
			if hovered and hovered != canvas_overlay and not hovered.is_ancestor_of(canvas_overlay):
				return
		local_event = event.xformed_by(canvas_overlay.get_global_transform_with_canvas().affine_inverse())
	elif event is not InputEventKey or (not canvas_overlay.has_focus() and not _canvas.is_operating()):
		return
	if _canvas.input(local_event):
		viewport.set_input_as_handled()
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			canvas_overlay.grab_focus()


func _forward_canvas_gui_input(event: InputEvent) -> bool:
	if not canvas_active or not is_instance_valid(field) or not is_instance_valid(canvas_overlay) or menus.is_open():
		return false
	if event is InputEventMouse and not _canvas.is_dragging():
		if menus.contains(canvas_overlay.get_global_transform_with_canvas() * event.position):
			return false
	return _canvas.input(event)


func _forward_canvas_force_draw_over_viewport(overlay: Control) -> void:
	if not canvas_active or not is_instance_valid(field):
		return
	if canvas_overlay != overlay:
		canvas_overlay = overlay
		menus.attach_toolbar.call_deferred(overlay)
	var view := Guides.projection(field)
	if show_area:
		var boundary := field.get_boundary() as Boundary
		if boundary and boundary.is_visible_in_tree() and boundary.problem.is_empty():
			Guides.area(overlay, boundary, view)
	if show_grid:
		_grid.draw(overlay, view, interval, show_axes)
	if show_axes:
		Guides.axes(overlay, view)
	var placing := placement.mode not in [Placement.Place.NONE, Placement.Place.EXTEND]
	if show_sweep and not placing:
		for item in selection.items:
			if is_instance_valid(item) and item is Flipper and item.is_visible_in_tree():
				Guides.sweep(overlay, item)
			elif is_instance_valid(item) and item is Boundary and item.is_visible_in_tree():
				for generated in item.flippers.values():
					Guides.sweep(overlay, generated)
	for item in sync.objects:
		if not is_instance_valid(item) or not item.is_visible_in_tree():
			continue
		if placing or not selection.items.has(item):
			var category: String = CATALOG[mode_for(item)].category
			Guides.shape(overlay, item, Guides.projection(item), Guides.COLORS[category])
	if not placing:
		_draw_selection(overlay)
	_draw_placement(overlay)


func _apply_changes() -> void:
	if is_instance_valid(field):
		_canvas.cancel()
		sync.reindex()
		sync.flush_changes()


func canvas() -> Canvas:
	return _canvas


func select_object(item: Node2D, toggle := false) -> void:
	var editor_selection := EditorInterface.get_selection()
	if toggle:
		if editor_selection.get_selected_nodes().has(item):
			editor_selection.remove_node(item)
		else:
			editor_selection.add_node(item)
	else:
		editor_selection.clear()
		if item:
			editor_selection.add_node(item)
			EditorInterface.edit_node(item)
		else:
			EditorInterface.inspect_object(null)
	_on_selection_changed()


func can_place(destination: Node) -> bool:
	if not is_instance_valid(destination):
		return false
	var issue := (
		sync.transform_problem(destination) if destination is Node2D
		else Transforms.problem(destination as CanvasItem)
	)
	if not issue:
		return true
	EditorInterface.get_editor_toaster().push_toast(
		"%s に拡大縮小・せん断があるため配置できない" % issue.get_path()
	)
	return false


func can_edit_canvas(item: Node2D) -> bool:
	if not can_select_canvas(item) or sync.transform_problem(item):
		return false
	if item is Boundary:
		return item == field.get_boundary() and item.contour and item.contour.readable and item.mirror_readable()
	return true


func can_select_canvas(item: Node2D) -> bool:
	if not is_instance_valid(item) or item.owner != field or not item.is_visible_in_tree():
		return false
	var node: Node = item
	while node:
		if node.get_meta(&"_edit_lock_", false) or node.has_meta(&"_edit_group_"):
			return false
		if node == field:
			break
		node = node.get_parent()
	return true


func refresh() -> void:
	if not is_inside_tree():
		return
	selection.validate(walls)
	_inspector.refresh()
	update_overlays()


func _on_scene_changed(root: Node) -> void:
	var next := root as Playfield
	if next and float(next.get_meta(&"_playfield_axis_x", 0)) != 0:
		EditorInterface.get_editor_toaster().push_toast("旧ミラー軸が X=0 以外の盤面は移行が必要")
		next = null
	if field == next:
		refresh()
		return
	_canvas.cancel()
	selection.set_nodes([])
	menus.close()
	canvas_overlay = null
	sync.clear()
	field = next
	menus.set_visible(is_instance_valid(field) and canvas_active)
	editing.watch_history(field)
	if field:
		sync.reindex()
		_on_selection_changed()
	refresh()


func _on_main_screen_changed(screen: String) -> void:
	canvas_active = screen == "2D"
	menus.set_visible(is_instance_valid(field) and canvas_active)
	for item in sync.objects:
		if is_instance_valid(item):
			(item as PlayfieldObject).editor_outline = canvas_active
	if not canvas_active:
		_canvas.cancel()
		menus.close()
		canvas_overlay = null
	refresh()


func _on_selection_changed() -> void:
	if not is_instance_valid(field):
		return
	var nodes := EditorInterface.get_selection().get_selected_nodes()
	var selected: Array[Node2D] = []
	for node in nodes:
		if sync.contains(node):
			selected.append(node)
	if selected.size() != nodes.size():
		selected.clear()
	if selection.items != selected:
		_canvas.cancel()
		selection.set_nodes(selected)
	refresh()


func _on_node_changed(node: Node) -> void:
	if node is PlayfieldObject:
		if sync.contains(node) and (editing.is_previewing(node) or placement.replacing == node):
			_canvas.cancel()
		sync.queue_reindex()


func _on_history_changed() -> void:
	var root := EditorInterface.get_edited_scene_root()
	if root != field:
		_on_scene_changed(root)
	elif field:
		sync.check_pair_changes()
		refresh()


func new_item(mode: int) -> Node2D:
	var factory: Variant = CATALOG[mode].type
	return factory.instantiate() if factory is PackedScene else factory.new()


func mode_for(item: Node2D) -> Placement.Place:
	if item is Boundary:
		return Placement.Place.BOUNDARY
	if item is Wall:
		return Placement.Place.WALL
	if item is Flipper:
		return Placement.Place.FLIPPER
	return Placement.Place.BUMPER


func _on_settings_changed() -> void:
	_grid.read(EditorInterface.get_editor_settings())
	if canvas_active and is_instance_valid(field):
		update_overlays()


func _draw_selection(overlay: Control) -> void:
	for item in selection.items:
		if is_instance_valid(item) and item.is_visible_in_tree():
			Guides.shape(overlay, item, Guides.projection(item), Guides.TARGET)
	_canvas.draw_rotation(overlay)
	if selection.items.size() > 1:
		var pivot := _canvas.group_pivot()
		if _canvas.is_moving() and pivot.is_finite():
			Guides.anchor(overlay, Guides.projection(field) * pivot, Guides.ACTIVE)
		return
	var item := selection.selected
	if not is_instance_valid(item) or not item.is_visible_in_tree():
		return
	if not can_edit_canvas(item) or sync.source_for(item):
		return
	if item is Wall:
		Guides.wall(overlay, item, selection.edge)
		if item is Boundary and item.flippers.has(selection.edge):
			var generated: Flipper = item.flippers[selection.edge]
			Guides.shape(overlay, generated, Guides.projection(generated), Guides.ACTIVE)
			Guides.pivot_mark(overlay, generated)
	elif item is Flipper:
		Guides.pivot_mark(overlay, item)
	if _canvas.is_moving():
		Guides.anchor(overlay, Guides.projection(item).origin, Guides.ACTIVE)
	if _canvas.rotation_pending or _canvas.is_rotating():
		return
	for handle in _canvas.handles_for(item):
		var active := _canvas.is_active(handle)
		var solid := true
		var style := Guides.Handle.CIRCLE
		var chosen := active
		match int(handle.kind):
			Canvas.Drag.VERTEX:
				chosen = handle.index == selection.vertex
			Canvas.Drag.ARC:
				chosen = handle.index == selection.edge
				style = Guides.Handle.DIAMOND
				solid = item.outline.bulges[handle.index] != 0
			Canvas.Drag.DIMENSION:
				style = Guides.Handle.SQUARE
		Guides.handle(overlay, handle.point, style, solid, chosen, active or handle == _canvas.hover)


func _draw_placement(overlay: Control) -> void:
	var candidate := _canvas.candidate if placement.mode == Placement.Place.NONE else placement.candidate
	if not candidate.is_empty():
		overlay.draw_arc(candidate.screen, 10, 0, TAU, 24, Guides.ACTIVE, 2, true)
	if placement.mode == Placement.Place.NONE or not placement.has_cursor:
		return
	var view := Guides.projection(field)
	var current := view * placement.cursor
	if placement.mode in [Placement.Place.FLIPPER, Placement.Place.BUMPER]:
		Guides.shape(overlay, placement.preview_item, view * placement.placement_transform(), Guides.TARGET)
	Guides.anchor(overlay, current, Guides.ACTIVE)
	if placement.mode in [Placement.Place.WALL, Placement.Place.BOUNDARY]:
		var line: PackedVector2Array = view * placement.draft
		line.append(current)
		if line.size() >= 2:
			overlay.draw_polyline(line, Guides.ACTIVE, 2, true)
	elif placement.mode == Placement.Place.EXTEND and is_instance_valid(selection.selected):
		var wall := selection.selected as Wall
		var start := Guides.projection(wall) * wall.outline.points[selection.vertex]
		overlay.draw_line(start, current, Guides.ACTIVE, 2, true)


func _read_settings() -> void:
	var settings := EditorInterface.get_editor_settings()
	for key: String in [
		"interval", "angle_step", "position_snap", "angle_snap", "endpoint_snap",
		"show_grid", "show_sweep", "show_area", "show_axes",
	]:
		if settings.get_project_metadata(SETTINGS, key, "") == "":
			var previous: Variant = settings.get_project_metadata("playfield_workbench", key, "")
			if previous != "":
				settings.set_project_metadata(SETTINGS, key, previous)
	interval = int(settings.get_project_metadata(SETTINGS, "interval", 16))
	if not Toolbar.STEPS.has(interval):
		interval = 16
	angle_step = clampf(float(settings.get_project_metadata(SETTINGS, "angle_step", 5.0)), 0.5, 90.0)
	position_snap = bool(settings.get_project_metadata(SETTINGS, "position_snap", true))
	angle_snap = bool(settings.get_project_metadata(SETTINGS, "angle_snap", true))
	endpoint_snap = bool(settings.get_project_metadata(SETTINGS, "endpoint_snap", true))
	if not Toolbar.ANGLES.has(angle_step):
		angle_step = 5.0
	show_grid = bool(settings.get_project_metadata(SETTINGS, "show_grid", true))
	show_sweep = bool(settings.get_project_metadata(SETTINGS, "show_sweep", true))
	show_area = bool(settings.get_project_metadata(SETTINGS, "show_area", true))
	show_axes = bool(settings.get_project_metadata(SETTINGS, "show_axes", true))


func set_preference(key: StringName, value: Variant) -> void:
	set(key, value)
	EditorInterface.get_editor_settings().set_project_metadata(SETTINGS, key, value)
	menus.refresh()
	update_overlays()
