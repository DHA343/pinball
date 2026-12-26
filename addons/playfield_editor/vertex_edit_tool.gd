@tool
extends RefCounted
## Boundary と Block の2Dビューポート頂点・辺編集の共通窓口。要素別ハンドラへ処理を委譲する。

signal selection_changed
signal edit_committed
signal hover_changed

const Settings = preload("res://addons/playfield_editor/editor_settings.gd")
const SymmetrySnapTool = preload("res://addons/playfield_editor/symmetry_snap_tool.gd")
const BoundaryVertexEditor = preload("res://addons/playfield_editor/boundary_vertex_editor.gd")
const BlockVertexEditor = preload("res://addons/playfield_editor/block_vertex_editor.gd")

var undo_redo: EditorUndoRedoManager:
	set(value):
		undo_redo = value
		_boundary_editor.undo_redo = value
		_block_editor.undo_redo = value

var settings: Settings:
	set(value):
		settings = value
		_boundary_editor.settings = value
		_block_editor.settings = value

var symmetry_tool: SymmetrySnapTool:
	set(value):
		symmetry_tool = value
		_boundary_editor.symmetry_tool = value

var target_node: Node2D

var selected_vertex: int:
	get:
		if target_node is Boundary:
			return _boundary_editor.selected_vertex
		elif target_node is Block:
			return _block_editor.selected_vertex
		return -1

var selected_edge: int:
	get:
		return _boundary_editor.selected_edge if target_node is Boundary else -1

var hovered_vertex: int:
	get:
		if target_node is Boundary:
			return _boundary_editor.hovered_vertex
		elif target_node is Block:
			return _block_editor.hovered_vertex
		return -1

var hovered_edge: int:
	get:
		if target_node is Boundary:
			return _boundary_editor.hovered_edge
		elif target_node is Block:
			return _block_editor.hovered_edge
		return -1

var hovered_bulge_edge: int:
	get:
		return _boundary_editor.hovered_bulge_edge if target_node is Boundary else -1

var active_symmetry: SymmetrySnapTool.Result:
	get:
		return _boundary_editor.active_symmetry if target_node is Boundary else null

var _boundary_editor: BoundaryVertexEditor = BoundaryVertexEditor.new()
var _block_editor: BlockVertexEditor = BlockVertexEditor.new()


func _init() -> void:
	_boundary_editor.selection_changed.connect(_on_handler_selection_changed)
	_boundary_editor.edit_committed.connect(_on_handler_edit_committed)
	_boundary_editor.hover_changed.connect(_on_handler_hover_changed)
	_block_editor.selection_changed.connect(_on_handler_selection_changed)
	_block_editor.edit_committed.connect(_on_handler_edit_committed)
	_block_editor.hover_changed.connect(_on_handler_hover_changed)


## Block の表示ローカル座標頂点（mirrored 適用後）を返す。
static func block_display_local_point(block: Block, index: int) -> Vector2:
	return BlockVertexEditor.display_local_point(block, index)


## Block の表示ローカル座標を正規データ座標（mirrored 逆変換）へ戻す。
static func block_canonical_local_point(block: Block, display_local: Vector2) -> Vector2:
	return BlockVertexEditor.canonical_local_point(block, display_local)


## Boundary の辺中点（円弧頂点）のローカル座標を返す。
static func boundary_edge_midpoint(boundary: Boundary, edge_index: int) -> Vector2:
	return BoundaryVertexEditor.edge_midpoint(boundary, edge_index)


## ドラッグ中の頂点（Boundary / Block）の表示用座標を返す。非ドラッグ時は null を返す。
func get_dragged_vertex_coordinate(playfield: Playfield) -> DragCoordinate:
	var pos: Variant = null
	if target_node is Boundary:
		pos = _boundary_editor.get_dragged_position(playfield)
	elif target_node is Block:
		pos = _block_editor.get_dragged_position(playfield)
	return DragCoordinate.new(pos as Vector2) if pos != null else null


## 編集対象ノード（Boundary または Block、対象外なら null）を切り替える。
func set_target(node: Node2D) -> void:
	if target_node == node:
		validate_selection()
		return
	cancel_drag()
	target_node = node
	_boundary_editor.set_target(node as Boundary)
	_block_editor.set_target(node as Block)
	selection_changed.emit()


## 現在頂点または Bulge ハンドルをドラッグ中であるかを返す。
func is_dragging() -> bool:
	if target_node is Boundary:
		return _boundary_editor.is_dragging()
	elif target_node is Block:
		return _block_editor.is_dragging()
	return false


func is_dragging_bulge() -> bool:
	return target_node is Boundary and _boundary_editor.is_dragging_bulge()


## 頂点・辺の選択インデックスを現在の頂点数に合わせて補正する。
func validate_selection() -> void:
	if target_node is Boundary:
		_boundary_editor.validate_selection()
	elif target_node is Block:
		_block_editor.validate_selection()


## 進行中のドラッグ操作を破棄して開始前の値へ戻す。
func cancel_drag() -> void:
	_boundary_editor.cancel_drag()
	_block_editor.cancel_drag()


## 2D ビューポートの入力イベントを処理し、消費した場合は true を返す。
func handle_input(
	event: InputEvent,
	playfield: Playfield,
	viewport_to_screen: Transform2D,
) -> bool:
	if not is_instance_valid(target_node):
		return false
	if target_node is Boundary:
		return _boundary_editor.handle_input(event, playfield, viewport_to_screen)
	elif target_node is Block:
		return _block_editor.handle_input(event, playfield, viewport_to_screen)
	return false


## Boundary 頂点の角丸半径を Undo 履歴付きで更新する。
func commit_boundary_corner_radius(vertex_index: int, new_radius: float) -> void:
	_boundary_editor.commit_corner_radius(vertex_index, new_radius)


## Boundary 辺の Bulge を幾何制約リセット込みの1回の Undo 操作として更新する。
func commit_boundary_edge_bulge(edge_index: int, new_bulge: float) -> void:
	_boundary_editor.commit_edge_bulge(edge_index, new_bulge)


## Boundary 辺の Open を幾何制約リセット（bulge=0, surface=null, 両端角丸=0）込みの1回の Undo 操作として更新する。
func commit_boundary_edge_open(edge_index: int, is_open: bool) -> void:
	_boundary_editor.commit_edge_open(edge_index, is_open)


## Boundary 辺の上書き Surface を隣接角丸リセット込みの1回の Undo 操作として更新する。
func commit_boundary_edge_surface(edge_index: int, new_surface: PlayfieldSurface) -> void:
	_boundary_editor.commit_edge_surface(edge_index, new_surface)


## Boundary の選択中頂点を削除し、新たに生じる隣接制約違反の角丸リセットと合わせて1回の Undo 操作にする。
func remove_boundary_vertex(vertex_index: int) -> void:
	_boundary_editor.remove_vertex(vertex_index)


func _on_handler_selection_changed() -> void:
	selection_changed.emit()


func _on_handler_edit_committed() -> void:
	edit_committed.emit()


func _on_handler_hover_changed() -> void:
	hover_changed.emit()


class DragCoordinate:
	var position: Vector2

	func _init(coord: Vector2) -> void:
		position = coord
