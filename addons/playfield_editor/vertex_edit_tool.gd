@tool
extends RefCounted
## Boundary と Block の2Dビューポート頂点・辺編集と幾何制約連動 Undo 記録を担うツール。

signal selection_changed
signal edit_committed

enum DragMode {
	NONE,
	BOUNDARY_VERTEX,
	BOUNDARY_BULGE,
	BLOCK_VERTEX,
}

const Settings = preload("res://addons/playfield_editor/editor_settings.gd")
const EditorGeometry = preload("res://addons/playfield_editor/editor_geometry.gd")
const SymmetrySnapTool = preload("res://addons/playfield_editor/symmetry_snap_tool.gd")
const HANDLE_PICK_RADIUS: float = 10.0
const EDGE_PICK_DISTANCE: float = 8.0

var undo_redo: EditorUndoRedoManager
var settings: Settings
var symmetry_tool: SymmetrySnapTool

var target_node: Node2D
var selected_vertex: int = -1
var selected_edge: int = -1
var hovered_vertex: int = -1
var hovered_edge: int = -1
var hovered_bulge_edge: int = -1
var symmetry_markers_field: PackedVector2Array
var active_symmetry_snap: bool = false
var active_symmetry_target: Vector2 = Vector2.ZERO

var _drag_mode: DragMode = DragMode.NONE
var _drag_start_position: Vector2 = Vector2.ZERO
var _drag_start_bulge: float = 0.0
var _drag_start_radius_a: float = 0.0
var _drag_start_radius_b: float = 0.0
var _drag_start_block_vertices: PackedVector2Array
var _drag_modified: bool = false


## ドラッグ中の頂点（Boundary / Block）の表示用座標を返す。非ドラッグ時は空辞書を返す。
func get_dragged_vertex_info(playfield: Playfield) -> Dictionary:
	if not is_instance_valid(target_node) or selected_vertex < 0:
		return {}
	if _drag_mode == DragMode.BOUNDARY_VERTEX and target_node is Boundary:
		var boundary := target_node as Boundary
		if selected_vertex >= boundary.vertices.size():
			return {}
		var vertex := boundary.vertices[selected_vertex]
		if vertex == null:
			return {}
		var current_pos := (
			playfield.to_local(boundary.to_global(vertex.position))
			if playfield != null
			else vertex.position
		)
		return {"position": current_pos}
	elif _drag_mode == DragMode.BLOCK_VERTEX and target_node is Block:
		var block := target_node as Block
		if selected_vertex >= block.vertices.size():
			return {}
		var local_pt := block_display_local_point(block, selected_vertex)
		var current_pos := (
			playfield.to_local(block.to_global(local_pt)) if playfield != null else local_pt
		)
		return {"position": current_pos}
	else:
		return {}


## 編集対象ノード（Boundary または Block、対象外なら null）を切り替える。
func set_target(node: Node2D) -> void:
	if target_node == node:
		validate_selection()
		return
	cancel_drag()
	target_node = node
	selected_vertex = -1
	selected_edge = -1
	hovered_vertex = -1
	hovered_edge = -1
	hovered_bulge_edge = -1
	selection_changed.emit()


## 現在頂点または Bulge ハンドルをドラッグ中であるかを返す。
func is_dragging() -> bool:
	return _drag_mode != DragMode.NONE


func is_dragging_bulge() -> bool:
	return _drag_mode == DragMode.BOUNDARY_BULGE


## 頂点・辺の選択インデックスを現在の頂点数に合わせて補正する。
func validate_selection() -> void:
	var count := _vertex_count()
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


## 進行中のドラッグ操作を破棄して開始前の値へ戻す。
func cancel_drag() -> void:
	if _drag_mode == DragMode.NONE:
		return
	if _drag_modified and is_instance_valid(target_node):
		match _drag_mode:
			DragMode.BOUNDARY_VERTEX:
				var boundary := target_node as Boundary
				if (
					boundary != null
					and selected_vertex >= 0
					and selected_vertex < (boundary.vertices.size())
				):
					boundary.vertices[selected_vertex].position = _drag_start_position
					boundary.build()
			DragMode.BOUNDARY_BULGE:
				var boundary := target_node as Boundary
				if (
					boundary != null
					and selected_edge >= 0
					and selected_edge < (boundary.vertices.size())
				):
					var count := boundary.vertices.size()
					var next := (selected_edge + 1) % count
					boundary.vertices[selected_edge].bulge = _drag_start_bulge
					boundary.vertices[selected_edge].corner_radius = _drag_start_radius_a
					boundary.vertices[next].corner_radius = _drag_start_radius_b
					boundary.build()
			DragMode.BLOCK_VERTEX:
				var block := target_node as Block
				if block != null:
					block.vertices = _drag_start_block_vertices.duplicate()
					block.build()

	_drag_mode = DragMode.NONE
	_drag_modified = false
	symmetry_markers_field = PackedVector2Array()
	active_symmetry_snap = false


