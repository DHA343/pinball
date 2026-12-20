@tool
extends EditorPlugin

enum Context {
	WALL,
	PASSAGE,
	GAP,
	FLIPPER,
	REMOVE,
	EXTEND,
	INSERT,
	PAIR,
	INTERNAL,
	UNLINK,
	PEER,
	ROTATE,
	UNROUND,
	STRAIGHT,
	COPY,
	DELETE,
}

const PlayfieldObject = preload("res://pinball/playfield/playfield_object.gd")
const Boundary = preload("res://pinball/playfield/boundary/boundary.gd")
const Wall = preload("res://pinball/playfield/walls/wall.gd")
const Outline = preload("res://pinball/playfield/outline.gd")
const Flipper = preload("res://pinball/playfield/flippers/flipper.gd")
const BUMPER = preload("res://pinball/playfield/bumpers/bumper.tscn")
const Mirrors = preload("res://addons/playfield_editor/mirrors.gd")
const Transforms = preload("res://addons/playfield_editor/transforms.gd")
const Grid = preload("res://addons/playfield_editor/grid.gd")
const Guides = preload("res://addons/playfield_editor/guides.gd")
const Canvas = preload("res://addons/playfield_editor/canvas.gd")
const Inspector = preload("res://addons/playfield_editor/inspector.gd")
const Toolbar = preload("res://addons/playfield_editor/toolbar.gd")

const SETTINGS := "playfield_editor"

const CATALOG := {
	Canvas.Place.BOUNDARY: {"category": "Boundary", "label": "Boundary", "name": "Boundary", "type": Boundary},
	Canvas.Place.WALL: {"category": "Wall", "label": "Wall", "name": "Wall", "type": Wall},
	Canvas.Place.FLIPPER: {"category": "Flipper", "label": "Standard", "name": "Flipper", "type": Flipper},
	Canvas.Place.BUMPER: {"category": "Bumper", "label": "Circle", "name": "Bumper", "type": BUMPER},
}

var field: Playfield
var objects: Array[Node2D] = []
var interval := 16
var angle_step := 5.0
var position_snap := true
var angle_snap := true
var endpoint_snap := true
var show_grid := true
var show_sweep := true
var show_axes := true
var show_area := true

var _index: Dictionary[String, Node2D]
var _known: Dictionary[String, Node2D]
var _pending: Dictionary
var _synced: Dictionary
var _transforms := Transforms.new()
var _last_notice := -2000
var _queued_index := false
var _busy := false
var _canvas := Canvas.new()
var _grid := Grid.new()
var _inspector := Inspector.new()
var _preview_start: Dictionary
var _preview_last: Dictionary
var _preview_invalid: Node2D
var _scene_history: UndoRedo
var _history_version: int

var _toolbar: Toolbar
var _add_button: Button
var _add_menu: PopupMenu
var _menu_origin: Vector2
var _context: PopupMenu
var _context_insert: Vector2
var _overlay: Control
var _canvas_active := false
var _native_canvas_input := false


func _enter_tree() -> void:
	_canvas.plugin = self
	_inspector.plugin = self
	_read_settings()
	var settings := EditorInterface.get_editor_settings()
	_grid.register(settings)
	settings.settings_changed.connect(_on_settings_changed)
	_build_menus()
	add_inspector_plugin(_inspector)
	set_force_draw_over_forwarding_enabled()
	scene_changed.connect(_on_scene_changed)
	main_screen_changed.connect(_on_main_screen_changed)
	_canvas_active = true
	get_tree().node_added.connect(_on_node_changed)
	get_tree().node_removed.connect(_on_node_changed)
	get_undo_redo().version_changed.connect(_on_history_changed)
	EditorInterface.get_selection().selection_changed.connect(_on_selection_changed)
	_on_scene_changed(EditorInterface.get_edited_scene_root())


func _exit_tree() -> void:
	_watch_history(null)
	EditorInterface.get_editor_settings().settings_changed.disconnect(_on_settings_changed)
	_canvas.cancel()
	_disconnect_objects()
	get_tree().node_added.disconnect(_on_node_changed)
	get_tree().node_removed.disconnect(_on_node_changed)
	get_undo_redo().version_changed.disconnect(_on_history_changed)
	EditorInterface.get_selection().selection_changed.disconnect(_on_selection_changed)
	remove_inspector_plugin(_inspector)
	if is_instance_valid(_toolbar):
		_toolbar.free()
	if is_instance_valid(_add_button):
		_add_button.free()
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
	if not _canvas_active or not is_instance_valid(field) or not is_instance_valid(_overlay):
		return
	if event is InputEventMouse and not _canvas.is_dragging() and _native_canvas_input and (
		EditorInterface.get_selection().get_selected_nodes().size() == 1
	):
		return
	if not _overlay.is_visible_in_tree() or _menu_open():
		if _canvas.is_dragging():
			_canvas.cancel()
		return
	var viewport := _overlay.get_viewport()
	var local_event := event
	if event is InputEventMouse:
		if not _canvas.is_dragging():
			if _over_menu(event.position):
				return
			if not _overlay.get_global_rect().has_point(event.position):
				return
			var hovered := viewport.gui_get_hovered_control()
			if hovered and hovered != _overlay and not hovered.is_ancestor_of(_overlay):
				return
		local_event = event.xformed_by(_overlay.get_global_transform_with_canvas().affine_inverse())
	elif event is not InputEventKey or (not _overlay.has_focus() and not _canvas.is_operating()):
		return
	if _canvas.input(local_event):
		viewport.set_input_as_handled()
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_overlay.grab_focus()


