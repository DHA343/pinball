@tool
extends RefCounted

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

const Editing = preload("res://addons/playfield_editor/editing.gd")
const MirrorSync = preload("res://addons/playfield_editor/mirror_sync.gd")
const WallEdit = preload("res://addons/playfield_editor/wall_edit.gd")
const Selection = preload("res://addons/playfield_editor/selection.gd")
const Canvas = preload("res://addons/playfield_editor/canvas.gd")
const Boundary = preload("res://gameplay/playfield/boundary/playfield_boundary.gd")
const Wall = preload("res://gameplay/playfield/walls/wall.gd")
const Mirrors = preload("res://addons/playfield_editor/mirrors.gd")
const Guides = preload("res://addons/playfield_editor/guides.gd")
const Outline = preload("res://gameplay/playfield/playfield_outline.gd")
const Toolbar = preload("res://addons/playfield_editor/toolbar.gd")
const Placement = preload("res://addons/playfield_editor/placement.gd")

var plugin: EditorPlugin
var _toolbar: Toolbar
var _add_button: Button
var _add_menu: PopupMenu
var _menu_origin: Vector2
var _context: PopupMenu
var _context_insert: Vector2
var _canvas: Canvas
var _editing: Editing
var _mirror_sync: MirrorSync
var _wall_edit: WallEdit
var _placement: Placement
var _selection: Selection


func close() -> void:
	_toolbar.close_menus()
	_context.hide()
	_add_menu.hide()


func dispose() -> void:
	if is_instance_valid(_toolbar):
		_toolbar.free()
	if is_instance_valid(_add_button):
		_add_button.free()


func set_visible(visible: bool) -> void:
	_toolbar.visible = visible
	_add_button.visible = visible


func refresh() -> void:
	_toolbar.refresh()


func open_catalog(position := Vector2.INF) -> bool:
	_add_menu.set_item_disabled(
		_add_menu.get_item_index(Placement.Mode.BOUNDARY), plugin.field.has_boundary()
	)
	if position.is_finite():
		_add_menu.position = Vector2i(plugin.canvas_overlay.get_screen_transform() * position)
	else:
		_add_menu.position = Vector2i(
			_add_button.get_screen_position() + Vector2.DOWN * _add_button.size.y
		)
	_menu_origin = position
	_add_menu.popup()
	return true


func open_context(position: Vector2, insert_at := Vector2.INF) -> bool:
	var item := _selection.selected
	_context.clear()
	if item and not plugin.can_edit_canvas(item):
		return true
	if item and _mirror_sync.source_for(item):
		_context.add_item("Select Source", Context.PEER)
		_context.add_item("Unlink Mirror", Context.UNLINK)
	else:
		if item:
			_wall_commands(item, insert_at)
			if _context.item_count:
				_context.add_separator()
			if _mirror_sync.has_relation(item):
				if _mirror_sync.target_for(item):
					_context.add_item("Select Target", Context.PEER)
				_context.add_item("Unlink Mirror", Context.UNLINK)
			else:
				if item is not Boundary:
					_context.add_item("Object Mirror", Context.PAIR)
				if (
					item is Wall
					and not (
						Mirrors
						. new_half(
							item.outline,
							item.closed,
							Mirrors.relative(plugin.field, item, item.transform)
						)
						. is_empty()
					)
				):
					_context.add_item("Internal Mirror", Context.INTERNAL)
		if not _selection.editable(true).is_empty():
			if _context.item_count:
				_context.add_separator()
			if _canvas.rotation_center().is_finite():
				_context.add_item("Rotate", Context.ROTATE)
			if not _selection.editable().is_empty():
				_context.add_item("Duplicate", Context.COPY)
			var label := "Delete Wall" if item is Wall else "Delete"
			_context.add_item("Delete Boundary" if item is Boundary else label, Context.DELETE)
	if _context.item_count:
		_context.reset_size()
		_context.position = Vector2i(plugin.canvas_overlay.get_screen_transform() * position)
		_context.popup()
	return true