## 2D ビューポートの入力イベントを処理し、消費した場合は true を返す。
func handle_input(
	event: InputEvent,
	playfield: Playfield,
	viewport_to_screen: Transform2D,
) -> bool:
	if not is_instance_valid(target_node):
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


## Boundary 頂点の角丸半径を Undo 履歴付きで更新する。
func commit_boundary_corner_radius(vertex_index: int, new_radius: float) -> void:
	var boundary := target_node as Boundary
	if boundary == null or vertex_index < 0 or vertex_index >= boundary.vertices.size():
		return
	if not boundary.can_round_vertex(vertex_index):
		return
	var vertex := boundary.vertices[vertex_index]
	if vertex == null:
		return
	var clamped := maxf(0.0, new_radius)
	if is_equal_approx(vertex.corner_radius, clamped):
		return

	undo_redo.create_action("Set Boundary Vertex Corner Radius", UndoRedo.MERGE_ENDS, boundary)
	undo_redo.add_do_property(vertex, &"corner_radius", clamped)
	undo_redo.add_undo_property(vertex, &"corner_radius", vertex.corner_radius)
	undo_redo.add_do_method(boundary, &"build")
	undo_redo.add_undo_method(boundary, &"build")
	undo_redo.commit_action()
	edit_committed.emit()


## Boundary 辺の Bulge を幾何制約リセット込みの1回の Undo 操作として更新する。
func commit_boundary_edge_bulge(edge_index: int, new_bulge: float) -> void:
	var boundary := target_node as Boundary
	if boundary == null or edge_index < 0 or edge_index >= boundary.vertices.size():
		return
	var count := boundary.vertices.size()
	var next := (edge_index + 1) % count
	var vertex := boundary.vertices[edge_index]
	var next_vertex := boundary.vertices[next]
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

	undo_redo.create_action("Set Boundary Edge Bulge", merge_mode, boundary)
	undo_redo.add_do_property(vertex, &"bulge", clamped)
	undo_redo.add_undo_property(vertex, &"bulge", vertex.bulge)
	if reset_curr_corner:
		undo_redo.add_do_property(vertex, &"corner_radius", 0.0)
		undo_redo.add_undo_property(vertex, &"corner_radius", vertex.corner_radius)
	if reset_next_corner:
		undo_redo.add_do_property(next_vertex, &"corner_radius", 0.0)
		undo_redo.add_undo_property(next_vertex, &"corner_radius", next_vertex.corner_radius)
	undo_redo.add_do_method(boundary, &"build")
	undo_redo.add_undo_method(boundary, &"build")
	undo_redo.commit_action()
	edit_committed.emit()


## Boundary 辺の Open を幾何制約リセット（bulge=0, surface=null, 両端角丸=0）込みの1回の Undo 操作として更新する。
func commit_boundary_edge_open(edge_index: int, is_open: bool) -> void:
	var boundary := target_node as Boundary
	if boundary == null or edge_index < 0 or edge_index >= boundary.vertices.size():
		return
	var count := boundary.vertices.size()
	var next := (edge_index + 1) % count
	var vertex := boundary.vertices[edge_index]
	var next_vertex := boundary.vertices[next]
	if vertex == null or next_vertex == null or vertex.open == is_open:
		return

	if is_open and hovered_bulge_edge == edge_index:
		hovered_bulge_edge = -1

	undo_redo.create_action("Set Boundary Edge Open", UndoRedo.MERGE_DISABLE, boundary)
	undo_redo.add_do_property(vertex, &"open", is_open)
	undo_redo.add_undo_property(vertex, &"open", vertex.open)
	if is_open:
		if vertex.bulge != 0.0:
			undo_redo.add_do_property(vertex, &"bulge", 0.0)
			undo_redo.add_undo_property(vertex, &"bulge", vertex.bulge)
		if vertex.surface != null:
			undo_redo.add_do_property(vertex, &"surface", null)
			undo_redo.add_undo_property(vertex, &"surface", vertex.surface)
		if vertex.corner_radius != 0.0:
			undo_redo.add_do_property(vertex, &"corner_radius", 0.0)
			undo_redo.add_undo_property(vertex, &"corner_radius", vertex.corner_radius)
		if next_vertex.corner_radius != 0.0:
			undo_redo.add_do_property(next_vertex, &"corner_radius", 0.0)
			undo_redo.add_undo_property(next_vertex, &"corner_radius", next_vertex.corner_radius)
	undo_redo.add_do_method(boundary, &"build")
	undo_redo.add_undo_method(boundary, &"build")
	undo_redo.commit_action()
	edit_committed.emit()


