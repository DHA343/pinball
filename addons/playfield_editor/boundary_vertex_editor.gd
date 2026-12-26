@tool
extends RefCounted
## Boundary の2Dビューポート頂点・辺・Bulge 編集と幾何制約連動 Undo 記録を担うハンドラ。

signal selection_changed
signal edit_committed
signal hover_changed

enum DragMode {
	NONE,
	VERTEX,
	BULGE,
}

const Settings = preload("res://addons/playfield_editor/editor_settings.gd")
const EditorGeometry = preload("res://addons/playfield_editor/editor_geometry.gd")
const SymmetrySnapTool = preload("res://addons/playfield_editor/symmetry_snap_tool.gd")
const HANDLE_PICK_RADIUS: float = 10.0
const EDGE_PICK_DISTANCE: float = 8.0

var undo_redo: EditorUndoRedoManager
var settings: Settings
var symmetry_tool: SymmetrySnapTool

var target: Boundary
var selected_vertex: int = -1
var selected_edge: int = -1
var hovered_vertex: int = -1
var hovered_edge: int = -1
var hovered_bulge_edge: int = -1
var active_symmetry: SymmetrySnapTool.Result

var _drag_mode: DragMode = DragMode.NONE
var _drag_start_position: Vector2 = Vector2.ZERO
var _drag_start_bulge: float = 0.0
var _drag_start_radius_a: float = 0.0
var _drag_start_radius_b: float = 0.0
var _drag_modified: bool = false


## Boundary の辺中点（円弧頂点）のローカル座標を返す。
static func edge_midpoint(boundary: Boundary, edge_index: int) -> Vector2:
	var count := boundary.vertices.size()
	var curr := boundary.vertices[edge_index]
	var next := boundary.vertices[(edge_index + 1) % count]
	return EditorGeometry.arc_point(curr.position, next.position, curr.bulge, 0.5)


func set_target(boundary: Boundary) -> void:
	if target == boundary:
		validate_selection()
		return
	cancel_drag()
	target = boundary
	selected_vertex = -1
	selected_edge = -1
	hovered_vertex = -1
	hovered_edge = -1
	hovered_bulge_edge = -1


func is_dragging() -> bool:
	return _drag_mode != DragMode.NONE


func is_dragging_bulge() -> bool:
	return _drag_mode == DragMode.BULGE


func get_dragged_position(playfield: Playfield) -> Variant:
	if (
		_drag_mode != DragMode.VERTEX
		or not is_instance_valid(target)
		or selected_vertex < 0
		or selected_vertex >= target.vertices.size()
	):
		return null
	var vertex := target.vertices[selected_vertex]
	if vertex == null:
		return null
	return (
		playfield.to_local(target.to_global(vertex.position))
		if playfield != null
		else vertex.position
	)


func validate_selection() -> void:
	var count := target.vertices.size() if is_instance_valid(target) else 0
	var changed := false
	if selected_vertex >= count:
		selected_vertex = -1
		changed = true
	if selected_edge >= count:
		selected_edge = -1
		changed = true
	if hovered_bulge_edge != selected_edge:
		hovered_bulge_edge = -1
	if changed:
		selection_changed.emit()


func cancel_drag() -> void:
	if _drag_mode == DragMode.NONE:
		return
	if _drag_modified and is_instance_valid(target):
		match _drag_mode:
			DragMode.VERTEX:
				if selected_vertex >= 0 and selected_vertex < target.vertices.size():
					target.vertices[selected_vertex].position = _drag_start_position
					target.build()
			DragMode.BULGE:
				if selected_edge >= 0 and selected_edge < target.vertices.size():
					var count := target.vertices.size()
					var next := (selected_edge + 1) % count
					target.vertices[selected_edge].bulge = _drag_start_bulge
					target.vertices[selected_edge].corner_radius = _drag_start_radius_a
					target.vertices[next].corner_radius = _drag_start_radius_b
					target.build()

	_drag_mode = DragMode.NONE
	_drag_modified = false
	active_symmetry = null


func handle_input(
	event: InputEvent,
	playfield: Playfield,
	viewport_to_screen: Transform2D,
) -> bool:
	if not is_instance_valid(target):
		return false

	if event is InputEventKey:
		return _handle_key(event as InputEventKey)
	elif event is InputEventMouseMotion:
		return _handle_mouse_motion(
			event as InputEventMouseMotion,
			playfield,
			viewport_to_screen,
		)
	elif event is InputEventMouseButton:
		return _handle_mouse_button(
			event as InputEventMouseButton,
			playfield,
			viewport_to_screen,
		)
	else:
		return false


