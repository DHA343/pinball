@tool
extends RefCounted
## Boundary と Block の公開プロパティと PlayfieldGeometry から直線辺を算出し、Flipper の壁接続スナップ候補を求める。


## Playfield 配下の Boundary・Block の直線辺から最短距離の接続候補を返す。
func find_best_candidate(
	playfield: Playfield,
	flipper: Flipper,
	raw_field_position: Vector2,
	field_to_screen: Transform2D,
	max_screen_distance: float,
) -> Candidate:
	if playfield == null or flipper == null or flipper.config == null:
		return null

	var field_inv := playfield.global_transform.affine_inverse()
	var root_radius := flipper.config.root_diameter * 0.5
	var local_root_top := Vector2(0.0, -root_radius).rotated(flipper.rotation)
	var screen_pivot := field_to_screen * raw_field_position
	var screen_root_top := field_to_screen * (raw_field_position + local_root_top)

	var best: Candidate = null
	var best_distance := max_screen_distance

	for child in playfield.get_children():
		if child == flipper:
			continue
		var straight_edges: Array[StraightEdge] = []
		var source_node: Node2D = null

		if child is Boundary:
			var boundary := child as Boundary
			if boundary.is_valid():
				source_node = boundary
				straight_edges = _collect_boundary_straight_edges(boundary)
		elif child is Block:
			var block := child as Block
			if block.is_valid():
				source_node = block
				straight_edges = _collect_block_straight_edges(block)

		if source_node == null or straight_edges.is_empty():
			continue

		var to_field := field_inv * source_node.global_transform
		for edge in straight_edges:
			var start_field := to_field * edge.start
			var end_field := to_field * edge.end
			var solid_normal := to_field.basis_xform(edge.solid_normal).normalized()
			if start_field.distance_to(end_field) <= PlayfieldGeometry.EPSILON:
				continue

			if edge.can_snap_start:
				var extend_from_start := (start_field - end_field).normalized()
				var candidate_a := _make_candidate(
					flipper,
					start_field,
					extend_from_start,
					solid_normal,
					root_radius,
				)
				var dist_a := _candidate_screen_distance(
					candidate_a,
					screen_pivot,
					screen_root_top,
					field_to_screen,
				)
				if dist_a <= best_distance:
					best_distance = dist_a
					best = candidate_a

			if edge.can_snap_end:
				var extend_from_end := (end_field - start_field).normalized()
				var candidate_b := _make_candidate(
					flipper,
					end_field,
					extend_from_end,
					solid_normal,
					root_radius,
				)
				var dist_b := _candidate_screen_distance(
					candidate_b,
					screen_pivot,
					screen_root_top,
					field_to_screen,
				)
				if dist_b <= best_distance:
					best_distance = dist_b
					best = candidate_b

	return best


func _collect_boundary_straight_edges(boundary: Boundary) -> Array[StraightEdge]:
	var edges: Array[StraightEdge] = []
	var count := boundary.vertices.size()
	if count < 3:
		return edges

	var points := PackedVector2Array()
	var radii := PackedFloat32Array()
	var bulges := PackedFloat32Array()
	var roundable: Array[bool] = []
	points.resize(count)
	radii.resize(count)
	bulges.resize(count)
	roundable.resize(count)

	for i in count:
		var vertex := boundary.vertices[i]
		if vertex == null:
			return edges
		points[i] = vertex.position
		radii[i] = vertex.corner_radius
		bulges[i] = vertex.bulge
		roundable[i] = boundary.can_round_vertex(i)

	var tess := PlayfieldGeometry.tessellate_closed(points, radii, bulges, roundable)
	if tess.polygon.size() < 3:
		return edges
	var raw_clockwise := Geometry2D.is_polygon_clockwise(tess.polygon)

	for i in count:
		var vertex := boundary.vertices[i]
		if vertex.open or absf(vertex.bulge) >= PlayfieldGeometry.ARC_EPSILON:
			continue
		var next := (i + 1) % count
		var a := points[i]
		var b := points[next]
		var edge_dir := a.direction_to(b)
		var trimmed_start := a + edge_dir * tess.trims[i]
		var trimmed_end := b - edge_dir * tess.trims[next]
		if (trimmed_end - trimmed_start).dot(edge_dir) <= PlayfieldGeometry.EPSILON:
			continue
		var ortho := (b - a).orthogonal().normalized()
		var solid_normal := ortho if raw_clockwise else -ortho
		(
			edges
			. append(
				(
					StraightEdge
					. new(
						trimmed_start,
						trimmed_end,
						solid_normal,
						is_zero_approx(tess.trims[i]),
						is_zero_approx(tess.trims[next]),
					)
				)
			)
		)

	return edges