## Boundary 辺の上書き Surface を隣接角丸リセット込みの1回の Undo 操作として更新する。
func commit_boundary_edge_surface(edge_index: int, new_surface: PlayfieldSurface) -> void:
	var boundary := target_node as Boundary
	if boundary == null or edge_index < 0 or edge_index >= boundary.vertices.size():
		return
	var count := boundary.vertices.size()
	var prev := posmod(edge_index - 1, count)
	var next := (edge_index + 1) % count
	var vertex := boundary.vertices[edge_index]
	var next_vertex := boundary.vertices[next]
	if vertex == null or next_vertex == null or vertex.open or vertex.surface == new_surface:
		return

	var next_effective := new_surface if new_surface != null else boundary.default_surface
	var prev_effective := boundary.get_effective_surface(prev)
	var after_effective := boundary.get_effective_surface(next)

	undo_redo.create_action("Set Boundary Edge Surface", UndoRedo.MERGE_DISABLE, boundary)
	undo_redo.add_do_property(vertex, &"surface", new_surface)
	undo_redo.add_undo_property(vertex, &"surface", vertex.surface)
	if prev_effective != next_effective and vertex.corner_radius != 0.0:
		undo_redo.add_do_property(vertex, &"corner_radius", 0.0)
		undo_redo.add_undo_property(vertex, &"corner_radius", vertex.corner_radius)
	if after_effective != next_effective and next_vertex.corner_radius != 0.0:
		undo_redo.add_do_property(next_vertex, &"corner_radius", 0.0)
		undo_redo.add_undo_property(next_vertex, &"corner_radius", next_vertex.corner_radius)
	undo_redo.add_do_method(boundary, &"build")
	undo_redo.add_undo_method(boundary, &"build")
	undo_redo.commit_action()
	edit_committed.emit()


## Boundary の選択中頂点を削除し、新たに生じる隣接制約違反の角丸リセットと合わせて1回の Undo 操作にする。
func remove_boundary_vertex(vertex_index: int) -> void:
	var boundary := target_node as Boundary
	if boundary == null:
		return
	var count := boundary.vertices.size()
	if count <= 3 or vertex_index < 0 or vertex_index >= count:
		return

	var before_list := _clone_boundary_vertices(boundary.vertices)
	var after_list := _clone_boundary_vertices(boundary.vertices)
	after_list.remove_at(vertex_index)
	_sanitize_boundary_corner_radii(boundary, after_list)

	undo_redo.create_action("Remove Boundary Vertex")
	undo_redo.add_do_property(boundary, &"vertices", after_list)
	undo_redo.add_undo_property(boundary, &"vertices", before_list)
	undo_redo.add_do_method(boundary, &"build")
	undo_redo.add_undo_method(boundary, &"build")
	undo_redo.commit_action()

	selected_vertex = -1
	selected_edge = -1
	selection_changed.emit()
	edit_committed.emit()


## Block の表示ローカル座標頂点（mirrored 適用後）を返す。
static func block_display_local_point(block: Block, index: int) -> Vector2:
	var raw := block.vertices[index]
	return Vector2(-raw.x, raw.y) if block.mirrored else raw


## Block の表示ローカル座標を正規データ座標（mirrored 逆変換）へ戻す。
static func block_canonical_local_point(block: Block, display_local: Vector2) -> Vector2:
	return Vector2(-display_local.x, display_local.y) if block.mirrored else display_local


## Boundary の辺中点（円弧頂点）のローカル座標を返す。
static func boundary_edge_midpoint(boundary: Boundary, edge_index: int) -> Vector2:
	var count := boundary.vertices.size()
	var curr := boundary.vertices[edge_index]
	var next := boundary.vertices[(edge_index + 1) % count]
	return EditorGeometry.arc_point(curr.position, next.position, curr.bulge, 0.5)