func commit_corner_radius(vertex_index: int, new_radius: float) -> void:
	if not is_instance_valid(target) or vertex_index < 0 or vertex_index >= target.vertices.size():
		return
	if not target.can_round_vertex(vertex_index):
		return
	var vertex := target.vertices[vertex_index]
	if vertex == null:
		return
	var clamped := maxf(0.0, new_radius)
	if is_equal_approx(vertex.corner_radius, clamped):
		return

	_commit_property_changes(
		target,
		"Set Boundary Vertex Corner Radius",
		[PropertyChange.new(vertex, &"corner_radius", clamped, vertex.corner_radius)],
		UndoRedo.MERGE_ENDS,
	)


func commit_edge_bulge(edge_index: int, new_bulge: float) -> void:
	if not is_instance_valid(target) or edge_index < 0 or edge_index >= target.vertices.size():
		return
	var count := target.vertices.size()
	var next := (edge_index + 1) % count
	var vertex := target.vertices[edge_index]
	var next_vertex := target.vertices[next]
	if vertex == null or next_vertex == null or vertex.open:
		return

	var clamped := clampf(new_bulge, -1.0, 1.0)
	if absf(clamped) < PlayfieldGeometry.ARC_EPSILON:
		clamped = 0.0
	if is_equal_approx(vertex.bulge, clamped):
		return

	# 角丸リセットを伴うステップを MERGE_ENDS で後続とマージすると Redo 時の角丸リセットが失われるため分離する。
	var reset_curr_corner := (
		absf(clamped) >= PlayfieldGeometry.ARC_EPSILON and vertex.corner_radius != 0.0
	)
	var reset_next_corner := (
		absf(clamped) >= PlayfieldGeometry.ARC_EPSILON and next_vertex.corner_radius != 0.0
	)
	var merge_mode := (
		UndoRedo.MERGE_DISABLE if (reset_curr_corner or reset_next_corner) else UndoRedo.MERGE_ENDS
	)

	var changes: Array[PropertyChange] = [
		PropertyChange.new(vertex, &"bulge", clamped, vertex.bulge),
	]
	if reset_curr_corner:
		changes.append(PropertyChange.new(vertex, &"corner_radius", 0.0, vertex.corner_radius))
	if reset_next_corner:
		changes.append(
			PropertyChange.new(next_vertex, &"corner_radius", 0.0, next_vertex.corner_radius)
		)
	_commit_property_changes(target, "Set Boundary Edge Bulge", changes, merge_mode)


func commit_edge_open(edge_index: int, is_open: bool) -> void:
	if not is_instance_valid(target) or edge_index < 0 or edge_index >= target.vertices.size():
		return
	var count := target.vertices.size()
	var next := (edge_index + 1) % count
	var vertex := target.vertices[edge_index]
	var next_vertex := target.vertices[next]
	if vertex == null or next_vertex == null or vertex.open == is_open:
		return

	if is_open and hovered_bulge_edge == edge_index:
		hovered_bulge_edge = -1

	var changes: Array[PropertyChange] = [
		PropertyChange.new(vertex, &"open", is_open, vertex.open),
	]
	if is_open:
		if vertex.bulge != 0.0:
			changes.append(PropertyChange.new(vertex, &"bulge", 0.0, vertex.bulge))
		if vertex.surface != null:
			changes.append(PropertyChange.new(vertex, &"surface", null, vertex.surface))
		if vertex.corner_radius != 0.0:
			changes.append(PropertyChange.new(vertex, &"corner_radius", 0.0, vertex.corner_radius))
		if next_vertex.corner_radius != 0.0:
			changes.append(
				PropertyChange.new(next_vertex, &"corner_radius", 0.0, next_vertex.corner_radius)
			)
	_commit_property_changes(target, "Set Boundary Edge Open", changes)


