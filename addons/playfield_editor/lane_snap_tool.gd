@tool
extends RefCounted
## Boundary の open 辺から Lane の入口接続スナップ候補を求める。


## Playfield 配下の Boundary が持つ open 辺から最短距離の接続候補を返す。
func find_best_candidate(
	playfield: Playfield,
	lane: Lane,
	raw_field_position: Vector2,
	field_to_screen: Transform2D,
	max_screen_distance: float,
) -> Candidate:
	if playfield == null or lane == null:
		return null

	var field_inv := playfield.global_transform.affine_inverse()
	var screen_origin := field_to_screen * raw_field_position

	var best: Candidate = null
	var best_distance := max_screen_distance

	for child in playfield.get_children():
		if not (child is Boundary):
			continue
		var boundary := child as Boundary
		if not boundary.is_valid():
			continue

		var open_edges := _collect_boundary_open_edges(boundary)
		if open_edges.is_empty():
			continue

		var to_field := field_inv * boundary.global_transform
		for edge in open_edges:
			var start_field := to_field * edge.start
			var end_field := to_field * edge.end
			var edge_width := start_field.distance_to(end_field)
			if edge_width <= PlayfieldGeometry.EPSILON:
				continue

			var outward_normal := to_field.basis_xform(edge.outward_normal).normalized()
			if outward_normal.is_zero_approx():
				continue

			var snapped_pos := (start_field + end_field) * 0.5
			var dist := screen_origin.distance_to(field_to_screen * snapped_pos)
			if dist > best_distance:
				continue

			var snapped_rot := wrapf(outward_normal.angle() - PI * 0.5, -PI, PI)
			var half := edge_width * 0.5
			var local_poly := PackedVector2Array(
				[
					Vector2(-half, 0.0),
					Vector2(half, 0.0),
					Vector2(half, lane.length),
					Vector2(-half, lane.length),
				]
			)
			var preview_xform := Transform2D(snapped_rot, snapped_pos)
			var preview_polygon: PackedVector2Array = preview_xform * local_poly

			best_distance = dist
			best = (
				Candidate
				. new(
					snapped_pos,
					snapped_rot,
					edge_width,
					start_field,
					end_field,
					preview_polygon,
				)
			)

	return best


func _collect_boundary_open_edges(boundary: Boundary) -> Array[OpenEdge]:
	var edges: Array[OpenEdge] = []
	var count := boundary.vertices.size()
	if count < 3:
		return edges

	var points := PackedVector2Array()
	points.resize(count)
	for i in count:
		var vertex := boundary.vertices[i]
		if vertex == null:
			return edges
		points[i] = vertex.position

	var raw_clockwise := Geometry2D.is_polygon_clockwise(points)

	for i in count:
		var vertex := boundary.vertices[i]
		if not vertex.open:
			continue
		var next := (i + 1) % count
		var a := points[i]
		var b := points[next]
		if a.distance_to(b) <= PlayfieldGeometry.EPSILON:
			continue
		var ortho := (b - a).orthogonal().normalized()
		var outward_normal := ortho if raw_clockwise else -ortho
		edges.append(OpenEdge.new(a, b, outward_normal))

	return edges


class OpenEdge:
	var start: Vector2
	var end: Vector2
	var outward_normal: Vector2

	func _init(edge_start: Vector2, edge_end: Vector2, normal: Vector2) -> void:
		start = edge_start
		end = edge_end
		outward_normal = normal


class Candidate:
	var position: Vector2
	var rotation: float
	var width: float
	var edge_start: Vector2
	var edge_end: Vector2
	var preview_field_polygon: PackedVector2Array

	func _init(
		snapped_pos: Vector2,
		snapped_rot: float,
		snapped_width: float,
		start: Vector2,
		end: Vector2,
		preview_poly: PackedVector2Array,
	) -> void:
		position = snapped_pos
		rotation = snapped_rot
		width = snapped_width
		edge_start = start
		edge_end = end
		preview_field_polygon = preview_poly
