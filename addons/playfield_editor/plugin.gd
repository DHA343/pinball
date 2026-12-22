@tool
extends EditorPlugin

const PlayfieldObject = preload("res://gameplay/playfield/playfield_object.gd")
const Boundary = preload("res://gameplay/playfield/boundary/playfield_boundary.gd")
const Wall = preload("res://gameplay/playfield/walls/wall.gd")
const Flipper = preload("res://gameplay/playfield/flippers/flipper.gd")
const BUMPER = preload("res://gameplay/playfield/bumpers/bumper.tscn")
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
const Settings = preload("res://addons/playfield_editor/settings.gd")
const Snapping = preload("res://addons/playfield_editor/snapping.gd")

const CATALOG := {
	Placement.Mode.BOUNDARY:
	{"category": "Boundary", "label": "Boundary", "name": "Boundary", "type": Boundary},
	Placement.Mode.WALL: {"category": "Wall", "label": "Wall", "name": "Wall", "type": Wall},
	Placement.Mode.FLIPPER:
	{"category": "Flipper", "label": "Standard", "name": "Flipper", "type": Flipper},
	Placement.Mode.BUMPER:
	{"category": "Bumper", "label": "Circle", "name": "Bumper", "type": BUMPER},
}

var preferences: Settings = Settings.new()
var snapping: Snapping = Snapping.new()
var field: Playfield
var selection: Selection = Selection.new()
var editing: Editing = Editing.new()
var mirror_sync: MirrorSync = MirrorSync.new()
var menus: Menus = Menus.new()
var wall_edit: WallEdit = WallEdit.new()
var placement: Placement = Placement.new()
var canvas_active: bool = false
var canvas_overlay: Control

var _canvas: Canvas = Canvas.new()
var _grid: Grid = Grid.new()
var _inspector: Inspector = Inspector.new()
var _native_canvas_input: bool = false


func _enter_tree() -> void:
	_connect_tools()
	var settings := EditorInterface.get_editor_settings()
	preferences.register(settings)
	preferences.changed.connect(_on_preferences_changed)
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
	preferences.changed.disconnect(_on_preferences_changed)
	editing.watch_history(null)
	EditorInterface.get_editor_settings().settings_changed.disconnect(_on_settings_changed)
	_canvas.cancel()
	mirror_sync.clear()
	get_tree().node_added.disconnect(_on_node_changed)
	get_tree().node_removed.disconnect(_on_node_changed)
	get_undo_redo().version_changed.disconnect(_on_history_changed)
	EditorInterface.get_selection().selection_changed.disconnect(_on_selection_changed)
	remove_inspector_plugin(_inspector)
	menus.dispose()
	_canvas.plugin = null
	_inspector.plugin = null


func _handles(object: Object) -> bool:
	return (
		is_instance_valid(field)
		and object is Node
		and (object == field or (object as Node).owner == field)
	)


func _make_visible(visible: bool) -> void:
	_native_canvas_input = visible


func _input(event: InputEvent) -> void:
	# Godot の2D入力転送は、プラグインが扱うオブジェクトの単一選択時に限られる。
	if not canvas_active or not is_instance_valid(field) or not is_instance_valid(canvas_overlay):
		return
	if (
		event is InputEventMouse
		and not _canvas.is_dragging()
		and _native_canvas_input
		and (EditorInterface.get_selection().get_selected_nodes().size() == 1)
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
		local_event = event.xformed_by(
			canvas_overlay.get_global_transform_with_canvas().affine_inverse()
		)
	elif (
		event is not InputEventKey
		or (not canvas_overlay.has_focus() and not _canvas.is_operating())
	):
		return
	if _canvas.input(local_event):
		viewport.set_input_as_handled()
		if (
			event is InputEventMouseButton
			and event.pressed
			and event.button_index == MOUSE_BUTTON_LEFT
		):
			canvas_overlay.grab_focus()


func _forward_canvas_gui_input(event: InputEvent) -> bool:
	if (
		not canvas_active
		or not is_instance_valid(field)
		or not is_instance_valid(canvas_overlay)
		or menus.is_open()
	):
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
	if preferences.show_area:
		var boundary := field.get_boundary() as Boundary
		if boundary and boundary.is_visible_in_tree() and boundary.problem.is_empty():
			Guides.area(overlay, boundary, view)
	if preferences.show_grid:
		_grid.draw(overlay, view, preferences)
	if preferences.show_axes:
		Guides.axes(overlay, view)
	var placing := placement.mode not in [Placement.Mode.NONE, Placement.Mode.EXTEND]
	if preferences.show_sweep and not placing:
		for item in selection.items:
			if is_instance_valid(item) and item is Flipper and item.is_visible_in_tree():
				Guides.sweep(overlay, item)
			elif is_instance_valid(item) and item is Boundary and item.is_visible_in_tree():
				for generated in item.flippers.values():
					Guides.sweep(overlay, generated)
	for item in mirror_sync.objects:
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
		mirror_sync.reindex()
		mirror_sync.flush_changes()


func cancel_operation() -> void:
	_canvas.cancel()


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
		mirror_sync.transform_problem(destination)
		if destination is Node2D
		else Transforms.problem(destination as CanvasItem)
	)
	if not issue:
		return true
	EditorInterface.get_editor_toaster().push_toast("%s に拡大縮小・せん断があるため配置できない" % issue.get_path())
	return false


