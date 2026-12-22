@tool
extends RefCounted

const Wall = preload("res://gameplay/playfield/walls/wall.gd")
const Boundary = preload("res://gameplay/playfield/boundary/playfield_boundary.gd")
const Flipper = preload("res://gameplay/playfield/flippers/flipper.gd")
const Outline = preload("res://gameplay/playfield/playfield_outline.gd")
const Mirrors = preload("res://addons/playfield_editor/mirrors.gd")
const Guides = preload("res://addons/playfield_editor/guides.gd")
const Editing = preload("res://addons/playfield_editor/editing.gd")
const MirrorSync = preload("res://addons/playfield_editor/mirror_sync.gd")

var plugin: EditorPlugin
var mirror_sync: MirrorSync
var editing: Editing
var selected: Node2D:
	get:
		return plugin.selection.selected
var vertex: int:
	get:
		return plugin.selection.vertex
var edge: int:
	get:
		return plugin.selection.edge


func point_in_field(wall: Wall) -> Vector2:
	return Mirrors.relative(plugin.field, wall, wall.transform) * wall.outline.points[vertex]


func set_vertex_component(wall: Wall, value: float, component: int) -> void:
	if (
		wall != selected
		or vertex < 0
		or mirror_sync.source_for(wall)
		or mirror_sync.transform_problem(wall)
	):
		return
	var desired := point_in_field(wall)
	desired[component] = value
	editing.commit_edit("Move Vertex", wall, vertex_edit(wall, {}, desired))


func shared_vertex(wall: Wall) -> bool:
	var half: Dictionary = mirror_sync.half_for(wall)
	return not half.is_empty() and _shared(half, vertex)


func set_radius(wall: Wall, value: float) -> void:
	if (
		wall != selected
		or vertex < 0
		or (value != 0 and not wall.outline.can_round(vertex, wall.closed))
	):
		return
	var data := editable_state(wall)
	var outline := source_outline(data)
	if is_equal_approx(value, outline.radii[vertex]):
		return
	outline.radii[vertex] = value
	editing.commit_edit("Change Corner Radius", wall, data)


func sagitta_limit(wall: Wall) -> float:
	var points := wall.outline.points
	return points[edge].distance_to(points[(edge + 1) % points.size()]) * 0.5


func set_sagitta(wall: Wall, value: float) -> void:
	if wall != selected or not can_edit_edge(wall, edge):
		return
	if wall.outline.kind(edge) == Outline.Kind.FLIPPER:
		return
	var limit := sagitta_limit(wall)
	if limit > 0.000001:
		editing.edit_segment("Change Sagitta", wall, arc_edit(wall, {}, value / limit))


func can_remove_vertex() -> bool:
	if selected is not Wall or vertex < 0 or not plugin.can_edit_canvas(selected):
		return false
	var wall := selected as Wall
	if wall is Boundary:
		if (
			wall.outline.kind(vertex) == Outline.Kind.FLIPPER
			or wall.outline.kind(vertex - 1) == Outline.Kind.FLIPPER
		):
			return false
		var sections := wall.outline.sections
		if wall.outline.points.size() <= 3 or sections[vertex - 1] != sections[vertex]:
			return false
	return vertex_count(wall) > (3 if wall.closed and mirror_sync.half_for(wall).is_empty() else 2)


func flipper_restriction(boundary: Boundary, index: int) -> String:
	var shape := boundary.outline
	var half: Dictionary = mirror_sync.half_for(boundary)
	if half and not Mirrors.seam(half, true, index, shape.points.size()).is_empty():
		return "内部ミラーの中央接続は対象外。先にミラーを解除する"
	if shape.bulges[index] != 0:
		return "先に「Straighten」を選ぶ"
	var length := shape.points[index].distance_to(shape.points[(index + 1) % shape.points.size()])
	var limits := Flipper.LENGTH_RANGE
	if length < limits.x or length > limits.y:
		return "区間の長さを %d〜%d px にする" % [limits.x, limits.y]
	return ""


func set_section(
	kind: int, coefficient: Variant = null, change_override := false, changes: Dictionary = {}
) -> void:
	var boundary := selected as Boundary
	if not boundary or not plugin.can_edit_canvas(boundary) or not can_edit_edge(boundary, edge):
		return
	# ドラッグ中に既定値へ戻したときも、元の省略設定を保つ。
	var start: Dictionary = (
		editing.preview_start(boundary) if editing.is_previewing(boundary) else {}
	)
	var state := editable_state(boundary, start)
	var source := source_outline(state)
	var half: Variant = state[Mirrors.HALF]
	var section: Dictionary = state.outline.sections[edge].duplicate(true)
	if change_override:
		if coefficient == null:
			section.erase("restitution")
		else:
			section.restitution = coefficient
	elif kind == Outline.Kind.FLIPPER:
		var reason := flipper_restriction(boundary, edge)
		if not reason.is_empty():
			EditorInterface.get_editor_toaster().push_toast(reason)
			return
		if section.kind != kind:
			section.flipper = Flipper.defaults(boundary.contour.clockwise)
		section.kind = kind
		if changes.has("root_at_end") and section.flipper.root_at_end != changes.root_at_end:
			section.flipper.direction = -section.flipper.direction
		for key: String in changes:
			if section.flipper.has(key) or changes[key] != Flipper.SHOT_DEFAULTS.get(key):
				section.flipper[key] = changes[key]
	else:
		section.erase("flipper")
		section.kind = kind
	if half and Mirrors.seam(half, true, edge, boundary.outline.points.size()) == &"begin":
		half.begin_section = section
	else:
		source.sections[edge] = section
	editing.edit_segment("Change Boundary Segment", boundary, state)