func _collect_block_straight_edges(block: Block) -> Array[StraightEdge]:
	var edges: Array[StraightEdge] = []
	var count := block.vertices.size()
	if count < 3:
		return edges

	var working := PackedVector2Array()
	working.resize(count)
	for i in count:
		var point := block.vertices[i]
		working[i] = Vector2(-point.x, point.y) if block.mirrored else point
	working = PlayfieldGeometry.normalize_clockwise(working)

	var radii := PackedFloat32Array()
	radii.resize(count)
	radii.fill(block.corner_radius)

	var bulges := PackedFloat32Array()
	bulges.resize(count)
	bulges.fill(0.0)

	var roundable: Array[bool] = []
	roundable.resize(count)
	for i in count:
		var prev := posmod(i - 1, count)
		var next := (i + 1) % count
		roundable[i] = (
			block.corner_radius > 0.0
			and PlayfieldGeometry.has_valid_corner_angle(working[prev], working[i], working[next])
		)

	var tess := PlayfieldGeometry.tessellate_closed(working, radii, bulges, roundable)
	if tess.polygon.size() < 3:
		return edges

	for i in count:
		var next := (i + 1) % count
		var a := working[i]
		var b := working[next]
		var edge_dir := a.direction_to(b)
		var trimmed_start := a + edge_dir * tess.trims[i]
		var trimmed_end := b - edge_dir * tess.trims[next]
		if (trimmed_end - trimmed_start).dot(edge_dir) <= PlayfieldGeometry.EPSILON:
			continue
		# 時計回りポリゴンでは -(b - a).orthogonal() が Block 内部（実体側）を向く。
		var solid_normal := -(b - a).orthogonal().normalized()
		(
			edges
			. append(
				(
					StraightEdge
					. new(
						trimmed_start,
						trimmed_end,
						solid_normal,
						is_zero_approx(tess.trims[i]),
						is_zero_approx(tess.trims[next]),
					)
				)
			)
		)

	return edges


func _make_candidate(
	flipper: Flipper,
	endpoint_field: Vector2,
	extend_dir: Vector2,
	solid_normal: Vector2,
	root_radius: float,
) -> Candidate:
	var hit_normal := -solid_normal
	var snapped_rotation := wrapf(hit_normal.angle() + PI * 0.5, -PI, PI)
	var snapped_position := endpoint_field + solid_normal * root_radius
	var snapped_mirrored := extend_dir.dot(Vector2.RIGHT.rotated(snapped_rotation)) < 0.0

	var hull := flipper.get_hull_polygon()
	if snapped_mirrored != flipper.mirrored:
		for index in hull.size():
			hull[index] = Vector2(-hull[index].x, hull[index].y)
		hull = PlayfieldGeometry.normalize_clockwise(hull)

	var preview_xform := Transform2D(snapped_rotation, snapped_position)
	var preview_polygon: PackedVector2Array = preview_xform * hull

	return (
		Candidate
		. new(
			snapped_position,
			snapped_rotation,
			snapped_mirrored,
			endpoint_field,
			preview_polygon,
		)
	)


func _candidate_screen_distance(
	candidate: Candidate,
	screen_pivot: Vector2,
	screen_root_top: Vector2,
	field_to_screen: Transform2D,
) -> float:
	var target_pivot_screen := field_to_screen * candidate.position
	var target_endpoint_screen := field_to_screen * candidate.connection_point
	return minf(
		screen_pivot.distance_to(target_pivot_screen),
		screen_root_top.distance_to(target_endpoint_screen),
	)


class StraightEdge:
	var start: Vector2
	var end: Vector2
	var solid_normal: Vector2
	var can_snap_start: bool
	var can_snap_end: bool

	func _init(
		edge_start: Vector2,
		edge_end: Vector2,
		normal: Vector2,
		snap_start: bool,
		snap_end: bool,
	) -> void:
		start = edge_start
		end = edge_end
		solid_normal = normal
		can_snap_start = snap_start
		can_snap_end = snap_end


class Candidate:
	var position: Vector2
	var rotation: float
	var mirrored: bool
	var connection_point: Vector2
	var preview_field_polygon: PackedVector2Array

	func _init(
		snapped_pos: Vector2,
		snapped_rot: float,
		snapped_mirror: bool,
		endpoint: Vector2,
		preview_poly: PackedVector2Array,
	) -> void:
		position = snapped_pos
		rotation = snapped_rot
		mirrored = snapped_mirror
		connection_point = endpoint
		preview_field_polygon = preview_poly
