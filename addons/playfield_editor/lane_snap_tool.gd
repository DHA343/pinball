@tool
extends RefCounted
## Boundary の open 辺から Lane の入口接続スナップ候補を求める。

const EditorGeometry = preload("res://addons/playfield_editor/editor_geometry.gd")
const SnapCandidate = preload("res://addons/playfield_editor/element_snap_candidate.gd")


## Playfield 配下の Boundary が持つ open 辺から最短距離の接続候補を返す。
func find_best_candidate(
	playfield: Playfield,
	lane: Lane,
	raw_field_position: Vector2,
	field_to_screen: Transform2D,
	max_screen_distance: float,
) -> SnapCandidate:
	if playfield == null or lane == null:
		return null

	var field_inv := playfield.global_transform.affine_inverse()
	var screen_origin := field_to_screen * raw_field_position

	var best: SnapCandidate = null
	var best_distance := max_screen_distance

	for child in playfield.get_children():
		if not (child is Boundary):
			continue
		var boundary := child as Boundary
		if not boundary.is_valid():
			continue

		var to_field := field_inv * boundary.global_transform
		for edge in EditorGeometry.collect_boundary_edges(boundary):
			if not edge.is_open:
				continue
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
			var extra_properties: Dictionary[StringName, Variant] = {&"width": edge_width}

			best_distance = dist
			best = (
				SnapCandidate
				. new(
					snapped_pos,
					snapped_rot,
					"Snap Lane Edge",
					extra_properties,
					preview_polygon,
					SnapCandidate.GuideKind.LANE_OPEN_EDGE,
					start_field,
					end_field,
				)
			)

	return best