func _forward_canvas_gui_input(event: InputEvent) -> bool:
	if not _canvas_active or not is_instance_valid(field) or not is_instance_valid(_overlay) or _menu_open():
		return false
	if event is InputEventMouse and not _canvas.is_dragging():
		if _over_menu(_overlay.get_global_transform_with_canvas() * event.position):
			return false
	return _canvas.input(event)


func _forward_canvas_force_draw_over_viewport(overlay: Control) -> void:
	if not _canvas_active or not is_instance_valid(field):
		return
	if _overlay != overlay:
		_overlay = overlay
		_attach_toolbar.call_deferred(overlay)
	var view := Guides.projection(field)
	if show_area:
		var boundary := field.get_boundary() as Boundary
		if boundary and boundary.is_visible_in_tree() and boundary.problem.is_empty():
			Guides.area(overlay, boundary, view)
	if show_grid:
		_grid.draw(overlay, view, interval, show_axes)
	if show_axes:
		Guides.axes(overlay, view)
	var placing := _canvas.placement not in [Canvas.Place.NONE, Canvas.Place.EXTEND]
	if show_sweep and not placing:
		for item in _canvas.selection:
			if is_instance_valid(item) and item is Flipper and item.is_visible_in_tree():
				Guides.sweep(overlay, item)
			elif is_instance_valid(item) and item is Boundary and item.is_visible_in_tree():
				for generated in item.flippers.values():
					Guides.sweep(overlay, generated)
	for item in objects:
		if not is_instance_valid(item) or not item.is_visible_in_tree():
			continue
		if placing or not _canvas.selection.has(item):
			var category: String = CATALOG[_mode_for(item)].category
			Guides.shape(overlay, item, Guides.projection(item), Guides.COLORS[category])
	if not placing:
		_draw_selection(overlay)
	_draw_placement(overlay)


func _apply_changes() -> void:
	if is_instance_valid(field):
		_canvas.cancel()
		_reindex()
		_flush_changes()


func canvas() -> RefCounted:
	return _canvas


func has_relation(item: Node2D) -> bool:
	return not half_for(item).is_empty() or not _relation(item).is_empty()


func valid_edit(item: Node2D, delta: Dictionary) -> bool:
	var state := Mirrors.snapshot(item)
	state.merge(delta, true)
	return not _materialize(item, state).is_empty()


func half_for(item: Node2D) -> Dictionary:
	if item is Boundary and not item.mirror_readable():
		return {}
	return item.get_meta(Mirrors.HALF, {})


func target_for(item: Node2D) -> Node2D:
	if not is_instance_valid(field) or not is_instance_valid(item):
		return null
	var id := String(item.get_meta(Mirrors.ID, ""))
	if _index.get(id) != item:
		return null
	var pairs: Dictionary = field.get_meta(Mirrors.PAIRS, {})
	return _index.get(pairs.get(id, ""))


func source_for(item: Node2D) -> Node2D:
	if not is_instance_valid(field) or not is_instance_valid(item):
		return null
	var id := String(item.get_meta(Mirrors.ID, ""))
	if _index.get(id) != item:
		return null
	var pairs: Dictionary = field.get_meta(Mirrors.PAIRS, {})
	var key: Variant = pairs.find_key(id)
	return _index.get(key) if key != null else null


func select_object(item: Node2D, toggle := false) -> void:
	var selection := EditorInterface.get_selection()
	if toggle:
		if selection.get_selected_nodes().has(item):
			selection.remove_node(item)
		else:
			selection.add_node(item)
	else:
		selection.clear()
		if item:
			selection.add_node(item)
			EditorInterface.edit_node(item)
		else:
			EditorInterface.inspect_object(null)
	_on_selection_changed()


func transform_problem(item: Node2D) -> CanvasItem:
	var issue := Transforms.problem(item)
	if issue:
		return issue
	var peer := target_for(item)
	if not peer:
		peer = source_for(item)
	if peer:
		issue = Transforms.problem(peer)
		if issue:
			return issue
	# top_level でも盤面座標への変換にはルートの逆変換を使う。
	return Transforms.problem(field)


func can_place(destination: Node) -> bool:
	if not is_instance_valid(destination):
		return false
	var issue := transform_problem(destination) if destination is Node2D else Transforms.problem(destination as CanvasItem)
	if not issue:
		return true
	EditorInterface.get_editor_toaster().push_toast(
		"%s に拡大縮小・せん断があるため配置できない" % issue.get_path()
	)
	return false


func can_edit_canvas(item: Node2D) -> bool:
	if not can_select_canvas(item) or transform_problem(item):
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
	if not is_instance_valid(_toolbar):
		return
	_toolbar.visible = is_instance_valid(field) and _canvas_active
	_add_button.visible = _toolbar.visible
	_canvas.validate_selection()
	_inspector.refresh()
	update_overlays()


func start_placement(mode: int) -> void:
	if not can_place(field) or (mode == Canvas.Place.BOUNDARY and field.has_boundary()):
		return
	_canvas.start_placement(mode, _new_item(mode), _menu_origin)
	_overlay.grab_focus()
	_canvas.clear_element()
	refresh()