func _vertex_count() -> int:
	if target_node is Boundary:
		return (target_node as Boundary).vertices.size()
	elif target_node is Block:
		return (target_node as Block).vertices.size()
	else:
		return 0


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
		if target_node is Boundary and selected_vertex != -1:
			if (target_node as Boundary).vertices.size() > 3:
				remove_boundary_vertex(selected_vertex)
			return true
		elif target_node is Block and selected_vertex != -1:
			var block := target_node as Block
			if block.vertices.size() > 3:
				_remove_block_vertex(block, selected_vertex)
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

	if target_node is Boundary:
		return _handle_boundary_left_press(
			target_node as Boundary,
			event,
			playfield,
			viewport_to_screen,
		)
	elif target_node is Block:
		return _handle_block_left_press(
			target_node as Block,
			event,
			playfield,
			viewport_to_screen,
		)
	else:
		return false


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
		DragMode.BOUNDARY_VERTEX:
			var boundary := target_node as Boundary
			if boundary != null and selected_vertex >= 0:
				var node_to_screen := (
					viewport_to_screen * boundary.get_global_transform_with_canvas()
				)
				var raw_local := node_to_screen.affine_inverse() * event.position
				var snapped_local := raw_local
				symmetry_markers_field = PackedVector2Array()
				active_symmetry_snap = false

				if playfield != null and boundary.get_parent() == playfield:
					var field_to_screen := (
						viewport_to_screen * playfield.get_global_transform_with_canvas()
					)
					var raw_field := field_to_screen.affine_inverse() * event.position
					var sym := (
						symmetry_tool
						. evaluate_boundary_vertex(
							playfield,
							boundary,
							selected_vertex,
							raw_field,
							field_to_screen,
							settings.get_scaled_snap_distance(),
							bypass,
						)
					)
					symmetry_markers_field = sym.markers_field
					if sym.has_snap:
						active_symmetry_snap = true
						active_symmetry_target = sym.snapped_field_position
						snapped_local = boundary.to_local(
							playfield.to_global(sym.snapped_field_position)
						)
					else:
						var snapped_field := settings.snap_vertex_to_grid(raw_field, bypass)
						snapped_local = boundary.to_local(playfield.to_global(snapped_field))
				else:
					snapped_local = settings.snap_vertex_to_grid(raw_local, bypass)

				boundary.vertices[selected_vertex].position = snapped_local
				boundary.build()
				_drag_modified = true
				edit_committed.emit()
				return true

		DragMode.BOUNDARY_BULGE:
			var boundary := target_node as Boundary
			if boundary != null and selected_edge >= 0:
				var count := boundary.vertices.size()
				var next := (selected_edge + 1) % count
				var node_to_screen := (
					viewport_to_screen * boundary.get_global_transform_with_canvas()
				)
				var local_mouse := node_to_screen.affine_inverse() * event.position
				var a := boundary.vertices[selected_edge].position
				var b := boundary.vertices[next].position
				var new_bulge := EditorGeometry.bulge_through_point(a, b, local_mouse)
				if absf(new_bulge) < 0.015 and not bypass:
					new_bulge = 0.0
				boundary.vertices[selected_edge].bulge = new_bulge
				if absf(new_bulge) >= PlayfieldGeometry.ARC_EPSILON:
					boundary.vertices[selected_edge].corner_radius = 0.0
					boundary.vertices[next].corner_radius = 0.0
				else:
					boundary.vertices[selected_edge].corner_radius = _drag_start_radius_a
					boundary.vertices[next].corner_radius = _drag_start_radius_b
				boundary.build()
				_drag_modified = true
				edit_committed.emit()
				return true

		DragMode.BLOCK_VERTEX:
			var block := target_node as Block
			if block != null and selected_vertex >= 0:
				var canonical := _snap_block_screen_to_canonical(
					block,
					playfield,
					event.position,
					viewport_to_screen,
					bypass,
				)
				var updated := block.vertices.duplicate()
				updated[selected_vertex] = canonical
				block.vertices = updated
				block.build()
				_drag_modified = true
				edit_committed.emit()
				return true

	return false