func commit_edge_surface(edge_index: int, new_surface: PlayfieldSurface) -> void:
	if not is_instance_valid(target) or edge_index < 0 or edge_index >= target.vertices.size():
		return
	var count := target.vertices.size()
	var prev := posmod(edge_index - 1, count)
	var next := (edge_index + 1) % count
	var vertex := target.vertices[edge_index]
	var next_vertex := target.vertices[next]
	if vertex == null or next_vertex == null or vertex.open or vertex.surface == new_surface:
		return

	var next_effective := new_surface if new_surface != null else target.default_surface
	var prev_effective := target.get_effective_surface(prev)
	var after_effective := target.get_effective_surface(next)

	var changes: Array[PropertyChange] = [
		PropertyChange.new(vertex, &"surface", new_surface, vertex.surface),
	]
	if prev_effective != next_effective and vertex.corner_radius != 0.0:
		changes.append(PropertyChange.new(vertex, &"corner_radius", 0.0, vertex.corner_radius))
	if after_effective != next_effective and next_vertex.corner_radius != 0.0:
		changes.append(
			PropertyChange.new(next_vertex, &"corner_radius", 0.0, next_vertex.corner_radius)
		)
	_commit_property_changes(target, "Set Boundary Edge Surface", changes)


func remove_vertex(vertex_index: int) -> void:
	if not is_instance_valid(target):
		return
	var count := target.vertices.size()
	if count <= 3 or vertex_index < 0 or vertex_index >= count:
		return

	var before_list := _clone_vertices(target.vertices)
	var after_list := _clone_vertices(target.vertices)
	after_list.remove_at(vertex_index)
	_sanitize_corner_radii(target, after_list)

	_commit_vertices(target, "Remove Boundary Vertex", before_list, after_list)
	selected_vertex = -1
	selected_edge = -1
	selection_changed.emit()


func _handle_key(event: InputEventKey) -> bool:
	if not event.pressed or event.echo:
		return false
	if event.keycode == KEY_ESCAPE:
		if is_dragging():
			cancel_drag()
			edit_committed.emit()
			return true
		elif selected_vertex != -1 or selected_edge != -1:
			selected_vertex = -1
			selected_edge = -1
			hovered_bulge_edge = -1
			selection_changed.emit()
			return true
		else:
			return false
	elif event.keycode in [KEY_DELETE, KEY_BACKSPACE] and not is_dragging():
		if selected_vertex != -1:
			if target.vertices.size() > 3:
				remove_vertex(selected_vertex)
			return true
	return false


func _handle_mouse_button(
	event: InputEventMouseButton,
	playfield: Playfield,
	viewport_to_screen: Transform2D,
) -> bool:
	if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and is_dragging():
		cancel_drag()
		edit_committed.emit()
		return true

	if event.button_index != MOUSE_BUTTON_LEFT:
		return false

	if not event.pressed:
		if is_dragging():
			_finish_drag()
			return true
		return false

	return _handle_left_press(event, playfield, viewport_to_screen)


func _handle_mouse_motion(
	event: InputEventMouseMotion,
	playfield: Playfield,
	viewport_to_screen: Transform2D,
) -> bool:
	if not is_dragging():
		_update_hover(event.position, viewport_to_screen)
		return false

	var bypass := settings.is_bypass_pressed(event)
	match _drag_mode:
		DragMode.VERTEX:
			if selected_vertex >= 0:
				var snapped_local := _snap_screen_to_local(
					playfield,
					event.position,
					viewport_to_screen,
					bypass,
					selected_vertex,
				)
				target.vertices[selected_vertex].position = snapped_local
				target.build()
				_drag_modified = true
				edit_committed.emit()
				return true

		DragMode.BULGE:
			if selected_edge >= 0:
				var count := target.vertices.size()
				var next := (selected_edge + 1) % count
				var node_to_screen := viewport_to_screen * target.get_global_transform_with_canvas()
				var local_mouse := node_to_screen.affine_inverse() * event.position
				var a := target.vertices[selected_edge].position
				var b := target.vertices[next].position
				var new_bulge := EditorGeometry.bulge_through_point(a, b, local_mouse)
				if absf(new_bulge) < 0.015 and not bypass:
					new_bulge = 0.0
				target.vertices[selected_edge].bulge = new_bulge
				if absf(new_bulge) >= PlayfieldGeometry.ARC_EPSILON:
					target.vertices[selected_edge].corner_radius = 0.0
					target.vertices[next].corner_radius = 0.0
				else:
					target.vertices[selected_edge].corner_radius = _drag_start_radius_a
					target.vertices[next].corner_radius = _drag_start_radius_b
				target.build()
				_drag_modified = true
				edit_committed.emit()
				return true

	return false