func remove_vertex() -> void:
	if not can_remove_vertex():
		if selected is Boundary:
			EditorInterface.get_editor_toaster().push_toast("隣の区間設定を揃え、3頂点以上を残す")
		return
	var wall := selected as Wall
	var data := editable_state(wall)
	var outline := source_outline(data)
	var half: Variant = data[Mirrors.HALF]
	if half:
		Mirrors.remove_shared(half, vertex)
	else:
		outline.remove_vertex(vertex, wall.closed)
	var next := mini(vertex, outline.points.size() - 1)
	if editing.commit_edit("Delete Vertex", wall, data):
		plugin.selection.set_element(next, edge)
		plugin.refresh()


func vertex_edit(wall: Wall, start: Dictionary, desired: Vector2) -> Dictionary:
	var data := editable_state(wall, start)
	var outline := source_outline(data)
	var transform := Mirrors.relative(plugin.field, wall, data.transform)
	var half: Variant = data[Mirrors.HALF]
	if half and _shared(half, vertex):
		desired.x = 0.0
	outline.points[vertex] = transform.affine_inverse() * desired
	return data


func arc_edit(wall: Wall, start: Dictionary, bulge: float) -> Dictionary:
	var data := editable_state(wall, start)
	var half: Variant = data[Mirrors.HALF]
	var full := (wall.outline if start.is_empty() else start.outline) as Outline
	var key := Mirrors.seam(half, wall.closed, edge, full.points.size()) if half else &""
	if key.is_empty():
		source_outline(data).bulges[edge] = clampf(bulge, -1.0, 1.0)
	else:
		half[key] = clampf(bulge, -1.0, 1.0)
	return data


func insert_vertex(screen: Vector2) -> bool:
	var wall := selected as Wall
	if not wall or not plugin.can_edit_canvas(wall) or mirror_sync.source_for(wall):
		return false
	var hit := insertion_at(wall, screen)
	if hit.is_empty():
		return false
	var full := wall.outline
	var data := editable_state(wall)
	var outline := source_outline(data)
	var half: Variant = data[Mirrors.HALF]
	var chosen: int = hit.edge
	var next_vertex: int
	if hit.seam.is_empty():
		outline.split(chosen, hit.parameter)
		next_vertex = chosen + 1
	else:
		var next := (chosen + 1) % full.points.size()
		Mirrors.split_seam(
			half,
			hit.seam,
			Outline.arc_point(full.points[chosen], full.points[next], full.bulges[chosen], 0.5)
		)
		next_vertex = 0 if hit.seam == &"begin" else outline.points.size() - 1
	if editing.commit_edit("Insert Vertex", wall, data):
		plugin.selection.set_element(next_vertex, -1)
		plugin.refresh()
	return true


func insertion_at(wall: Wall, screen: Vector2) -> Dictionary:
	var full := wall.outline
	var half: Dictionary = mirror_sync.half_for(wall)
	var view := Guides.projection(wall)
	var local := view.affine_inverse() * screen
	var trims := full.corner_trims(wall.closed)
	var best := 9.0 * EditorInterface.get_editor_scale()
	var hit: Dictionary
	for index in full.edge_count(wall.closed):
		if full.kind(index) == Outline.Kind.FLIPPER or not can_edit_edge(wall, index):
			continue
		var key := Mirrors.seam(half, wall.closed, index, full.points.size()) if half else &""
		var next := (index + 1) % full.points.size()
		var length := full.points[index].distance_to(full.points[next])
		var t := full.edge_parameter(index, local)
		if (
			length < 0.001
			or t <= (trims[index] + 0.001) / length
			or t >= 1.0 - (trims[next] + 0.001) / length
		):
			continue
		var point := Outline.arc_point(full.points[index], full.points[next], full.bulges[index], t)
		var distance := screen.distance_to(view * point)
		if distance < best:
			best = distance
			hit = {"edge": index, "parameter": t, "seam": key}
	return hit


func vertex_count(wall: Wall) -> int:
	var half: Dictionary = mirror_sync.half_for(wall)
	return wall.outline.points.size() if half.is_empty() else half.outline.points.size()


func can_edit_edge(wall: Wall, index: int) -> bool:
	if index < 0 or index >= wall.outline.edge_count(wall.closed):
		return false
	var points := wall.outline.points
	if points[index].is_equal_approx(points[(index + 1) % points.size()]):
		return false
	var half: Dictionary = mirror_sync.half_for(wall)
	return (
		half.is_empty()
		or index < half.outline.points.size() - 1
		or not Mirrors.seam(half, wall.closed, index, points.size()).is_empty()
	)


func editable_state(wall: Wall, original: Dictionary = {}) -> Dictionary:
	var state := Editing.snapshot(wall) if original.is_empty() else original.duplicate()
	if state[Mirrors.HALF] != null:
		var half: Dictionary = state[Mirrors.HALF].duplicate()
		half.outline = half.outline.copy()
		state[Mirrors.HALF] = half
	else:
		state.outline = state.outline.copy()
	return state


func source_outline(data: Dictionary) -> Outline:
	var half: Variant = data[Mirrors.HALF]
	return (half.outline if half else data.outline) as Outline


func _shared(half: Dictionary, index: int) -> bool:
	return (half.first and index == 0) or (half.last and index == half.outline.points.size() - 1)