func reset_boundary_transform(item: Boundary) -> void:
	var before := {&"transform": item.transform, &"top_level": item.top_level}
	var after := {&"transform": Transform2D.IDENTITY, &"top_level": false}
	_commit_states("Reset Boundary Transform", {item: before}, {item: after})
	_queue_reindex()


func redraw_boundary(item: Boundary) -> void:
	if not can_place(field) or field.get_boundary() != item or not can_select_canvas(item):
		return
	_canvas.start_placement(Canvas.Place.BOUNDARY, Boundary.new())
	_canvas.replacing = item
	_canvas.clear_element()
	_overlay.grab_focus()
	refresh()


func prepare_boundary(boundary: Boundary, points: PackedVector2Array) -> bool:
	if field.has_boundary() and (not is_instance_valid(_canvas.replacing) or field.get_boundary() != _canvas.replacing):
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


func begin_preview(items: Array[Node2D]) -> void:
	_preview_invalid = null
	for item in items:
		_preview_start[item] = Mirrors.snapshot(item)
		var target := target_for(item)
		if target:
			_preview_start[target] = Mirrors.snapshot(target)


func preview_start(item: Node2D) -> Dictionary:
	return _preview_start[item]


func preview(item: Node2D, delta: Dictionary) -> bool:
	return preview_many({item: delta})


func preview_many(deltas: Dictionary) -> bool:
	var states: Dictionary
	for item: Node2D in deltas:
		var state := _preview_start[item].duplicate() as Dictionary
		state.merge(deltas[item], true)
		state = _materialize(item, state)
		if state.is_empty():
			_preview_invalid = item
			return false
		states[item] = state
		var target := target_for(item)
		if target:
			states[target] = Mirrors.object_state(field, target, item, state)
	_preview_invalid = null
	_busy = true
	for item: Node2D in states:
		Mirrors.apply(item, states[item])
	_preview_last = states
	_busy = false
	refresh()
	return true


func finish_preview(commit: bool) -> void:
	if _preview_start.is_empty():
		return
	for item in _preview_start:
		if not is_instance_valid(item) or transform_problem(item):
			commit = false
	var before := _preview_start
	var invalid := _preview_invalid
	if is_instance_valid(invalid) and invalid is Boundary:
		commit = false
		_notify_invalid(invalid)
	_preview_start = {}
	_preview_last = {}
	_preview_invalid = null
	if commit:
		var after: Dictionary
		for item: Node2D in before:
			if is_instance_valid(item):
				after[item] = Mirrors.snapshot(item)
				_transforms.accept(item)
		_commit_states("Edit Playfield", before, after, false)
		if is_instance_valid(invalid):
			_notify_invalid(invalid)
	else:
		_busy = true
		for item: Node2D in before:
			if is_instance_valid(item):
				Mirrors.apply(item, before[item])
		_busy = false
	refresh()


func commit_edit(title: String, item: Node2D, delta: Dictionary) -> bool:
	if item.owner != field or source_for(item) or transform_problem(item):
		return false
	var before := Mirrors.snapshot(item)
	var state := before.duplicate()
	state.merge(delta, true)
	state = _materialize(item, state)
	if state.is_empty():
		_notify_invalid(item)
		refresh()
		return false
	var old := {item: before}
	var next := {item: state}
	var target := target_for(item)
	if target:
		old[target] = Mirrors.snapshot(target)
		next[target] = Mirrors.object_state(field, target, item, state)
	_commit_states(title, old, next)
	refresh()
	return true


func _commit_states(
	title: String, before: Dictionary, after: Dictionary, execute := true
) -> void:
	var changed := false
	for item: Node2D in after:
		for key: StringName in after[item]:
			if not Mirrors.equal(before[item][key], after[item][key]):
				changed = true
				break
	if not changed:
		return
	var history := get_undo_redo()
	history.create_action(title, UndoRedo.MERGE_DISABLE, field)
	for item: Node2D in after:
		_record(history, item, before[item], after[item])
	history.commit_action(execute)


func _notify_invalid(item: Node2D) -> void:
	if item is Boundary:
		EditorInterface.get_editor_toaster().push_toast("外周の形状または内部ミラーが成立しないため変更を取り消した")
		return
	EditorInterface.get_editor_toaster().push_toast(
		"%s：内部ミラーの形状を維持できない" % item.name
	)


func place_wall(wall: Wall, points: PackedVector2Array, closed: bool) -> void:
	var outline := Outline.new()
	outline.points.clear()
	outline.radii.clear()
	outline.bulges.clear()
	for point in points:
		outline.append(point - points[0])
	wall.outline = outline
	wall.closed = closed
	_add_object(wall, "Wall", Transform2D(0.0, points[0]))


func place_item(item: Node2D, mode: int, transform: Transform2D) -> void:
	_add_object(item, CATALOG[mode].name, transform)


func open_catalog(position := Vector2.INF) -> bool:
	_add_menu.set_item_disabled(_add_menu.get_item_index(Canvas.Place.BOUNDARY), field.has_boundary())
	if position.is_finite():
		_add_menu.position = Vector2i(_overlay.get_screen_transform() * position)
	else:
		_add_menu.position = Vector2i(_add_button.get_screen_position() + Vector2.DOWN * _add_button.size.y)
	_menu_origin = position
	_add_menu.popup()
	return true