func _handle_left_press(
	event: InputEventMouseButton,
	playfield: Playfield,
	viewport_to_screen: Transform2D,
) -> bool:
	var scale := EditorInterface.get_editor_scale()
	var pick_radius := HANDLE_PICK_RADIUS * scale
	var node_to_screen := viewport_to_screen * target.get_global_transform_with_canvas()
	var count := target.vertices.size()

	# 1. 頂点ハンドルのヒット判定
	var hit_vertex := _pick_vertex(event.position, node_to_screen, pick_radius)
	if hit_vertex != -1:
		selected_vertex = hit_vertex
		selected_edge = -1
		hovered_bulge_edge = -1
		_drag_mode = DragMode.VERTEX
		_drag_start_position = target.vertices[hit_vertex].position
		_drag_modified = false
		selection_changed.emit()
		return true

	# 2. 選択中の壁あり辺の Bulge 中点ハンドルのヒット判定
	var hit_bulge := _pick_bulge_handle(event.position, node_to_screen, pick_radius)
	if hit_bulge != -1 and not event.double_click:
		var next := (hit_bulge + 1) % count
		selected_vertex = -1
		selected_edge = hit_bulge
		_drag_mode = DragMode.BULGE
		_drag_start_bulge = target.vertices[hit_bulge].bulge
		_drag_start_radius_a = target.vertices[hit_bulge].corner_radius
		_drag_start_radius_b = target.vertices[next].corner_radius
		_drag_modified = false
		selection_changed.emit()
		return true

	# 3. 0〜2頂点の初期作成時は末尾へ頂点を追加
	if count < 3:
		var bypass := settings.is_bypass_pressed(event)
		var local_pos := _snap_screen_to_local(
			playfield,
			event.position,
			viewport_to_screen,
			bypass,
		)
		_append_vertex(local_pos)
		return true

	# 4. 辺のクリック選択またはダブルクリックによる頂点挿入
	var edge_hit := _pick_edge(event.position, node_to_screen, EDGE_PICK_DISTANCE * scale)
	if edge_hit != null:
		if event.double_click:
			_insert_vertex(edge_hit.edge, edge_hit.t)
		else:
			selected_vertex = -1
			selected_edge = edge_hit.edge
			if hovered_bulge_edge != selected_edge:
				hovered_bulge_edge = -1
			selection_changed.emit()
		return true

	# 頂点・辺の選択中は1クリック目を解除のみに使い、未選択時のみ本体ドラッグを標準エディタへ委ねる。
	if selected_vertex != -1 or selected_edge != -1:
		selected_vertex = -1
		selected_edge = -1
		hovered_bulge_edge = -1
		selection_changed.emit()
		return true
	return false


func _finish_drag() -> void:
	var mode := _drag_mode
	_drag_mode = DragMode.NONE
	var snapped_by_symmetry := active_symmetry != null and active_symmetry.has_snap
	active_symmetry = null

	if not _drag_modified or not is_instance_valid(target):
		_drag_modified = false
		return
	_drag_modified = false

	match mode:
		DragMode.VERTEX:
			if selected_vertex < 0:
				return
			var vertex := target.vertices[selected_vertex]
			var final_pos := vertex.position
			if final_pos.is_equal_approx(_drag_start_position):
				return
			var action_name := (
				"Snap Boundary Vertex" if snapped_by_symmetry else "Move Boundary Vertex"
			)
			vertex.position = _drag_start_position
			_commit_property_changes(
				target,
				action_name,
				[PropertyChange.new(vertex, &"position", final_pos, _drag_start_position)],
			)

		DragMode.BULGE:
			if selected_edge < 0:
				return
			var count := target.vertices.size()
			var next := (selected_edge + 1) % count
			var vertex := target.vertices[selected_edge]
			var next_vertex := target.vertices[next]
			var final_bulge := vertex.bulge
			var final_ra := vertex.corner_radius
			var final_rb := next_vertex.corner_radius
			if is_equal_approx(final_bulge, _drag_start_bulge):
				return
			vertex.bulge = _drag_start_bulge
			vertex.corner_radius = _drag_start_radius_a
			next_vertex.corner_radius = _drag_start_radius_b

			var changes: Array[PropertyChange] = [
				PropertyChange.new(vertex, &"bulge", final_bulge, _drag_start_bulge),
			]
			if not is_equal_approx(final_ra, _drag_start_radius_a):
				changes.append(
					PropertyChange.new(vertex, &"corner_radius", final_ra, _drag_start_radius_a)
				)
			if not is_equal_approx(final_rb, _drag_start_radius_b):
				changes.append(
					PropertyChange.new(
						next_vertex, &"corner_radius", final_rb, _drag_start_radius_b
					)
				)
			_commit_property_changes(target, "Set Boundary Edge Bulge", changes)


