@tool
extends EditorPlugin
## Playfield 要素の頂点編集・フリッパー壁接続スナップ・レーン開口スナップ・左右対称スナップ・暗幕ガイドを提供するプラグイン。

const Settings = preload("res://addons/playfield_editor/editor_settings.gd")
const BoundaryEditPanel = preload("res://addons/playfield_editor/boundary_edit_panel.gd")
const VertexEditTool = preload("res://addons/playfield_editor/vertex_edit_tool.gd")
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

var _watching_node_drag: bool = false
var _dragged_node: Node2D
var _drag_initial_position: Vector2 = Vector2.ZERO
var _drag_initial_rotation: float = 0.0
var _drag_initial_scale: Vector2 = Vector2.ONE
var _drag_initial_skew: float = 0.0
var _drag_initial_mirrored: bool = false
var _drag_initial_width: float = 0.0
var _drag_grab_offset_field: Vector2 = Vector2.ZERO
var _node_drag_moved: bool = false
var _active_edge_snap: FlipperSnapTool.Candidate
var _active_lane_snap: LaneSnapTool.Candidate
var _active_node_symmetry: SymmetrySnapTool.Result


func _enter_tree() -> void:
	var editor_settings := EditorInterface.get_editor_settings()
	_settings.register(editor_settings)
	editor_settings.settings_changed.connect(_on_editor_settings_changed)

	_vertex_tool.undo_redo = get_undo_redo()
	_vertex_tool.settings = _settings
	_vertex_tool.symmetry_tool = _symmetry_snap
	_vertex_tool.selection_changed.connect(_on_vertex_selection_changed)
	_vertex_tool.edit_committed.connect(_on_vertex_edit_committed)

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
	_clear_node_drag_watch()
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

	if _should_draw_guides():
		var symmetry_markers := PackedVector2Array()
		var has_sym_snap := false
		var sym_snap_pos := Vector2.ZERO

		if _vertex_tool.is_dragging():
			symmetry_markers = _vertex_tool.symmetry_markers_field
			has_sym_snap = _vertex_tool.active_symmetry_snap
			sym_snap_pos = _vertex_tool.active_symmetry_target
		elif _node_drag_moved and _active_node_symmetry != null:
			symmetry_markers = _active_node_symmetry.markers_field
			has_sym_snap = (
				_active_edge_snap == null
				and _active_lane_snap == null
				and _active_node_symmetry.has_snap
			)
			sym_snap_pos = _active_node_symmetry.snapped_field_position

		(
			_guides_overlay
			. draw(
				overlay,
				_settings.dim_opacity,
				_playfield,
				_collect_targets(),
				_selected_target,
				_vertex_tool,
				_active_edge_snap if _node_drag_moved else null,
				_active_lane_snap if _node_drag_moved else null,
				symmetry_markers,
				has_sym_snap,
				sym_snap_pos,
			)
		)

	var drag_coord := _resolve_drag_coordinate_info()
	if not drag_coord.is_empty():
		_guides_overlay.draw_drag_coordinates(overlay, drag_coord.position as Vector2)


func _on_editor_settings_changed() -> void:
	_settings.read(EditorInterface.get_editor_settings())
	update_overlays()


func _on_guides_toggled(toggled_on: bool) -> void:
	_guides_toggled_on = toggled_on
	update_overlays()


func _on_scene_changed(root: Node) -> void:
	_clear_node_drag_watch()
	_vertex_tool.cancel_drag()
	_scene_root = root
	_playfield = root as Playfield
	_update_toolbar_visibility()
	_on_selection_changed()


func _on_main_screen_changed(screen_name: String) -> void:
	_canvas_active = screen_name == "2D"
	if not _canvas_active:
		_clear_node_drag_watch()
		_vertex_tool.cancel_drag()
	_update_toolbar_visibility()
	_sync_boundary_ui()
	update_overlays()


func _on_selection_changed() -> void:
	_clear_node_drag_watch()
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


func _has_editable_scene() -> bool:
	if not is_instance_valid(_scene_root):
		return false
	return _playfield != null or _is_supported_element(_scene_root)


func _is_supported_element(object: Object) -> bool:
	return object is PlayfieldElement


func _is_editable_target(object: Object) -> bool:
	if not _is_supported_element(object):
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
			if _is_supported_element(child):
				list.append(child as Node2D)
	elif _is_supported_element(_scene_root):
		list.append(_scene_root as Node2D)
	return list


func _should_draw_guides() -> bool:
	return _guides_toggled_on