func open_context(position: Vector2, insert_at := Vector2.INF) -> bool:
	var item := _canvas.selected
	_context.clear()
	if item and not can_edit_canvas(item):
		return true
	if item and source_for(item):
		_context.add_item("Select Source", Context.PEER)
		_context.add_item("Unlink Mirror", Context.UNLINK)
	else:
		if item:
			_wall_commands(item, insert_at)
			if _context.item_count:
				_context.add_separator()
			if has_relation(item):
				if target_for(item):
					_context.add_item("Select Target", Context.PEER)
				_context.add_item("Unlink Mirror", Context.UNLINK)
			else:
				if item is not Boundary:
					_context.add_item("Object Mirror", Context.PAIR)
				if item is Wall and not Mirrors.new_half(
					item.outline, item.closed, Mirrors.relative(field, item, item.transform)
				).is_empty():
					_context.add_item("Internal Mirror", Context.INTERNAL)
		if not _canvas.editable_selection(true).is_empty():
			if _context.item_count:
				_context.add_separator()
			if _canvas.rotation_center().is_finite():
				_context.add_item("Rotate", Context.ROTATE)
			if not _canvas.editable_selection().is_empty():
				_context.add_item("Duplicate", Context.COPY)
			var label := "Delete Wall" if item is Wall else "Delete"
			_context.add_item("Delete Boundary" if item is Boundary else label, Context.DELETE)
	if _context.item_count:
		_context.reset_size()
		_context.position = Vector2i(_overlay.get_screen_transform() * position)
		_context.popup()
	return true


func _wall_commands(item: Node2D, insert_at: Vector2) -> void:
	if item is not Wall:
		return
	if _canvas.vertex >= 0:
		if item.outline.radii[_canvas.vertex] > 0:
			_context.add_item("Remove Rounding", Context.UNROUND)
		if _canvas.can_extend():
			_context.add_item("Extend", Context.EXTEND)
		if _canvas.can_remove_vertex():
			_context.add_item("Delete Vertex", Context.REMOVE)
	elif _canvas.edge >= 0:
		if item is Boundary:
			var reason := _canvas.flipper_restriction(item, _canvas.edge)
			for kind in Outline.Kind.values():
				_context.add_radio_check_item(Guides.KINDS[kind], Context.WALL + kind)
				_context.set_item_checked(_context.item_count - 1, item.outline.kind(_canvas.edge) == kind)
			if not reason.is_empty():
				_context.set_item_disabled(_context.item_count - 1, true)
				_context.set_item_tooltip(_context.item_count - 1, reason)
			if item.outline.bulges[_canvas.edge] != 0 or insert_at.is_finite():
				_context.add_separator()
		if item.outline.bulges[_canvas.edge] != 0:
			_context.add_item("Straighten", Context.STRAIGHT)
		if insert_at.is_finite():
			_context.add_item("Insert Vertex", Context.INSERT)
			_context_insert = insert_at


func duplicate_selection() -> void:
	var items := _canvas.editable_selection()
	if items.is_empty():
		return
	var copies: Array[Node2D] = []
	var history := get_undo_redo()
	history.create_action("Duplicate Object", UndoRedo.MERGE_DISABLE, field)
	for item in items:
		var copy := item.duplicate() as Node2D
		if copy.has_meta(Mirrors.ID):
			copy.remove_meta(Mirrors.ID)
		if copy is Wall:
			copy.outline = item.outline.copy()
			var half := half_for(item).duplicate()
			if half:
				half.outline = half.outline.copy()
				copy.set_meta(Mirrors.HALF, half)
		_record_add(history, item.get_parent(), copy)
		copies.append(copy)
	history.commit_action()
	_reindex()
	for index in copies.size():
		select_object(copies[index], index > 0)


func delete_selection() -> void:
	var items := _canvas.editable_selection(true)
	if items.is_empty():
		return
	var before: Dictionary = field.get_meta(Mirrors.PAIRS, {})
	var after := before.duplicate()
	for item in items.duplicate():
		var target := target_for(item)
		if target:
			if not can_edit_canvas(target):
				return
			items.append(target)
		after.erase(_relation(item))
	# Undo 時に元の兄弟順で再挿入する。
	items.sort_custom(func(a: Node, b: Node): return b.is_greater_than(a))
	var history := get_undo_redo()
	history.create_action("Delete Object", UndoRedo.MERGE_DISABLE, field)
	if before != after:
		history.add_do_method(field, &"set_meta", Mirrors.PAIRS, after)
		history.add_undo_method(field, &"set_meta", Mirrors.PAIRS, before)
	for item in items:
		var parent := item.get_parent()
		history.add_do_method(parent, &"remove_child", item)
		history.add_undo_method(parent, &"add_child", item)
		history.add_undo_method(parent, &"move_child", item, item.get_index())
		_record_owners(history, item, item)
		history.add_undo_reference(item)
	select_object(null)
	history.commit_action()
	_reindex()


func _record_owners(history: EditorUndoRedoManager, root: Node, node: Node) -> void:
	# remove_child で外れるのは、削除する枝の外側を所有者に持つノードだけ。
	if node.owner and node.owner != root and not root.is_ancestor_of(node.owner):
		history.add_undo_method(node, &"set_owner", node.owner)
	for child in node.get_children():
		_record_owners(history, root, child)