func _handle_boundary_left_press(
	boundary: Boundary,
	event: InputEventMouseButton,
	_playfield: Playfield,
	viewport_to_screen: Transform2D,
) -> bool:
	var scale := EditorInterface.get_editor_scale()
	var pick_radius := HANDLE_PICK_RADIUS * scale
	var node_to_screen := viewport_to_screen * boundary.get_global_transform_with_canvas()
	var count := boundary.vertices.size()

	# 1. 頂点ハンドルのヒット判定
	var hit_vertex := _pick_boundary_vertex(boundary, event.position, node_to_screen, pick_radius)
	if hit_vertex != -1:
		selected_vertex = hit_vertex
		selected_edge = -1
		hovered_bulge_edge = -1
		_drag_mode = DragMode.BOUNDARY_VERTEX
		_drag_start_position = boundary.vertices[hit_vertex].position
		_drag_modified = false
		selection_changed.emit()
		return true

	# 2. 選択中の壁あり辺の Bulge 中点ハンドルのヒット判定
	var hit_bulge := _pick_boundary_bulge_handle(
		boundary,
		event.position,
		node_to_screen,
		pick_radius,
	)
	if hit_bulge != -1 and not event.double_click:
		var next := (hit_bulge + 1) % count
		selected_vertex = -1
		selected_edge = hit_bulge
		_drag_mode = DragMode.BOUNDARY_BULGE
		_drag_start_bulge = boundary.vertices[hit_bulge].bulge
		_drag_start_radius_a = boundary.vertices[hit_bulge].corner_radius
		_drag_start_radius_b = boundary.vertices[next].corner_radius
		_drag_modified = false
		selection_changed.emit()
		return true

	# 3. 0〜2頂点の初期作成時は末尾へ頂点を追加
	if count < 3:
		var bypass := settings.is_bypass_pressed(event)
		var local_pos := (
			settings
			. snap_vertex_to_grid(
				node_to_screen.affine_inverse() * event.position,
				bypass,
			)
		)
		_append_boundary_vertex(boundary, local_pos)
		return true

	# 4. 辺のクリック選択またはダブルクリックによる頂点挿入
	var edge_hit := _pick_boundary_edge(
		boundary,
		event.position,
		node_to_screen,
		EDGE_PICK_DISTANCE * scale,
	)
	if edge_hit.edge != -1:
		if event.double_click:
			_insert_boundary_vertex(boundary, int(edge_hit.edge), float(edge_hit.t))
		else:
			selected_vertex = -1
			selected_edge = int(edge_hit.edge)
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


func _handle_block_left_press(
	block: Block,
	event: InputEventMouseButton,
	playfield: Playfield,
	viewport_to_screen: Transform2D,
) -> bool:
	var scale := EditorInterface.get_editor_scale()
	var pick_radius := HANDLE_PICK_RADIUS * scale
	var node_to_screen := viewport_to_screen * block.get_global_transform_with_canvas()
	var count := block.vertices.size()

	var hit_vertex := _pick_block_vertex(block, event.position, node_to_screen, pick_radius)
	if hit_vertex != -1:
		selected_vertex = hit_vertex
		selected_edge = -1
		_drag_mode = DragMode.BLOCK_VERTEX
		_drag_start_block_vertices = block.vertices.duplicate()
		_drag_modified = false
		selection_changed.emit()
		return true

	if count < 3:
		var bypass := settings.is_bypass_pressed(event)
		var canonical := _snap_block_screen_to_canonical(
			block,
			playfield,
			event.position,
			viewport_to_screen,
			bypass,
		)
		_append_block_vertex(block, canonical)
		return true

	if event.double_click:
		var edge_hit := _pick_block_edge(
			block,
			event.position,
			node_to_screen,
			EDGE_PICK_DISTANCE * scale,
		)
		if edge_hit.edge != -1:
			_insert_block_vertex(block, int(edge_hit.edge), edge_hit.local_point as Vector2)
			return true

	# 頂点ハンドル外での通常ドラッグは Godot 標準のノード移動・回転へ委ねる。
	if selected_vertex != -1:
		selected_vertex = -1
		selection_changed.emit()
	return false


