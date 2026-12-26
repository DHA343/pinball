@tool
extends EditorPlugin
## Playfield 要素の頂点編集・フリッパー壁接続スナップ・レーン開口スナップ・左右対称スナップ・暗幕ガイドを提供するプラグイン。

const Settings = preload("res://addons/playfield_editor/editor_settings.gd")
const BoundaryEditPanel = preload("res://addons/playfield_editor/boundary_edit_panel.gd")
const VertexEditTool = preload("res://addons/playfield_editor/vertex_edit_tool.gd")
const SnapCandidate = preload("res://addons/playfield_editor/element_snap_candidate.gd")
const FlipperSnapTool = preload("res://addons/playfield_editor/flipper_snap_tool.gd")
const LaneSnapTool = preload("res://addons/playfield_editor/lane_snap_tool.gd")
const SymmetrySnapTool = preload("res://addons/playfield_editor/symmetry_snap_tool.gd")
const GuidesOverlay = preload("res://addons/playfield_editor/guides_overlay.gd")

var _settings: Settings = Settings.new()
var _vertex_tool: VertexEditTool = VertexEditTool.new()
var _flipper_snap: FlipperSnapTool = FlipperSnapTool.new()
var _lane_snap: LaneSnapTool = LaneSnapTool.new()
var _symmetry_snap: SymmetrySnapTool = SymmetrySnapTool.new()
var _guides_overlay: GuidesOverlay = GuidesOverlay.new()

var _guides_button: Button
var _floating_panel: BoundaryEditPanel

var _scene_root: Node
var _playfield: Playfield
var _selected_target: Node2D
var _canvas_active: bool = true
var _guides_toggled_on: bool = true
var _drag: NodeDragState = NodeDragState.new()


func _enter_tree() -> void:
	var editor_settings := EditorInterface.get_editor_settings()
	_settings.register(editor_settings)
	editor_settings.settings_changed.connect(_on_editor_settings_changed)

	_vertex_tool.undo_redo = get_undo_redo()
	_vertex_tool.settings = _settings
	_vertex_tool.symmetry_tool = _symmetry_snap
	_vertex_tool.selection_changed.connect(_on_vertex_selection_changed)
	_vertex_tool.edit_committed.connect(_on_vertex_edit_committed)
	_vertex_tool.hover_changed.connect(_on_vertex_hover_changed)

	_guides_button = Button.new()
	_guides_button.text = "Guides"
	_guides_button.toggle_mode = true
	_guides_button.button_pressed = _guides_toggled_on
	_guides_button.theme_type_variation = &"FlatMenuButton"
	var base_control := EditorInterface.get_base_control()
	if base_control != null:
		_guides_button.icon = base_control.get_theme_icon(&"GuiVisibilityVisible", &"EditorIcons")
	_guides_button.tooltip_text = "Toggle Playfield Editor dim veil and guides."
	_guides_button.toggled.connect(_on_guides_toggled)
	add_control_to_container(EditorPlugin.CONTAINER_CANVAS_EDITOR_MENU, _guides_button)

	set_force_draw_over_forwarding_enabled()
	scene_changed.connect(_on_scene_changed)
	main_screen_changed.connect(_on_main_screen_changed)
	EditorInterface.get_selection().selection_changed.connect(_on_selection_changed)
	get_undo_redo().version_changed.connect(_on_undo_redo_version_changed)

	_on_scene_changed(EditorInterface.get_edited_scene_root())


func _exit_tree() -> void:
	_drag.reset()
	_vertex_tool.cancel_drag()

	var editor_settings := EditorInterface.get_editor_settings()
	if (
		editor_settings != null
		and editor_settings.settings_changed.is_connected(_on_editor_settings_changed)
	):
		editor_settings.settings_changed.disconnect(_on_editor_settings_changed)

	if scene_changed.is_connected(_on_scene_changed):
		scene_changed.disconnect(_on_scene_changed)
	if main_screen_changed.is_connected(_on_main_screen_changed):
		main_screen_changed.disconnect(_on_main_screen_changed)

	var editor_selection := EditorInterface.get_selection()
	if (
		editor_selection != null
		and editor_selection.selection_changed.is_connected(_on_selection_changed)
	):
		editor_selection.selection_changed.disconnect(_on_selection_changed)

	var undo_manager := get_undo_redo()
	if (
		undo_manager != null
		and undo_manager.version_changed.is_connected(_on_undo_redo_version_changed)
	):
		undo_manager.version_changed.disconnect(_on_undo_redo_version_changed)

	if _guides_button != null:
		remove_control_from_container(EditorPlugin.CONTAINER_CANVAS_EDITOR_MENU, _guides_button)
		_guides_button.free()
		_guides_button = null

	if is_instance_valid(_floating_panel):
		_floating_panel.queue_free()
	_floating_panel = null