func _on_scene_changed(root: Node) -> void:
	var next := root as Playfield
	if next and float(next.get_meta(&"_playfield_axis_x", 0)) != 0:
		EditorInterface.get_editor_toaster().push_toast("旧ミラー軸が X=0 以外の盤面は移行が必要")
		next = null
	if field == next:
		refresh()
		return
	_canvas.cancel()
	_canvas.set_selection([])
	_toolbar.close_menus()
	_context.hide()
	_add_menu.hide()
	_overlay = null
	_disconnect_objects()
	_index.clear()
	_known.clear()
	_pending.clear()
	_synced.clear()
	field = next
	_watch_history(field)
	if field:
		_reindex()
		_on_selection_changed()
	refresh()


func _on_main_screen_changed(screen: String) -> void:
	_canvas_active = screen == "2D"
	for item in objects:
		if is_instance_valid(item):
			(item as PlayfieldObject).editor_outline = _canvas_active
	if not _canvas_active:
		_canvas.cancel()
		_toolbar.close_menus()
		_context.hide()
		_add_menu.hide()
		_overlay = null
	refresh()


func _on_selection_changed() -> void:
	if not is_instance_valid(field):
		return
	var nodes := EditorInterface.get_selection().get_selected_nodes()
	var selected: Array[Node2D] = []
	for node in nodes:
		if objects.has(node):
			selected.append(node)
	if selected.size() != nodes.size():
		selected.clear()
	_canvas.set_selection(selected)
	refresh()


func _on_node_changed(node: Node) -> void:
	if node is PlayfieldObject:
		if objects.has(node) and (_preview_start.has(node) or _canvas.replacing == node):
			_canvas.cancel()
		_queue_reindex()


func _queue_reindex() -> void:
	if is_instance_valid(field) and not _queued_index:
		_queued_index = true
		_reindex.call_deferred()


func _watch_history(root: Node) -> void:
	if is_instance_valid(_scene_history):
		_scene_history.version_changed.disconnect(_on_scene_version_changed)
	_scene_history = null
	if root:
		var manager := get_undo_redo()
		_scene_history = manager.get_history_undo_redo(manager.get_object_history_id(root))
		_history_version = _scene_history.get_version()
		_scene_history.version_changed.connect(_on_scene_version_changed)


func _on_scene_version_changed() -> void:
	var version := _scene_history.get_version()
	var undoing := version < _history_version
	_history_version = version
	if not _preview_start.is_empty():
		_cancel_preview_for_history()
	for item in _pending.values():
		if is_instance_valid(item):
			_transforms.history_changed(item, undoing)


func _cancel_preview_for_history() -> void:
	# メニュー等から履歴が先に適用された場合、プレビューのままの値だけを戻す。
	for item in _preview_start:
		if not is_instance_valid(item):
			continue
		var original: Dictionary = _preview_start[item]
		var last: Dictionary = _preview_last.get(item, {})
		for key in original.keys():
			if not last.has(key) or not Mirrors.equal(Mirrors.value(item, key), last[key]):
				original.erase(key)
	_canvas.cancel()


func _on_history_changed() -> void:
	var root := EditorInterface.get_edited_scene_root()
	_on_scene_changed(root)
	if field:
		_queue_reindex()
		refresh()


func _on_object_edited(item: Node2D) -> void:
	if not _busy and is_instance_valid(field):
		if not _preview_start.has(item):
			_transforms.accept(item)
		if _pending.is_empty():
			_flush_changes.call_deferred()
		_pending[item.get_instance_id()] = item


func _reindex() -> void:
	_queued_index = false
	if not is_instance_valid(field):
		return
	var all: Array[Node2D] = []
	var outlines: Dictionary
	for id in _synced.keys():
		if not is_instance_id_valid(id):
			_synced.erase(id)
	for existing in objects:
		if is_instance_valid(existing) and existing is Wall and existing.owner == field:
			_remember_outlines(existing, outlines)
	_index.clear()
	for node in field.find_children("*", "StaticBody2D"):
		if node is not PlayfieldObject or node.owner != field or node.get_playfield() != field:
			continue
		var item := node as PlayfieldObject
		item.editor_outline = _canvas_active
		all.append(item)
		var identity := String(item.get_meta(Mirrors.ID, ""))
		if not identity.is_empty():
			var previous: Node2D = _known.get(identity)
			if is_instance_valid(previous) and previous != item:
				# Godot のノード複製はメタデータもコピーする。関係は元のノードに残す。
				item.remove_meta(Mirrors.ID)
			else:
				_known[identity] = item
				_index[identity] = item
		if not objects.has(item):
			if item is Wall:
				_isolate_outlines(item, outlines)
			item.edited.connect(_on_object_edited.bind(item))
			item.renamed.connect(refresh)
	for object in objects:
		if is_instance_valid(object) and not all.has(object):
			(object as PlayfieldObject).editor_outline = false
			(object as PlayfieldObject).edited.disconnect(_on_object_edited.bind(object))
			object.renamed.disconnect(refresh)
			_synced.erase(object.get_instance_id())
	objects = all
	_transforms.register(objects)
	for item in objects:
		if not _preview_start.has(item):
			_check_transform(item)
	# 構成変更時は参照を解決し直す。同じ入力のままなら反転形状を再計算しない。
	for item in objects:
		if not source_for(item):
			_synchronize(item)
	refresh()


func _isolate_outlines(wall: Wall, known: Dictionary) -> void:
	if wall.outline and known.has(wall.outline):
		wall.outline = wall.outline.copy() as Outline
	var half := half_for(wall)
	if half and half.get("outline") is Outline and known.has(half.outline):
		half = half.duplicate()
		half.outline = half.outline.copy()
		wall.set_meta(Mirrors.HALF, half)
	_remember_outlines(wall, known)