func build(canvas: Canvas) -> void:
	_canvas = canvas
	_editing = plugin.editing
	_mirror_sync = plugin.mirror_sync
	_wall_edit = plugin.wall_edit
	_placement = plugin.placement
	_selection = plugin.selection
	_toolbar = Toolbar.new()
	_toolbar.preferences = plugin.preferences
	_context = PopupMenu.new()
	_context.id_pressed.connect(_on_context_command)
	plugin.add_child(_context)
	_add_button = Button.new()
	_add_button.text = "Add"
	_add_button.focus_mode = Control.FOCUS_NONE
	_add_button.pressed.connect(open_catalog)
	_add_menu = PopupMenu.new()
	plugin.add_child(_add_menu)
	var groups: Dictionary
	for mode: int in plugin.CATALOG:
		var category: String = plugin.CATALOG[mode].category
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
				submenu.add_item(plugin.CATALOG[mode].label, mode)
			submenu.id_pressed.connect(_on_placement_selected)
	_add_menu.id_pressed.connect(_on_placement_selected)


func attach_toolbar(overlay: Control) -> void:
	if (
		not is_instance_valid(overlay)
		or plugin.canvas_overlay != overlay
		or not plugin.is_inside_tree()
	):
		return
	for control: Control in [_toolbar, _add_button]:
		if not control.get_parent():
			overlay.add_child(control)
		elif control.get_parent() != overlay:
			control.reparent(overlay, false)
	# 左上の標準ズーム操作の下に配置する。
	_add_button.reset_size()
	_add_button.position = Vector2(24, 64) * EditorInterface.get_editor_scale()


func contains(point: Vector2) -> bool:
	return (
		_toolbar.is_visible_in_tree()
		and (
			_toolbar.get_global_rect().has_point(point)
			or _add_button.get_global_rect().has_point(point)
		)
	)


func is_open() -> bool:
	return _context.visible or _add_menu.visible or _toolbar.is_menu_open()


func _on_placement_selected(mode: int) -> void:
	_placement.start(mode as Placement.Mode, _menu_origin)


func _on_context_command(command: int) -> void:
	if command == Context.ROTATE:
		_canvas.request_rotation(plugin.canvas_overlay.get_local_mouse_position())
		plugin.canvas_overlay.grab_focus()
		return
	if command == Context.COPY:
		_editing.duplicate_selection()
		return
	if command == Context.DELETE:
		_editing.delete_selection()
		return
	var item := _selection.selected
	if not plugin.can_edit_canvas(item):
		return
	match command:
		Context.WALL, Context.PASSAGE, Context.GAP, Context.FLIPPER:
			_wall_edit.set_section(command - Context.WALL)
		Context.REMOVE:
			_wall_edit.remove_vertex()
		Context.UNROUND:
			_wall_edit.set_radius(item, 0.0)
		Context.STRAIGHT:
			_wall_edit.set_sagitta(item, 0.0)
		Context.EXTEND:
			_placement.begin_extension()
		Context.INSERT:
			_wall_edit.insert_vertex(_context_insert)
		Context.PAIR:
			_mirror_sync.create_pair(item)
		Context.INTERNAL:
			_mirror_sync.create_internal(item as Wall)
		Context.UNLINK:
			_mirror_sync.unlink(item)
		Context.PEER:
			var peer: Node2D = _mirror_sync.source_for(item)
			if not peer:
				peer = _mirror_sync.target_for(item)
			if peer:
				plugin.select_object(peer)
	plugin.refresh()


func _wall_commands(item: Node2D, insert_at: Vector2) -> void:
	if item is not Wall:
		return
	if _selection.vertex >= 0:
		if item.outline.radii[_selection.vertex] > 0:
			_context.add_item("Remove Rounding", Context.UNROUND)
		if _placement.can_extend():
			_context.add_item("Extend", Context.EXTEND)
		if _wall_edit.can_remove_vertex():
			_context.add_item("Delete Vertex", Context.REMOVE)
	elif _selection.edge >= 0:
		if item is Boundary:
			var reason: String = _wall_edit.flipper_restriction(item, _selection.edge)
			for kind in Outline.Kind.values():
				_context.add_radio_check_item(Guides.KINDS[kind], Context.WALL + kind)
				_context.set_item_checked(
					_context.item_count - 1, item.outline.kind(_selection.edge) == kind
				)
			if not reason.is_empty():
				_context.set_item_disabled(_context.item_count - 1, true)
				_context.set_item_tooltip(_context.item_count - 1, reason)
			if item.outline.bulges[_selection.edge] != 0 or insert_at.is_finite():
				_context.add_separator()
		if item.outline.bulges[_selection.edge] != 0:
			_context.add_item("Straighten", Context.STRAIGHT)
		if insert_at.is_finite():
			_context.add_item("Insert Vertex", Context.INSERT)
			_context_insert = insert_at