func _handles(object: Object) -> bool:
	return _is_editable_target(object)


func _forward_canvas_gui_input(event: InputEvent) -> bool:
	if not _canvas_active or not _has_editable_scene():
		return false

	if (
		event is InputEventMouse
		and is_instance_valid(_floating_panel)
		and _floating_panel.visible
		and _floating_panel.get_rect().has_point((event as InputEventMouse).position)
	):
		return false

	var viewport_to_screen := EditorInterface.get_editor_viewport_2d().global_canvas_transform

	# 1. Boundary / Block の頂点・辺編集
	if (
		_vertex_tool.target_node != null
		and _vertex_tool.handle_input(event, _playfield, viewport_to_screen)
	):
		update_overlays()
		return true

	# 2. Playfield 直下ノードの標準ドラッグ監視（Edge Snap / Lane Snap / Symmetry Snap）
	_observe_native_node_drag(event, viewport_to_screen)
	return false


func _forward_canvas_force_draw_over_viewport(overlay: Control) -> void:
	_ensure_floating_panel(overlay)
	if not _canvas_active or not _has_editable_scene():
		return

	if _guides_toggled_on:
		var symmetry: SymmetrySnapTool.Result = null
		if _vertex_tool.is_dragging():
			symmetry = _vertex_tool.active_symmetry
		elif _drag.moved:
			symmetry = _drag.active_symmetry

		var context := (
			GuidesOverlay
			. DrawContext
			. new(
				_settings.dim_opacity,
				_playfield,
				_collect_targets(),
				_selected_target,
				_vertex_tool,
				_drag.active_snap if _drag.moved else null,
				symmetry,
			)
		)
		_guides_overlay.draw(overlay, context)

	var drag_coord := _resolve_drag_coordinate()
	if drag_coord != null:
		_guides_overlay.draw_drag_coordinates(overlay, drag_coord.position)


func _on_editor_settings_changed() -> void:
	_settings.read(EditorInterface.get_editor_settings())
	update_overlays()


func _on_guides_toggled(toggled_on: bool) -> void:
	_guides_toggled_on = toggled_on
	update_overlays()


func _on_scene_changed(root: Node) -> void:
	_drag.reset()
	_vertex_tool.cancel_drag()
	_scene_root = root
	_playfield = root as Playfield
	_update_toolbar_visibility()
	_on_selection_changed()


func _on_main_screen_changed(screen_name: String) -> void:
	_canvas_active = screen_name == "2D"
	if not _canvas_active:
		_drag.reset()
		_vertex_tool.cancel_drag()
	_update_toolbar_visibility()
	_sync_boundary_ui()
	update_overlays()


func _on_selection_changed() -> void:
	_drag.reset()
	_selected_target = null

	if _has_editable_scene():
		var selected_nodes := EditorInterface.get_selection().get_selected_nodes()
		if selected_nodes.size() == 1 and _is_editable_target(selected_nodes[0]):
			_selected_target = selected_nodes[0] as Node2D

	if _selected_target is Boundary or _selected_target is Block:
		_vertex_tool.set_target(_selected_target)
	else:
		_vertex_tool.set_target(null)

	_sync_boundary_ui()
	update_overlays()


func _on_undo_redo_version_changed() -> void:
	_vertex_tool.validate_selection()
	_sync_boundary_ui()
	update_overlays()


func _on_vertex_selection_changed() -> void:
	_sync_boundary_ui()
	update_overlays()


func _on_vertex_edit_committed() -> void:
	_sync_boundary_ui()
	update_overlays()


func _on_vertex_hover_changed() -> void:
	update_overlays()


func _has_editable_scene() -> bool:
	if not is_instance_valid(_scene_root):
		return false
	return _playfield != null or _scene_root is PlayfieldElement


func _is_editable_target(object: Object) -> bool:
	if not (object is PlayfieldElement):
		return false
	var node := object as Node2D
	if not is_instance_valid(node) or not is_instance_valid(_scene_root):
		return false
	if _playfield != null:
		return node.get_parent() == _playfield
	else:
		return node == _scene_root


func _collect_targets() -> Array[Node2D]:
	var list: Array[Node2D] = []
	if _playfield != null:
		for child in _playfield.get_children():
			if child is PlayfieldElement:
				list.append(child as Node2D)
	elif _scene_root is PlayfieldElement:
		list.append(_scene_root as Node2D)
	return list