func _remember_outlines(wall: Wall, known: Dictionary) -> void:
	known[wall.outline] = true
	var half := half_for(wall)
	if half and half.get("outline") is Outline:
		known[half.outline] = true


func _disconnect_objects() -> void:
	for item in objects:
		if is_instance_valid(item):
			(item as PlayfieldObject).editor_outline = false
			(item as PlayfieldObject).edited.disconnect(_on_object_edited.bind(item))
			item.renamed.disconnect(refresh)
	objects.clear()
	_transforms.register([])


func _flush_changes() -> void:
	var changed := _pending.values()
	_pending.clear()
	if not is_instance_valid(field):
		return
	for item in changed:
		if is_instance_valid(item) and objects.has(item) and not _preview_start.has(item):
			_check_transform(item)
	for item in changed:
		if is_instance_valid(item) and objects.has(item):
			_synchronize(item)
	refresh()


func _check_transform(item: Node2D) -> void:
	_busy = true
	var warning := _transforms.check(item)
	_busy = false
	if not warning.is_empty() and Time.get_ticks_msec() - _last_notice > 1500:
		_last_notice = Time.get_ticks_msec()
		EditorInterface.get_editor_toaster().push_toast(warning)


func _synchronize(item: Node2D, force := false) -> void:
	if item is Boundary:
		item.refresh_validity()
		return
	if _busy or _preview_start.has(item) or transform_problem(item):
		return
	var source := source_for(item)
	if source:
		_synchronize(source, true)
		return
	var target := target_for(item)
	if not target and half_for(item).is_empty():
		_synced.erase(item.get_instance_id())
		return
	var input := Mirrors.snapshot(item)
	var relative := Mirrors.relative(field, item, item.transform)
	var signature := [
		input, relative, target.get_instance_id() if target else 0,
		Mirrors.parent_transform(target) if target else Transform2D.IDENTITY,
	]
	var identity := item.get_instance_id()
	var previous: Array = _synced.get(identity, [])
	if not force and previous == signature:
		return
	var state := _materialize(item, input.duplicate())
	if state.is_empty():
		if previous.is_empty():
			return
		var old: Dictionary = previous[0]
		# 標準ツールを経由した変更にも、直前に成立した盤面上の配置を使う。
		var parent := Mirrors.relative(field, item, Transform2D.IDENTITY)
		if absf(parent.determinant()) < 0.000001:
			return
		state = old.duplicate()
		state.transform = parent.affine_inverse() * previous[1]
		if _materialize(item, state).is_empty():
			return
		_notify_invalid(item)
	_busy = true
	Mirrors.apply(item, state)
	_transforms.accept(item)
	if target:
		var target_state := Mirrors.object_state(field, target, item, state)
		if Transforms.rigid(target_state.transform):
			Mirrors.apply(target, target_state)
			_transforms.accept(target)
	_synced[identity] = [
		Mirrors.snapshot(item), Mirrors.relative(field, item, item.transform),
		signature[2], signature[3],
	]
	_busy = false


func _materialize(item: Node2D, state: Dictionary) -> Dictionary:
	if transform_problem(item) or not Transforms.rigid(state.transform):
		return {}
	var half: Variant = state.get(Mirrors.HALF)
	if item is Boundary:
		if item != field.get_boundary():
			return {}
		if not state.transform.is_equal_approx(Transform2D.IDENTITY) or not state.closed:
			return {}
	if not half:
		return _validated(item, state)
	var local := Mirrors.relative(field, item, state.transform)
	var side := 0.0
	if item is Boundary and not half_for(item).is_empty():
		side = Mirrors.half_side(half_for(item), local)
	var previous: Array = _synced.get(item.get_instance_id(), [])
	if not previous.is_empty() and previous[0].get(Mirrors.HALF) and not half_for(item).is_empty():
		if state.closed != previous[0].closed:
			return {}
		side = Mirrors.half_side(previous[0][Mirrors.HALF], previous[1])
	if not local.is_finite() or not Mirrors.valid_half(half, state.closed, local, side):
		return {}
	var outline := half.outline as Outline
	var first := Mirrors.on_axis(outline.points[0], local) if half.first else outline.points[0]
	var last := Mirrors.on_axis(outline.points[-1], local) if half.last else outline.points[-1]
	if not first.is_equal_approx(outline.points[0]) or not last.is_equal_approx(outline.points[-1]):
		half = half.duplicate()
		outline = outline.copy() as Outline
		outline.points[0] = first
		outline.points[-1] = last
		half.outline = outline
		state[Mirrors.HALF] = half
	state.outline = Mirrors.compose(half, state.closed, local)
	return _validated(item, state)


func _validated(item: Node2D, state: Dictionary) -> Dictionary:
	if item is Boundary and not item.prepare(state.outline).is_empty():
		return {}
	return state