func can_edit_canvas(item: Node2D) -> bool:
	if not can_select_canvas(item) or mirror_sync.transform_problem(item):
		return false
	if item is Boundary:
		return (
			item == field.get_boundary()
			and item.contour
			and item.contour.readable
			and item.mirror_readable()
		)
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
	selection.validate(wall_edit)
	_inspector.refresh()
	update_overlays()


func _connect_tools() -> void:
	editing.plugin = self
	mirror_sync.plugin = self
	mirror_sync.editing = editing
	menus.plugin = self
	wall_edit.plugin = self
	wall_edit.mirror_sync = mirror_sync
	wall_edit.editing = editing
	placement.plugin = self
	placement.mirror_sync = mirror_sync
	placement.editing = editing
	placement.wall_edit = wall_edit
	placement.selection = selection
	selection.plugin = self
	selection.mirror_sync = mirror_sync
	_canvas.selection = selection
	_canvas.plugin = self
	_canvas.mirror_sync = mirror_sync
	_canvas.editing = editing
	_canvas.wall_edit = wall_edit
	_canvas.placement_tool = placement
	_inspector.plugin = self
	_inspector.mirror_sync = mirror_sync
	snapping.plugin = self
	snapping.mirror_sync = mirror_sync
	snapping.preferences = preferences
	_canvas.snapping = snapping
	placement.snapping = snapping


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
	mirror_sync.clear()
	field = next
	menus.set_visible(is_instance_valid(field) and canvas_active)
	editing.watch_history(field)
	if field:
		mirror_sync.reindex()
		_on_selection_changed()
	refresh()


func _on_main_screen_changed(screen: String) -> void:
	canvas_active = screen == "2D"
	menus.set_visible(is_instance_valid(field) and canvas_active)
	for item in mirror_sync.objects:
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
		if mirror_sync.contains(node):
			selected.append(node)
	if selected.size() != nodes.size():
		selected.clear()
	if selection.items != selected:
		_canvas.cancel()
		selection.set_nodes(selected)
	refresh()


func _on_node_changed(node: Node) -> void:
	if node is PlayfieldObject:
		if (
			mirror_sync.contains(node)
			and (editing.is_previewing(node) or placement.replacing == node)
		):
			_canvas.cancel()
		mirror_sync.queue_reindex()


func _on_history_changed() -> void:
	var root := EditorInterface.get_edited_scene_root()
	if root != field:
		_on_scene_changed(root)
	elif field:
		mirror_sync.check_pair_changes()
		refresh()


func new_item(mode: int) -> Node2D:
	var factory: Variant = CATALOG[mode].type
	return factory.instantiate() if factory is PackedScene else factory.new()


func mode_for(item: Node2D) -> Placement.Mode:
	if item is Boundary:
		return Placement.Mode.BOUNDARY
	if item is Wall:
		return Placement.Mode.WALL
	if item is Flipper:
		return Placement.Mode.FLIPPER
	return Placement.Mode.BUMPER


func _on_settings_changed() -> void:
	preferences.read(EditorInterface.get_editor_settings())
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
	if not can_edit_canvas(item) or mirror_sync.source_for(item):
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
		Guides.handle(
			overlay, handle.point, style, solid, chosen, active or handle == _canvas.hover
		)


func _draw_placement(overlay: Control) -> void:
	var candidate := (
		_canvas.candidate if placement.mode == Placement.Mode.NONE else placement.candidate
	)
	if not candidate.is_empty():
		overlay.draw_arc(candidate.screen, 10, 0, TAU, 24, Guides.ACTIVE, 2, true)
	if placement.mode == Placement.Mode.NONE or not placement.has_cursor:
		return
	var view := Guides.projection(field)
	var current := view * placement.cursor
	if placement.mode in [Placement.Mode.FLIPPER, Placement.Mode.BUMPER]:
		Guides.shape(overlay, placement.preview_item, view * placement.transform(), Guides.TARGET)
	Guides.anchor(overlay, current, Guides.ACTIVE)
	if placement.mode in [Placement.Mode.WALL, Placement.Mode.BOUNDARY]:
		var line: PackedVector2Array = view * placement.draft
		line.append(current)
		if line.size() >= 2:
			overlay.draw_polyline(line, Guides.ACTIVE, 2, true)
	elif placement.mode == Placement.Mode.EXTEND and is_instance_valid(selection.selected):
		var wall := selection.selected as Wall
		var start := Guides.projection(wall) * wall.outline.points[selection.vertex]
		overlay.draw_line(start, current, Guides.ACTIVE, 2, true)


func _on_preferences_changed() -> void:
	menus.refresh()
	update_overlays()