func _resolve_drag_coordinate() -> VertexEditTool.DragCoordinate:
	if _vertex_tool.is_dragging():
		return _vertex_tool.get_dragged_vertex_coordinate(_playfield)
	elif _drag.moved and is_instance_valid(_drag.node) and _playfield != null:
		var pos := _drag.node.position
		if _drag.active_snap != null:
			pos = _drag.active_snap.position
		elif _drag.active_symmetry != null and _drag.active_symmetry.has_snap:
			pos = _drag.active_symmetry.snapped_field_position
		return VertexEditTool.DragCoordinate.new(pos)
	else:
		return null


func _update_toolbar_visibility() -> void:
	if _guides_button != null:
		_guides_button.visible = _canvas_active and _has_editable_scene()


func _ensure_floating_panel(overlay: Control) -> void:
	if is_instance_valid(_floating_panel):
		return
	var margin := roundi(12.0 * EditorInterface.get_editor_scale())
	_floating_panel = BoundaryEditPanel.new()
	_floating_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_floating_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_floating_panel.grow_vertical = Control.GROW_DIRECTION_END
	_floating_panel.offset_right = -margin
	_floating_panel.offset_top = margin
	_connect_boundary_panel(_floating_panel)
	overlay.add_child(_floating_panel)
	_sync_boundary_ui()


func _connect_boundary_panel(panel: BoundaryEditPanel) -> void:
	panel.corner_radius_committed.connect(_vertex_tool.commit_boundary_corner_radius)
	panel.remove_vertex_requested.connect(_vertex_tool.remove_boundary_vertex)
	panel.edge_bulge_committed.connect(_vertex_tool.commit_boundary_edge_bulge)
	panel.edge_open_committed.connect(_vertex_tool.commit_boundary_edge_open)
	panel.edge_surface_committed.connect(_vertex_tool.commit_boundary_edge_surface)


func _sync_boundary_ui() -> void:
	if not is_instance_valid(_floating_panel):
		return
	var boundary := _selected_target as Boundary if _canvas_active else null
	_floating_panel.sync_state(boundary, _vertex_tool.selected_vertex, _vertex_tool.selected_edge)