func _record(
	history: EditorUndoRedoManager, item: Node2D, before: Dictionary, after: Dictionary
) -> void:
	if item is Boundary and after.has(Mirrors.HALF) and (not Mirrors.equal(before.outline, after.outline) \
			or not Mirrors.equal(before[Mirrors.HALF], after[Mirrors.HALF])):
		history.add_do_method(item, &"apply_shape", after.outline, after[Mirrors.HALF])
		history.add_undo_method(item, &"apply_shape", before.outline, before[Mirrors.HALF])
	for key: StringName in after:
		if item is Boundary and key in [Mirrors.HALF, &"outline"]:
			continue
		if Mirrors.equal(before[key], after[key]):
			continue
		if key == Mirrors.HALF:
			history.add_do_method(item, &"set_meta", key, after[key])
			history.add_undo_method(item, &"set_meta", key, before[key])
		elif key == &"transform":
			history.add_do_method(item, &"apply_transform", after[key])
			history.add_undo_method(item, &"apply_transform", before[key])
		else:
			history.add_do_property(item, key, after[key])
			history.add_undo_property(item, key, before[key])


func _record_add(history: EditorUndoRedoManager, parent: Node, item: Node) -> void:
	history.add_do_method(parent, &"add_child", item, true)
	history.add_do_method(item, &"set_owner", field)
	history.add_undo_method(parent, &"remove_child", item)
	history.add_do_reference(item)


func _add_object(item: Node2D, label: String, transform: Transform2D) -> void:
	item.name = label
	item.apply_transform(transform)
	var history := get_undo_redo()
	history.create_action("Add Object", UndoRedo.MERGE_DISABLE, field)
	_record_add(history, field, item)
	history.commit_action()
	_reindex()
	select_object(item)


func _relation(item: Node2D) -> String:
	var identity := String(item.get_meta(Mirrors.ID, ""))
	if _index.get(identity) != item:
		return ""
	var pairs: Dictionary = field.get_meta(Mirrors.PAIRS, {})
	if pairs.has(identity):
		return identity
	return String(pairs.find_key(identity)) if identity in pairs.values() else ""


func _new_item(mode: int) -> Node2D:
	var factory: Variant = CATALOG[mode].type
	return factory.instantiate() if factory is PackedScene else factory.new()


func _mode_for(item: Node2D) -> Canvas.Place:
	if item is Boundary:
		return Canvas.Place.BOUNDARY
	if item is Wall:
		return Canvas.Place.WALL
	if item is Flipper:
		return Canvas.Place.FLIPPER
	return Canvas.Place.BUMPER


func _create_pair(source: Node2D) -> void:
	if source is Boundary or not can_edit_canvas(source) or has_relation(source):
		return
	if not can_place(source.get_parent()):
		return
	var target := _new_item(_mode_for(source))
	target.name = String(source.name) + "Mirror"
	var history := get_undo_redo()
	var previous: Variant = field.get_meta(Mirrors.PAIRS) if field.has_meta(Mirrors.PAIRS) else null
	var pairs: Dictionary = previous.duplicate() if previous else {}
	history.create_action("Object Mirror", UndoRedo.MERGE_DISABLE, field)
	_record_add(history, source.get_parent(), target)
	var origin := _record_id(history, source)
	var copy := _record_id(history, target)
	pairs[origin] = copy
	history.add_do_method(field, &"set_meta", Mirrors.PAIRS, pairs)
	history.add_undo_method(field, &"set_meta", Mirrors.PAIRS, previous)
	history.commit_action()
	_reindex()
	# 再追加する場合も確定した反転先のデータを保持する。
	refresh()


func _record_id(history: EditorUndoRedoManager, item: Node2D) -> String:
	var identity := String(item.get_meta(Mirrors.ID, ""))
	if identity.is_empty():
		identity = Crypto.new().generate_random_bytes(12).hex_encode()
		history.add_do_method(item, &"set_meta", Mirrors.ID, identity)
		history.add_undo_method(item, &"remove_meta", Mirrors.ID)
	return identity


func _create_internal(wall: Wall) -> void:
	if not can_edit_canvas(wall) or has_relation(wall):
		return
	var local := Mirrors.relative(field, wall, wall.transform)
	var half := Mirrors.new_half(wall.outline, wall.closed, local)
	if half.is_empty():
		EditorInterface.get_editor_toaster().push_toast(
			"壁内部のミラーには、対称軸の片側にある壁を選ぶ。共有頂点は接続側の端に置く。"
		)
		return
	commit_edit("Internal Mirror", wall, {Mirrors.HALF: half})


func unlink(item: Node2D) -> void:
	if transform_problem(item):
		return
	if item.has_meta(Mirrors.HALF):
		commit_edit("Unlink Internal Mirror", item, {Mirrors.HALF: null})
		EditorInterface.edit_node(item)
		return
	var identity := _relation(item)
	if identity.is_empty():
		return
	var before: Dictionary = field.get_meta(Mirrors.PAIRS, {})
	var after := before.duplicate()
	after.erase(identity)
	var history := get_undo_redo()
	history.create_action("Unlink Mirror", UndoRedo.MERGE_DISABLE, field)
	history.add_do_method(field, &"set_meta", Mirrors.PAIRS, after)
	history.add_undo_method(field, &"set_meta", Mirrors.PAIRS, before)
	history.commit_action()
	_reindex()
	EditorInterface.edit_node(item)


