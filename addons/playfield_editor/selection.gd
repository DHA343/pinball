@tool
extends RefCounted

const Boundary = preload("res://gameplay/playfield/boundary/playfield_boundary.gd")
const Wall = preload("res://gameplay/playfield/walls/wall.gd")
const WallEdit = preload("res://addons/playfield_editor/wall_edit.gd")
const MirrorSync = preload("res://addons/playfield_editor/mirror_sync.gd")

var plugin: EditorPlugin
var mirror_sync: MirrorSync
var selected: Node2D
var items: Array[Node2D] = []
var vertex: int = -1
var edge: int = -1


func set_nodes(nodes: Array[Node2D]) -> void:
	if nodes == items:
		return
	items = nodes
	selected = nodes[0] if nodes.size() == 1 else null
	clear_element()


func clear_element() -> void:
	vertex = -1
	edge = -1


func validate(wall_edit: WallEdit) -> void:
	if (
		not is_instance_valid(selected)
		or selected is not Wall
		or not plugin.can_edit_canvas(selected)
		or mirror_sync.source_for(selected)
	):
		clear_element()
		return
	var wall := selected as Wall
	if vertex >= wall_edit.vertex_count(wall):
		vertex = -1
	if edge >= 0 and not wall_edit.can_edit_edge(wall, edge):
		edge = -1


func editable(include_boundary := false) -> Array[Node2D]:
	var candidates: Array[Node2D] = []
	for item in items:
		if not is_instance_valid(item) or (not include_boundary and item is Boundary):
			continue
		if mirror_sync.transform_problem(item):
			return []
		if plugin.can_edit_canvas(item) and not mirror_sync.source_for(item):
			candidates.append(item)
	var roots: Array[Node2D] = []
	for item in candidates:
		if not candidates.any(
			func(other: Node2D): return other != item and other.is_ancestor_of(item)
		):
			roots.append(item)
	return roots


func set_element(point: int, segment: int) -> void:
	vertex = point
	edge = segment