func _observe_native_node_drag(event: InputEvent, viewport_to_screen: Transform2D) -> void:
	if _playfield == null or _selected_target == null or _selected_target is Boundary:
		_drag.reset()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed and _drag.watching:
			_drag.reset()
			update_overlays()
			return

		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var field_to_screen := (
					viewport_to_screen * _playfield.get_global_transform_with_canvas()
				)
				var mouse_field := field_to_screen.affine_inverse() * mb.position
				_drag.begin(_selected_target, _selected_target.position - mouse_field)
			elif _drag.watching:
				_finalize_native_node_drag(mb)
	elif event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and key_ev.keycode == KEY_ESCAPE and _drag.watching:
			_drag.reset()
			update_overlays()
	elif event is InputEventMouseMotion and _drag.watching and is_instance_valid(_drag.node):
		var motion := event as InputEventMouseMotion
		if (motion.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_drag.reset()
			update_overlays()
			return

		# 回転ギズモ操作では position が変化しないため、並進移動時のみスナップを有効化する。
		if not _drag.moved and not _drag.node.position.is_equal_approx(_drag.initial_position):
			_drag.moved = true

		if not _drag.moved:
			return

		var field_to_screen := viewport_to_screen * _playfield.get_global_transform_with_canvas()
		var raw_field_pos := (
			field_to_screen.affine_inverse() * motion.position + _drag.grab_offset_field
		)
		var bypass := _settings.is_bypass_pressed(motion)
		var max_dist := _settings.get_scaled_snap_distance()

		_drag.active_snap = _find_element_snap(
			_drag.node,
			raw_field_pos,
			field_to_screen,
			max_dist,
			bypass,
		)
		_drag.active_symmetry = (
			_symmetry_snap
			. evaluate_sibling_node(
				_playfield,
				_drag.node,
				raw_field_pos,
				field_to_screen,
				max_dist,
				bypass,
			)
		)
		update_overlays()


func _find_element_snap(
	node: Node2D,
	raw_field_pos: Vector2,
	field_to_screen: Transform2D,
	max_dist: float,
	bypass: bool,
) -> SnapCandidate:
	if bypass:
		return null
	if node is Flipper:
		return (
			_flipper_snap
			. find_best_candidate(
				_playfield,
				node as Flipper,
				raw_field_pos,
				field_to_screen,
				max_dist,
			)
		)
	elif node is Lane:
		return (
			_lane_snap
			. find_best_candidate(
				_playfield,
				node as Lane,
				raw_field_pos,
				field_to_screen,
				max_dist,
			)
		)
	return null


func _finalize_native_node_drag(release_event: InputEventMouseButton) -> void:
	var node := _drag.node
	var moved := _drag.moved
	var snap := _drag.active_snap
	var sym_snap := _drag.active_symmetry
	var init_pos := _drag.initial_position
	var init_rot := _drag.initial_rotation
	var init_scale := _drag.initial_scale
	var init_skew := _drag.initial_skew
	var bypass := _settings.is_bypass_pressed(release_event)

	_drag.reset()
	update_overlays()

	if not moved or bypass or not is_instance_valid(node):
		return

	if snap != null and node is PlayfieldElement:
		_restore_node_state_for_canvas_editor(node, init_pos, init_rot, init_scale, init_skew)
		_commit_element_snap.call_deferred(node as PlayfieldElement, init_pos, init_rot, snap)
	elif sym_snap != null and sym_snap.has_snap:
		_restore_node_state_for_canvas_editor(node, init_pos, init_rot, init_scale, init_skew)
		_commit_node_symmetry_snap.call_deferred(node, init_pos, sym_snap.snapped_field_position)


# CanvasItemEditor がドラッグ終了時に比較する [position, rotation, scale, skew] をドラッグ開始時の値へ戻し、
# 標準の "Move CanvasItem" が重複コミットされるのを防ぐ（transform 代入は再分解で浮動小数点誤差が生じるため個別復元する）。
func _restore_node_state_for_canvas_editor(
	node: Node2D,
	initial_position: Vector2,
	initial_rotation: float,
	initial_scale: Vector2,
	initial_skew: float,
) -> void:
	node.position = initial_position
	node.rotation = initial_rotation
	node.scale = initial_scale
	node.skew = initial_skew


func _commit_element_snap(
	element: PlayfieldElement,
	old_pos: Vector2,
	old_rot: float,
	candidate: SnapCandidate,
) -> void:
	if not is_instance_valid(element):
		return

	var changed_extras: Array[StringName] = []
	for prop: StringName in candidate.extra_properties:
		var old_val: Variant = element.get(prop)
		var new_val: Variant = candidate.extra_properties[prop]
		var same: bool = (
			is_equal_approx(float(old_val), float(new_val))
			if new_val is float
			else old_val == new_val
		)
		if not same:
			changed_extras.append(prop)

	if (
		old_pos.is_equal_approx(candidate.position)
		and is_equal_approx(old_rot, candidate.rotation)
		and changed_extras.is_empty()
	):
		return

	var undo_manager := get_undo_redo()
	undo_manager.create_action(candidate.action_name)
	undo_manager.add_do_property(element, &"position", candidate.position)
	undo_manager.add_undo_property(element, &"position", old_pos)
	undo_manager.add_do_property(element, &"rotation", candidate.rotation)
	undo_manager.add_undo_property(element, &"rotation", old_rot)
	for prop in changed_extras:
		undo_manager.add_do_property(element, prop, candidate.extra_properties[prop])
		undo_manager.add_undo_property(element, prop, element.get(prop))
	undo_manager.add_do_method(element, &"build")
	undo_manager.add_undo_method(element, &"build")
	undo_manager.commit_action()
	update_overlays()


func _commit_node_symmetry_snap(
	node: Node2D,
	old_pos: Vector2,
	new_pos: Vector2,
) -> void:
	if not is_instance_valid(node) or old_pos.is_equal_approx(new_pos):
		return

	var script := node.get_script() as Script
	var type_name := script.get_global_name() if script != null else &""
	var label := str(type_name) if not type_name.is_empty() else "Element"
	var undo_manager := get_undo_redo()
	undo_manager.create_action("Snap %s Symmetry" % label)
	undo_manager.add_do_property(node, &"position", new_pos)
	undo_manager.add_undo_property(node, &"position", old_pos)
	undo_manager.commit_action()
	update_overlays()


class NodeDragState:
	var watching: bool = false
	var node: Node2D
	var initial_position: Vector2 = Vector2.ZERO
	var initial_rotation: float = 0.0
	var initial_scale: Vector2 = Vector2.ONE
	var initial_skew: float = 0.0
	var grab_offset_field: Vector2 = Vector2.ZERO
	var moved: bool = false
	var active_snap: SnapCandidate
	var active_symmetry: SymmetrySnapTool.Result

	func begin(target: Node2D, offset_field: Vector2) -> void:
		watching = true
		node = target
		initial_position = target.position
		initial_rotation = target.rotation
		initial_scale = target.scale
		initial_skew = target.skew
		grab_offset_field = offset_field
		moved = false
		active_snap = null
		active_symmetry = null

	func reset() -> void:
		watching = false
		node = null
		moved = false
		active_snap = null
		active_symmetry = null