func _build_menus() -> void:
	_toolbar = Toolbar.new()
	_toolbar.plugin = self
	_context = PopupMenu.new()
	_context.id_pressed.connect(_on_context_command)
	add_child(_context)
	_add_button = Button.new()
	_add_button.text = "Add"
	_add_button.focus_mode = Control.FOCUS_NONE
	_add_button.pressed.connect(open_catalog)
	_add_menu = PopupMenu.new()
	add_child(_add_menu)
	var groups: Dictionary
	for mode: int in CATALOG:
		var category: String = CATALOG[mode].category
		if not groups.has(category):
			groups[category] = []
		groups[category].append(mode)
	for category: String in groups:
		var modes: Array = groups[category]
		if modes.size() == 1:
			_add_menu.add_item(category, modes[0])
		else:
			var submenu := PopupMenu.new()
			_add_menu.add_submenu_node_item(category, submenu)
			for mode: int in modes:
				submenu.add_item(CATALOG[mode].label, mode)
			submenu.id_pressed.connect(start_placement)
	_add_menu.id_pressed.connect(start_placement)


func _attach_toolbar(overlay: Control) -> void:
	if not is_instance_valid(overlay) or _overlay != overlay or not is_inside_tree():
		return
	for control: Control in [_toolbar, _add_button]:
		if not control.get_parent():
			overlay.add_child(control)
		elif control.get_parent() != overlay:
			control.reparent(overlay, false)
	# 左上の標準ズーム操作の下に配置する。
	_add_button.reset_size()
	_add_button.position = Vector2(24, 64) * EditorInterface.get_editor_scale()


func _over_menu(point: Vector2) -> bool:
	return _toolbar.is_visible_in_tree() and (
		_toolbar.get_global_rect().has_point(point) or _add_button.get_global_rect().has_point(point)
	)


func _on_settings_changed() -> void:
	_grid.read(EditorInterface.get_editor_settings())
	if _canvas_active and is_instance_valid(field):
		update_overlays()


func _menu_open() -> bool:
	return _context.visible or _add_menu.visible or _toolbar.is_menu_open()


func _on_context_command(command: int) -> void:
	if command == Context.ROTATE:
		_canvas.request_rotation(_overlay.get_local_mouse_position())
		_overlay.grab_focus()
		return
	if command == Context.COPY:
		duplicate_selection()
		return
	if command == Context.DELETE:
		delete_selection()
		return
	var item := _canvas.selected
	if not can_edit_canvas(item):
		return
	match command:
		Context.WALL, Context.PASSAGE, Context.GAP, Context.FLIPPER:
			_canvas.set_section(command - Context.WALL)
		Context.REMOVE:
			_canvas.remove_vertex()
		Context.UNROUND:
			_canvas.set_radius(item, 0.0)
		Context.STRAIGHT:
			_canvas.set_sagitta(item, 0.0)
		Context.EXTEND:
			_canvas.begin_extension()
		Context.INSERT:
			_canvas.insert_vertex(_context_insert)
		Context.PAIR:
			_create_pair(item)
		Context.INTERNAL:
			_create_internal(item as Wall)
		Context.UNLINK:
			unlink(item)
		Context.PEER:
			var peer := source_for(item)
			if not peer:
				peer = target_for(item)
			if peer:
				select_object(peer)
	refresh()


func _draw_selection(overlay: Control) -> void:
	for item in _canvas.selection:
		if is_instance_valid(item) and item.is_visible_in_tree():
			Guides.shape(overlay, item, Guides.projection(item), Guides.TARGET)
	_canvas.draw_rotation(overlay)
	if _canvas.selection.size() > 1:
		var pivot := _canvas.group_pivot()
		if _canvas.is_moving() and pivot.is_finite():
			Guides.anchor(overlay, Guides.projection(field) * pivot, Guides.ACTIVE)
		return
	var item := _canvas.selected
	if not is_instance_valid(item) or not item.is_visible_in_tree():
		return
	if not can_edit_canvas(item) or source_for(item):
		return
	if item is Wall:
		Guides.wall(overlay, item, _canvas.edge)
		if item is Boundary and item.flippers.has(_canvas.edge):
			var generated: Flipper = item.flippers[_canvas.edge]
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
				chosen = handle.index == _canvas.vertex
			Canvas.Drag.ARC:
				chosen = handle.index == _canvas.edge
				style = Guides.Handle.DIAMOND
				solid = item.outline.bulges[handle.index] != 0
			Canvas.Drag.DIMENSION:
				style = Guides.Handle.SQUARE
		Guides.handle(overlay, handle.point, style, solid, chosen, active or handle == _canvas.hover)


func _draw_placement(overlay: Control) -> void:
	if not _canvas.candidate.is_empty():
		overlay.draw_arc(_canvas.candidate.screen, 10, 0, TAU, 24, Guides.ACTIVE, 2, true)
	if _canvas.placement == Canvas.Place.NONE or not _canvas.has_cursor:
		return
	var view := Guides.projection(field)
	var current := view * _canvas.cursor
	if _canvas.placement in [Canvas.Place.FLIPPER, Canvas.Place.BUMPER]:
		Guides.shape(overlay, _canvas.preview_item, view * _canvas.placement_transform(), Guides.TARGET)
	Guides.anchor(overlay, current, Guides.ACTIVE)
	if _canvas.placement in [Canvas.Place.WALL, Canvas.Place.BOUNDARY]:
		var line: PackedVector2Array = view * _canvas.draft
		line.append(current)
		if line.size() >= 2:
			overlay.draw_polyline(line, Guides.ACTIVE, 2, true)
	elif _canvas.placement == Canvas.Place.EXTEND and is_instance_valid(_canvas.selected):
		var wall := _canvas.selected as Wall
		var start := Guides.projection(wall) * wall.outline.points[_canvas.vertex]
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
	_toolbar.refresh()
	refresh()