func _resolve_drag_coordinate_info() -> Dictionary:
	if _vertex_tool.is_dragging():
		return _vertex_tool.get_dragged_vertex_info(_playfield)
	elif _node_drag_moved and is_instance_valid(_dragged_node) and _playfield != null:
		var pos := _dragged_node.position
		if _active_edge_snap != null:
			pos = _active_edge_snap.position
		elif _active_node_symmetry != null and _active_node_symmetry.has_snap:
			pos = _active_node_symmetry.snapped_field_position
		return {"position": pos}
	else:
		return {}


func _update_toolbar_visibility() -> void:
	if _guides_button != null:
		_guides_button.visible = _canvas_active and _has_editable_scene()


func _ensure_floating_panel(overlay: Control) -> void:
	if is_instance_valid(_floating_panel) or overlay == null:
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
		_clear_node_drag_watch()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed and _watching_node_drag:
			_clear_node_drag_watch()
			update_overlays()
			return

		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var field_to_screen := (
					viewport_to_screen * _playfield.get_global_transform_with_canvas()
				)
				var mouse_field := field_to_screen.affine_inverse() * mb.position
				_watching_node_drag = true
				_dragged_node = _selected_target
				_drag_initial_position = _selected_target.position
				_drag_initial_rotation = _selected_target.rotation
				_drag_initial_scale = _selected_target.scale
				_drag_initial_skew = _selected_target.skew
				_drag_initial_mirrored = (
					(_selected_target as Flipper).mirrored if _selected_target is Flipper else false
				)
				_drag_initial_width = (
					(_selected_target as Lane).width if _selected_target is Lane else 0.0
				)
				_drag_grab_offset_field = _selected_target.position - mouse_field
				_node_drag_moved = false
				_active_edge_snap = null
				_active_lane_snap = null
				_active_node_symmetry = null
			elif _watching_node_drag:
				_finalize_native_node_drag(mb)
	elif event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and key_ev.keycode == KEY_ESCAPE and _watching_node_drag:
			_clear_node_drag_watch()
			update_overlays()
	elif (
		event is InputEventMouseMotion and _watching_node_drag and is_instance_valid(_dragged_node)
	):
		var motion := event as InputEventMouseMotion
		if (motion.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_clear_node_drag_watch()
			update_overlays()
			return

		# 回転ギズモ操作では position が変化しないため、並進移動時のみスナップを有効化する。
		if (
			not _node_drag_moved
			and not _dragged_node.position.is_equal_approx(_drag_initial_position)
		):
			_node_drag_moved = true

		if not _node_drag_moved:
			return

		var field_to_screen := viewport_to_screen * _playfield.get_global_transform_with_canvas()
		var raw_field_pos := (
			field_to_screen.affine_inverse() * motion.position + _drag_grab_offset_field
		)
		var bypass := _settings.is_bypass_pressed(motion)
		var max_dist := _settings.get_scaled_snap_distance()

		_active_edge_snap = null
		_active_lane_snap = null
		if not bypass and _dragged_node is Flipper:
			_active_edge_snap = (
				_flipper_snap
				. find_best_candidate(
					_playfield,
					_dragged_node as Flipper,
					raw_field_pos,
					field_to_screen,
					max_dist,
				)
			)
		elif not bypass and _dragged_node is Lane:
			_active_lane_snap = (
				_lane_snap
				. find_best_candidate(
					_playfield,
					_dragged_node as Lane,
					raw_field_pos,
					field_to_screen,
					max_dist,
				)
			)

		_active_node_symmetry = (
			_symmetry_snap
			. evaluate_sibling_node(
				_playfield,
				_dragged_node,
				raw_field_pos,
				field_to_screen,
				max_dist,
				bypass,
			)
		)
		update_overlays()


func _finalize_native_node_drag(release_event: InputEventMouseButton) -> void:
	var node := _dragged_node
	var moved := _node_drag_moved
	var edge_snap := _active_edge_snap
	var lane_snap := _active_lane_snap
	var sym_snap := _active_node_symmetry
	var init_pos := _drag_initial_position
	var init_rot := _drag_initial_rotation
	var init_scale := _drag_initial_scale
	var init_skew := _drag_initial_skew
	var init_mirrored := _drag_initial_mirrored
	var init_width := _drag_initial_width
	var bypass := _settings.is_bypass_pressed(release_event)

	_clear_node_drag_watch()
	update_overlays()

	if not moved or bypass or not is_instance_valid(node):
		return

	if edge_snap != null and node is Flipper:
		_restore_node_state_for_canvas_editor(node, init_pos, init_rot, init_scale, init_skew)
		(
			_commit_flipper_edge_snap
			. call_deferred(
				node as Flipper,
				init_pos,
				init_rot,
				init_mirrored,
				edge_snap.position,
				edge_snap.rotation,
				edge_snap.mirrored,
			)
		)
	elif lane_snap != null and node is Lane:
		_restore_node_state_for_canvas_editor(node, init_pos, init_rot, init_scale, init_skew)
		(
			_commit_lane_edge_snap
			. call_deferred(
				node as Lane,
				init_pos,
				init_rot,
				init_width,
				lane_snap.position,
				lane_snap.rotation,
				lane_snap.width,
			)
		)
	elif sym_snap != null and sym_snap.has_snap:
		_restore_node_state_for_canvas_editor(node, init_pos, init_rot, init_scale, init_skew)
		(
			_commit_node_symmetry_snap
			. call_deferred(
				node,
				init_pos,
				sym_snap.snapped_field_position,
			)
		)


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


func _commit_flipper_edge_snap(
	flipper: Flipper,
	old_pos: Vector2,
	old_rot: float,
	old_mirrored: bool,
	new_pos: Vector2,
	new_rot: float,
	new_mirrored: bool,
) -> void:
	if not is_instance_valid(flipper):
		return
	if (
		old_pos.is_equal_approx(new_pos)
		and is_equal_approx(old_rot, new_rot)
		and old_mirrored == new_mirrored
	):
		return

	var undo_manager := get_undo_redo()
	undo_manager.create_action("Snap Flipper Edge")
	undo_manager.add_do_property(flipper, &"position", new_pos)
	undo_manager.add_undo_property(flipper, &"position", old_pos)
	undo_manager.add_do_property(flipper, &"rotation", new_rot)
	undo_manager.add_undo_property(flipper, &"rotation", old_rot)
	if old_mirrored != new_mirrored:
		undo_manager.add_do_property(flipper, &"mirrored", new_mirrored)
		undo_manager.add_undo_property(flipper, &"mirrored", old_mirrored)
	undo_manager.add_do_method(flipper, &"build")
	undo_manager.add_undo_method(flipper, &"build")
	undo_manager.commit_action()
	update_overlays()


func _commit_lane_edge_snap(
	lane: Lane,
	old_pos: Vector2,
	old_rot: float,
	old_width: float,
	new_pos: Vector2,
	new_rot: float,
	new_width: float,
) -> void:
	if not is_instance_valid(lane):
		return
	if (
		old_pos.is_equal_approx(new_pos)
		and is_equal_approx(old_rot, new_rot)
		and is_equal_approx(old_width, new_width)
	):
		return

	var undo_manager := get_undo_redo()
	undo_manager.create_action("Snap Lane Edge")
	undo_manager.add_do_property(lane, &"position", new_pos)
	undo_manager.add_undo_property(lane, &"position", old_pos)
	undo_manager.add_do_property(lane, &"rotation", new_rot)
	undo_manager.add_undo_property(lane, &"rotation", old_rot)
	if not is_equal_approx(old_width, new_width):
		undo_manager.add_do_property(lane, &"width", new_width)
		undo_manager.add_undo_property(lane, &"width", old_width)
	undo_manager.add_do_method(lane, &"build")
	undo_manager.add_undo_method(lane, &"build")
	undo_manager.commit_action()
	update_overlays()


func _commit_node_symmetry_snap(
	node: Node2D,
	old_pos: Vector2,
	new_pos: Vector2,
) -> void:
	if not is_instance_valid(node) or old_pos.is_equal_approx(new_pos):
		return

	var label := _target_type_label(node)
	var undo_manager := get_undo_redo()
	undo_manager.create_action("Snap %s Symmetry" % label)
	undo_manager.add_do_property(node, &"position", new_pos)
	undo_manager.add_undo_property(node, &"position", old_pos)
	undo_manager.commit_action()
	update_overlays()


func _target_type_label(node: Node2D) -> String:
	if node is Flipper:
		return "Flipper"
	elif node is Bumper:
		return "Bumper"
	elif node is Block:
		return "Block"
	elif node is Boundary:
		return "Boundary"
	elif node is Lane:
		return "Lane"
	else:
		return "Element"


func _clear_node_drag_watch() -> void:
	_watching_node_drag = false
	_dragged_node = null
	_node_drag_moved = false
	_active_edge_snap = null
	_active_lane_snap = null
	_active_node_symmetry = null