func _finish_drag() -> void:
	var mode := _drag_mode
	_drag_mode = DragMode.NONE
	symmetry_markers_field = PackedVector2Array()
	var snapped_by_symmetry := active_symmetry_snap
	active_symmetry_snap = false

	if not _drag_modified or not is_instance_valid(target_node):
		_drag_modified = false
		return
	_drag_modified = false

	match mode:
		DragMode.BOUNDARY_VERTEX:
			var boundary := target_node as Boundary
			if boundary == null or selected_vertex < 0:
				return
			var vertex := boundary.vertices[selected_vertex]
			var final_pos := vertex.position
			if final_pos.is_equal_approx(_drag_start_position):
				return
			var action_name := (
				"Snap Boundary Vertex" if snapped_by_symmetry else "Move Boundary Vertex"
			)
			vertex.position = _drag_start_position
			undo_redo.create_action(action_name, UndoRedo.MERGE_DISABLE, boundary)
			undo_redo.add_do_property(vertex, &"position", final_pos)
			undo_redo.add_undo_property(vertex, &"position", _drag_start_position)
			undo_redo.add_do_method(boundary, &"build")
			undo_redo.add_undo_method(boundary, &"build")
			undo_redo.commit_action()
			edit_committed.emit()

		DragMode.BOUNDARY_BULGE:
			var boundary := target_node as Boundary
			if boundary == null or selected_edge < 0:
				return
			var count := boundary.vertices.size()
			var next := (selected_edge + 1) % count
			var vertex := boundary.vertices[selected_edge]
			var next_vertex := boundary.vertices[next]
			var final_bulge := vertex.bulge
			var final_ra := vertex.corner_radius
			var final_rb := next_vertex.corner_radius
			if is_equal_approx(final_bulge, _drag_start_bulge):
				return
			vertex.bulge = _drag_start_bulge
			vertex.corner_radius = _drag_start_radius_a
			next_vertex.corner_radius = _drag_start_radius_b

			undo_redo.create_action("Set Boundary Edge Bulge", UndoRedo.MERGE_DISABLE, boundary)
			undo_redo.add_do_property(vertex, &"bulge", final_bulge)
			undo_redo.add_undo_property(vertex, &"bulge", _drag_start_bulge)
			if not is_equal_approx(final_ra, _drag_start_radius_a):
				undo_redo.add_do_property(vertex, &"corner_radius", final_ra)
				undo_redo.add_undo_property(vertex, &"corner_radius", _drag_start_radius_a)
			if not is_equal_approx(final_rb, _drag_start_radius_b):
				undo_redo.add_do_property(next_vertex, &"corner_radius", final_rb)
				undo_redo.add_undo_property(next_vertex, &"corner_radius", _drag_start_radius_b)
			undo_redo.add_do_method(boundary, &"build")
			undo_redo.add_undo_method(boundary, &"build")
			undo_redo.commit_action()
			edit_committed.emit()

		DragMode.BLOCK_VERTEX:
			var block := target_node as Block
			if block == null:
				return
			var final_vertices := block.vertices.duplicate()
			if final_vertices == _drag_start_block_vertices:
				return
			block.vertices = _drag_start_block_vertices.duplicate()
			undo_redo.create_action("Move Block Vertex")
			undo_redo.add_do_property(block, &"vertices", final_vertices)
			undo_redo.add_undo_property(block, &"vertices", _drag_start_block_vertices)
			undo_redo.add_do_method(block, &"build")
			undo_redo.add_undo_method(block, &"build")
			undo_redo.commit_action()
			edit_committed.emit()


func _append_boundary_vertex(boundary: Boundary, local_pos: Vector2) -> void:
	var before_list := _clone_boundary_vertices(boundary.vertices)
	var after_list := _clone_boundary_vertices(boundary.vertices)
	var added := BoundaryVertex.new()
	added.position = local_pos
	after_list.append(added)

	undo_redo.create_action("Add Boundary Vertex")
	undo_redo.add_do_property(boundary, &"vertices", after_list)
	undo_redo.add_undo_property(boundary, &"vertices", before_list)
	undo_redo.add_do_method(boundary, &"build")
	undo_redo.add_undo_method(boundary, &"build")
	undo_redo.commit_action()

	selected_vertex = after_list.size() - 1
	selected_edge = -1
	hovered_bulge_edge = -1
	selection_changed.emit()
	edit_committed.emit()


func _insert_boundary_vertex(boundary: Boundary, edge_index: int, t: float) -> void:
	var count := boundary.vertices.size()
	if edge_index < 0 or edge_index >= count:
		return
	var before_list := _clone_boundary_vertices(boundary.vertices)
	var after_list := _clone_boundary_vertices(boundary.vertices)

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

	undo_redo.create_action("Insert Boundary Vertex")
	undo_redo.add_do_property(boundary, &"vertices", after_list)
	undo_redo.add_undo_property(boundary, &"vertices", before_list)
	undo_redo.add_do_method(boundary, &"build")
	undo_redo.add_undo_method(boundary, &"build")
	undo_redo.commit_action()

	selected_vertex = edge_index + 1
	selected_edge = -1
	hovered_bulge_edge = -1
	selection_changed.emit()
	edit_committed.emit()


func _append_block_vertex(block: Block, canonical_point: Vector2) -> void:
	var before := block.vertices.duplicate()
	var after := block.vertices.duplicate()
	after.append(canonical_point)

	undo_redo.create_action("Add Block Vertex")
	undo_redo.add_do_property(block, &"vertices", after)
	undo_redo.add_undo_property(block, &"vertices", before)
	undo_redo.add_do_method(block, &"build")
	undo_redo.add_undo_method(block, &"build")
	undo_redo.commit_action()

	selected_vertex = after.size() - 1
	selection_changed.emit()
	edit_committed.emit()