func _append_vertex(local_pos: Vector2) -> void:
	var before_list := _clone_vertices(target.vertices)
	var after_list := _clone_vertices(target.vertices)
	var added := BoundaryVertex.new()
	added.position = local_pos
	after_list.append(added)

	_commit_vertices(target, "Add Boundary Vertex", before_list, after_list)
	selected_vertex = after_list.size() - 1
	selected_edge = -1
	hovered_bulge_edge = -1
	selection_changed.emit()


func _insert_vertex(edge_index: int, t: float) -> void:
	var count := target.vertices.size()
	if edge_index < 0 or edge_index >= count:
		return
	var before_list := _clone_vertices(target.vertices)
	var after_list := _clone_vertices(target.vertices)

	var curr := after_list[edge_index]
	var next := after_list[(edge_index + 1) % count]
	var clamped_t := clampf(t, 0.05, 0.95)
	var old_bulge := curr.bulge
	var point := EditorGeometry.arc_point(curr.position, next.position, old_bulge, clamped_t)

	var inserted := BoundaryVertex.new()
	inserted.position = point
	inserted.open = curr.open
	inserted.surface = curr.surface
	if absf(old_bulge) >= PlayfieldGeometry.ARC_EPSILON:
		curr.bulge = EditorGeometry.split_bulge(old_bulge, clamped_t)
		inserted.bulge = EditorGeometry.split_bulge(old_bulge, 1.0 - clamped_t)
	after_list.insert(edge_index + 1, inserted)

	_commit_vertices(target, "Insert Boundary Vertex", before_list, after_list)
	selected_vertex = edge_index + 1
	selected_edge = -1
	hovered_bulge_edge = -1
	selection_changed.emit()


func _update_hover(screen_pos: Vector2, viewport_to_screen: Transform2D) -> void:
	var scale := EditorInterface.get_editor_scale()
	var pick_radius := HANDLE_PICK_RADIUS * scale
	var prev_v := hovered_vertex
	var prev_e := hovered_edge
	var prev_b := hovered_bulge_edge
	hovered_vertex = -1
	hovered_edge = -1
	hovered_bulge_edge = -1

	var node_to_screen := viewport_to_screen * target.get_global_transform_with_canvas()
	hovered_vertex = _pick_vertex(screen_pos, node_to_screen, pick_radius)
	if hovered_vertex == -1:
		hovered_bulge_edge = _pick_bulge_handle(screen_pos, node_to_screen, pick_radius)
		if hovered_bulge_edge == -1 and target.vertices.size() >= 3:
			var hit := _pick_edge(screen_pos, node_to_screen, EDGE_PICK_DISTANCE * scale)
			if hit != null:
				hovered_edge = hit.edge

	if prev_v != hovered_vertex or prev_e != hovered_edge or prev_b != hovered_bulge_edge:
		hover_changed.emit()


# dragged_index >= 0 のときだけ対称スナップを評価し、0〜2頂点追加時はグリッド丸めのみ行う。
func _snap_screen_to_local(
	playfield: Playfield,
	screen_pos: Vector2,
	viewport_to_screen: Transform2D,
	bypass: bool,
	dragged_index: int = -1,
) -> Vector2:
	active_symmetry = null
	if playfield != null and target.get_parent() == playfield:
		var field_to_screen := viewport_to_screen * playfield.get_global_transform_with_canvas()
		var raw_field := field_to_screen.affine_inverse() * screen_pos
		if dragged_index >= 0:
			var sym := (
				symmetry_tool
				. evaluate_boundary_vertex(
					playfield,
					target,
					dragged_index,
					raw_field,
					field_to_screen,
					settings.get_scaled_snap_distance(),
					bypass,
				)
			)
			active_symmetry = sym
			if sym.has_snap:
				return target.to_local(playfield.to_global(sym.snapped_field_position))
		var snapped_field := settings.snap_vertex_to_grid(raw_field, bypass)
		return target.to_local(playfield.to_global(snapped_field))

	var node_to_screen := viewport_to_screen * target.get_global_transform_with_canvas()
	var raw_local := node_to_screen.affine_inverse() * screen_pos
	return settings.snap_vertex_to_grid(raw_local, bypass)


func _pick_vertex(
	screen_pos: Vector2,
	node_to_screen: Transform2D,
	max_dist: float,
) -> int:
	var best_index := -1
	var best_dist := max_dist
	for i in target.vertices.size():
		var vertex := target.vertices[i]
		if vertex == null:
			continue
		var dist := screen_pos.distance_to(node_to_screen * vertex.position)
		if dist <= best_dist:
			best_dist = dist
			best_index = i
	return best_index


