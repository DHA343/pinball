@tool
extends RefCounted
## Boundary と Block の公開プロパティと PlayfieldGeometry から直線辺を算出し、Flipper の壁接続スナップ候補を求める。

const EditorGeometry = preload("res://addons/playfield_editor/editor_geometry.gd")
const SnapCandidate = preload("res://addons/playfield_editor/element_snap_candidate.gd")


## Playfield 配下の Boundary・Block の直線辺から最短距離の接続候補を返す。
func find_best_candidate(
	playfield: Playfield,
	flipper: Flipper,
	raw_field_position: Vector2,
	field_to_screen: Transform2D,
	max_screen_distance: float,
) -> SnapCandidate:
	if playfield == null or flipper == null or flipper.config == null:
		return null

	var field_inv := playfield.global_transform.affine_inverse()
	var root_radius := flipper.config.root_diameter * 0.5
	var local_root_top := Vector2(0.0, -root_radius).rotated(flipper.rotation)
	var screen_pivot := field_to_screen * raw_field_position
	var screen_root_top := field_to_screen * (raw_field_position + local_root_top)

	var best: SnapCandidate = null
	var best_distance := max_screen_distance

	for child in playfield.get_children():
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
	for edge in EditorGeometry.collect_boundary_edges(boundary):
		if edge.is_open or not edge.is_straight:
			continue
		var edge_dir := edge.start.direction_to(edge.end)
		if (edge.trimmed_end - edge.trimmed_start).dot(edge_dir) <= PlayfieldGeometry.EPSILON:
			continue
		# Boundary は外壁のため外向き法線が壁の実体側になる。
		(
			edges
			. append(
				(
					StraightEdge
					. new(
						edge.trimmed_start,
						edge.trimmed_end,
						edge.outward_normal,
						edge.trim_start_zero,
						edge.trim_end_zero,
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

	var tess := PlayfieldGeometry.tessellate_uniform_polygon(working, block.corner_radius)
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
		var inward_normal := -(b - a).orthogonal().normalized()
		(
			edges
			. append(
				(
					StraightEdge
					. new(
						trimmed_start,
						trimmed_end,
						inward_normal,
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
) -> SnapCandidate:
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
	var extra_properties: Dictionary[StringName, Variant] = {&"mirrored": snapped_mirrored}

	return (
		SnapCandidate
		. new(
			snapped_position,
			snapped_rotation,
			"Snap Flipper Edge",
			extra_properties,
			preview_polygon,
			SnapCandidate.GuideKind.FLIPPER_EDGE,
			endpoint_field,
		)
	)


func _candidate_screen_distance(
	candidate: SnapCandidate,
	screen_pivot: Vector2,
	screen_root_top: Vector2,
	field_to_screen: Transform2D,
) -> float:
	var target_pivot_screen := field_to_screen * candidate.position
	var target_endpoint_screen := field_to_screen * candidate.guide_start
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