func _insert_block_vertex(block: Block, edge_index: int, display_local: Vector2) -> void:
	var before := block.vertices.duplicate()
	var after := block.vertices.duplicate()
	var canonical := block_canonical_local_point(block, display_local)
	after.insert(edge_index + 1, canonical)

	undo_redo.create_action("Insert Block Vertex")
	undo_redo.add_do_property(block, &"vertices", after)
	undo_redo.add_undo_property(block, &"vertices", before)
	undo_redo.add_do_method(block, &"build")
	undo_redo.add_undo_method(block, &"build")
	undo_redo.commit_action()

	selected_vertex = edge_index + 1
	selection_changed.emit()
	edit_committed.emit()


func _remove_block_vertex(block: Block, vertex_index: int) -> void:
	if block.vertices.size() <= 3 or vertex_index < 0 or vertex_index >= block.vertices.size():
		return
	var before := block.vertices.duplicate()
	var after := block.vertices.duplicate()
	after.remove_at(vertex_index)

	undo_redo.create_action("Remove Block Vertex")
	undo_redo.add_do_property(block, &"vertices", after)
	undo_redo.add_undo_property(block, &"vertices", before)
	undo_redo.add_do_method(block, &"build")
	undo_redo.add_undo_method(block, &"build")
	undo_redo.commit_action()

	selected_vertex = -1
	selection_changed.emit()
	edit_committed.emit()


func _update_hover(screen_pos: Vector2, viewport_to_screen: Transform2D) -> void:
	var scale := EditorInterface.get_editor_scale()
	var pick_radius := HANDLE_PICK_RADIUS * scale
	var prev_v := hovered_vertex
	var prev_e := hovered_edge
	var prev_b := hovered_bulge_edge
	hovered_vertex = -1
	hovered_edge = -1
	hovered_bulge_edge = -1

	if target_node is Boundary:
		var boundary := target_node as Boundary
		var node_to_screen := viewport_to_screen * boundary.get_global_transform_with_canvas()
		hovered_vertex = _pick_boundary_vertex(boundary, screen_pos, node_to_screen, pick_radius)
		if hovered_vertex == -1:
			hovered_bulge_edge = _pick_boundary_bulge_handle(
				boundary,
				screen_pos,
				node_to_screen,
				pick_radius,
			)
			if hovered_bulge_edge == -1 and boundary.vertices.size() >= 3:
				var hit := _pick_boundary_edge(
					boundary,
					screen_pos,
					node_to_screen,
					EDGE_PICK_DISTANCE * scale,
				)
				hovered_edge = int(hit.edge)
	elif target_node is Block:
		var block := target_node as Block
		var node_to_screen := viewport_to_screen * block.get_global_transform_with_canvas()
		hovered_vertex = _pick_block_vertex(block, screen_pos, node_to_screen, pick_radius)
		if hovered_vertex == -1 and block.vertices.size() >= 3:
			var hit := _pick_block_edge(
				block,
				screen_pos,
				node_to_screen,
				EDGE_PICK_DISTANCE * scale,
			)
			hovered_edge = int(hit.edge)

	if prev_v != hovered_vertex or prev_e != hovered_edge or prev_b != hovered_bulge_edge:
		edit_committed.emit()


func _pick_boundary_vertex(
	boundary: Boundary,
	screen_pos: Vector2,
	node_to_screen: Transform2D,
	max_dist: float,
) -> int:
	var best_index := -1
	var best_dist := max_dist
	for i in boundary.vertices.size():
		var vertex := boundary.vertices[i]
		if vertex == null:
			continue
		var dist := screen_pos.distance_to(node_to_screen * vertex.position)
		if dist <= best_dist:
			best_dist = dist
			best_index = i
	return best_index


func _snap_block_screen_to_canonical(
	block: Block,
	playfield: Playfield,
	screen_pos: Vector2,
	viewport_to_screen: Transform2D,
	bypass: bool,
) -> Vector2:
	var world_point := viewport_to_screen.affine_inverse() * screen_pos
	var snapped_world := world_point
	if playfield != null and block.get_parent() == playfield:
		var field_point := playfield.to_local(world_point)
		field_point = settings.snap_vertex_to_grid(field_point, bypass)
		snapped_world = playfield.to_global(field_point)
	else:
		snapped_world = settings.snap_vertex_to_grid(world_point, bypass)
	return block_canonical_local_point(block, block.to_local(snapped_world))