func _pick_bulge_handle(
	screen_pos: Vector2,
	node_to_screen: Transform2D,
	max_dist: float,
) -> int:
	var count := target.vertices.size()
	if count < 3 or selected_edge < 0 or selected_edge >= count:
		return -1
	var vertex := target.vertices[selected_edge]
	if vertex == null or vertex.open or target.vertices[(selected_edge + 1) % count] == null:
		return -1
	var midpoint := edge_midpoint(target, selected_edge)
	if screen_pos.distance_to(node_to_screen * midpoint) <= max_dist:
		return selected_edge
	return -1


func _pick_edge(
	screen_pos: Vector2,
	node_to_screen: Transform2D,
	max_dist: float,
) -> EdgeHit:
	var count := target.vertices.size()
	if count < 3:
		return null
	var best_edge := -1
	var best_t := 0.5
	var best_dist := max_dist

	for i in count:
		var curr := target.vertices[i]
		var next := target.vertices[(i + 1) % count]
		if curr == null or next == null:
			continue
		var samples := EditorGeometry.sample_arc(curr.position, next.position, curr.bulge, 16)
		var steps := samples.size() - 1
		var prev_pt := node_to_screen * samples[0]
		for s in range(1, samples.size()):
			var next_pt := node_to_screen * samples[s]
			var closest := Geometry2D.get_closest_point_to_segment(screen_pos, prev_pt, next_pt)
			var dist := screen_pos.distance_to(closest)
			if dist <= best_dist:
				best_dist = dist
				best_edge = i
				var seg_len_sq := prev_pt.distance_squared_to(next_pt)
				var sub_t := (
					clampf((closest - prev_pt).dot(next_pt - prev_pt) / seg_len_sq, 0.0, 1.0)
					if seg_len_sq > 0.0001
					else 0.5
				)
				var t0 := float(s - 1) / float(steps)
				var t1 := float(s) / float(steps)
				best_t = lerpf(t0, t1, sub_t)
			prev_pt = next_pt

	return EdgeHit.new(best_edge, best_t) if best_edge != -1 else null


func _commit_vertices(
	boundary: Boundary,
	action_name: String,
	before_list: Array[BoundaryVertex],
	after_list: Array[BoundaryVertex],
) -> void:
	undo_redo.create_action(action_name)
	undo_redo.add_do_property(boundary, &"vertices", after_list)
	undo_redo.add_undo_property(boundary, &"vertices", before_list)
	undo_redo.add_do_method(boundary, &"build")
	undo_redo.add_undo_method(boundary, &"build")
	undo_redo.commit_action()
	edit_committed.emit()


func _commit_property_changes(
	boundary: Boundary,
	action_name: String,
	changes: Array[PropertyChange],
	merge_mode: UndoRedo.MergeMode = UndoRedo.MERGE_DISABLE,
) -> void:
	undo_redo.create_action(action_name, merge_mode, boundary)
	for change in changes:
		undo_redo.add_do_property(change.object, change.property, change.new_value)
		undo_redo.add_undo_property(change.object, change.property, change.old_value)
	undo_redo.add_do_method(boundary, &"build")
	undo_redo.add_undo_method(boundary, &"build")
	undo_redo.commit_action()
	edit_committed.emit()


func _clone_vertices(source: Array[BoundaryVertex]) -> Array[BoundaryVertex]:
	var cloned: Array[BoundaryVertex] = []
	cloned.resize(source.size())
	for i in source.size():
		var item := source[i]
		# surface は共有リソース参照のため、浅いコピーで参照を維持する。
		cloned[i] = item.duplicate() as BoundaryVertex if item != null else BoundaryVertex.new()
	return cloned


func _sanitize_corner_radii(
	boundary: Boundary,
	list: Array[BoundaryVertex],
) -> void:
	for i in list.size():
		if not Boundary.can_round_vertex_in(list, boundary.default_surface, i):
			list[i].corner_radius = 0.0


class EdgeHit:
	var edge: int
	var t: float

	func _init(hit_edge: int, hit_t: float) -> void:
		edge = hit_edge
		t = hit_t


class PropertyChange:
	var object: Object
	var property: StringName
	var new_value: Variant
	var old_value: Variant

	func _init(
		target_object: Object,
		prop: StringName,
		next_val: Variant,
		prev_val: Variant,
	) -> void:
		object = target_object
		property = prop
		new_value = next_val
		old_value = prev_val