func _pick_boundary_bulge_handle(
	boundary: Boundary,
	screen_pos: Vector2,
	node_to_screen: Transform2D,
	max_dist: float,
) -> int:
	var count := boundary.vertices.size()
	if count < 3 or selected_edge < 0 or selected_edge >= count:
		return -1
	var vertex := boundary.vertices[selected_edge]
	if vertex == null or vertex.open or boundary.vertices[(selected_edge + 1) % count] == null:
		return -1
	var midpoint := boundary_edge_midpoint(boundary, selected_edge)
	if screen_pos.distance_to(node_to_screen * midpoint) <= max_dist:
		return selected_edge
	return -1


func _pick_boundary_edge(
	boundary: Boundary,
	screen_pos: Vector2,
	node_to_screen: Transform2D,
	max_dist: float,
) -> Dictionary:
	var count := boundary.vertices.size()
	if count < 3:
		return {"edge": -1, "t": 0.5}
	var best_edge := -1
	var best_t := 0.5
	var best_dist := max_dist

	for i in count:
		var curr := boundary.vertices[i]
		var next := boundary.vertices[(i + 1) % count]
		if curr == null or next == null:
			continue
		var steps := 16 if absf(curr.bulge) >= PlayfieldGeometry.ARC_EPSILON else 1
		var prev_pt := node_to_screen * curr.position
		for s in range(1, steps + 1):
			var t1 := float(s) / float(steps)
			var next_pt := (
				node_to_screen
				* (
					EditorGeometry
					. arc_point(
						curr.position,
						next.position,
						curr.bulge,
						t1,
					)
				)
			)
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
				best_t = lerpf(t0, t1, sub_t)
			prev_pt = next_pt

	return {"edge": best_edge, "t": best_t}


func _pick_block_vertex(
	block: Block,
	screen_pos: Vector2,
	node_to_screen: Transform2D,
	max_dist: float,
) -> int:
	var best_index := -1
	var best_dist := max_dist
	for i in block.vertices.size():
		var local_pt := block_display_local_point(block, i)
		var dist := screen_pos.distance_to(node_to_screen * local_pt)
		if dist <= best_dist:
			best_dist = dist
			best_index = i
	return best_index


func _pick_block_edge(
	block: Block,
	screen_pos: Vector2,
	node_to_screen: Transform2D,
	max_dist: float,
) -> Dictionary:
	var count := block.vertices.size()
	if count < 3:
		return {"edge": -1, "local_point": Vector2.ZERO}
	var best_edge := -1
	var best_local := Vector2.ZERO
	var best_dist := max_dist

	for i in count:
		var a_local := block_display_local_point(block, i)
		var b_local := block_display_local_point(block, (i + 1) % count)
		var a_screen := node_to_screen * a_local
		var b_screen := node_to_screen * b_local
		var closest := Geometry2D.get_closest_point_to_segment(screen_pos, a_screen, b_screen)
		var dist := screen_pos.distance_to(closest)
		if dist <= best_dist:
			best_dist = dist
			best_edge = i
			var len_sq := a_screen.distance_squared_to(b_screen)
			var t := (
				clampf((closest - a_screen).dot(b_screen - a_screen) / len_sq, 0.05, 0.95)
				if len_sq > 0.0001
				else 0.5
			)
			best_local = a_local.lerp(b_local, t)

	return {"edge": best_edge, "local_point": best_local}


func _clone_boundary_vertices(source: Array[BoundaryVertex]) -> Array[BoundaryVertex]:
	var cloned: Array[BoundaryVertex] = []
	for item in source:
		if item == null:
			cloned.append(BoundaryVertex.new())
		else:
			var copy := BoundaryVertex.new()
			copy.position = item.position
			copy.corner_radius = item.corner_radius
			copy.bulge = item.bulge
			copy.open = item.open
			copy.surface = item.surface
			cloned.append(copy)
	return cloned


func _sanitize_boundary_corner_radii(
	boundary: Boundary,
	list: Array[BoundaryVertex],
) -> void:
	var count := list.size()
	if count < 3:
		return
	for i in count:
		var prev := list[posmod(i - 1, count)]
		var curr := list[i]
		var next := list[(i + 1) % count]
		var prev_surf := prev.surface if prev.surface != null else boundary.default_surface
		var curr_surf := curr.surface if curr.surface != null else boundary.default_surface
		var allowed := (
			not prev.open
			and not curr.open
			and absf(prev.bulge) < PlayfieldGeometry.ARC_EPSILON
			and absf(curr.bulge) < PlayfieldGeometry.ARC_EPSILON
			and prev_surf == curr_surf
			and (
				PlayfieldGeometry
				. has_valid_corner_angle(
					prev.position,
					curr.position,
					next.position,
				)
			)
		)
		if not allowed:
			curr.corner_radius = 0.0
