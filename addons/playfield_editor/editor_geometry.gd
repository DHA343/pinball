@tool
extends RefCounted
## PlayfieldEditor 専用の円弧・bulge・Boundary 辺抽出の補助計算。


## 弦の両端と通過点から円弧の bulge（-1.0〜1.0）を算出する。
static func bulge_through_point(a: Vector2, b: Vector2, point: Vector2) -> float:
	var chord := b - a
	if chord.is_zero_approx():
		return 0.0
	return clampf(chord.cross(point - a) * 2.0 / chord.length_squared(), -1.0, 1.0)


## 弦の両端と bulge で定義される円弧上の補間点（t: 0.0〜1.0）を返す。
static func arc_point(a: Vector2, b: Vector2, bulge: float, t: float) -> Vector2:
	if absf(bulge) < PlayfieldGeometry.ARC_EPSILON or a.is_equal_approx(b) or t <= 0.0 or t >= 1.0:
		return a.lerp(b, clampf(t, 0.0, 1.0))
	var origin := PlayfieldGeometry.arc_center(a, b, bulge)
	return origin + (a - origin).rotated(-4.0 * atan(bulge) * t)


## 円弧（直線の場合は2端点）を等分割した点列を返す。
static func sample_arc(a: Vector2, b: Vector2, bulge: float, steps: int = 20) -> PackedVector2Array:
	var segment_count := steps if absf(bulge) >= PlayfieldGeometry.ARC_EPSILON else 1
	var points := PackedVector2Array()
	points.resize(segment_count + 1)
	for s in range(segment_count + 1):
		points[s] = arc_point(a, b, bulge, float(s) / float(segment_count))
	return points


## 円弧を比率 t で分割した部分円弧の bulge を返す。
static func split_bulge(bulge: float, t: float) -> float:
	return tan(atan(bulge) * t)


## Boundary の全辺について、細分化後ポリゴンの巻き順に基づく外向き法線とトリム済み端点を抽出する。
static func collect_boundary_edges(boundary: Boundary) -> Array[BoundaryEdge]:
	var edges: Array[BoundaryEdge] = []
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
		var next := (i + 1) % count
		var a := points[i]
		var b := points[next]
		if a.distance_to(b) <= PlayfieldGeometry.EPSILON:
			continue
		var edge_dir := a.direction_to(b)
		var ortho := (b - a).orthogonal().normalized()
		var outward_normal := ortho if raw_clockwise else -ortho
		var trimmed_start := a + edge_dir * tess.trims[i]
		var trimmed_end := b - edge_dir * tess.trims[next]
		(
			edges
			. append(
				(
					BoundaryEdge
					. new(
						a,
						b,
						trimmed_start,
						trimmed_end,
						outward_normal,
						vertex.open,
						absf(vertex.bulge) < PlayfieldGeometry.ARC_EPSILON,
						is_zero_approx(tess.trims[i]),
						is_zero_approx(tess.trims[next]),
					)
				)
			)
		)

	return edges


class BoundaryEdge:
	var start: Vector2
	var end: Vector2
	var trimmed_start: Vector2
	var trimmed_end: Vector2
	var outward_normal: Vector2
	var is_open: bool
	var is_straight: bool
	var trim_start_zero: bool
	var trim_end_zero: bool

	func _init(
		raw_start: Vector2,
		raw_end: Vector2,
		cut_start: Vector2,
		cut_end: Vector2,
		normal: Vector2,
		open_flag: bool,
		straight_flag: bool,
		start_untrimmed: bool,
		end_untrimmed: bool,
	) -> void:
		start = raw_start
		end = raw_end
		trimmed_start = cut_start
		trimmed_end = cut_end
		outward_normal = normal
		is_open = open_flag
		is_straight = straight_flag
		trim_start_zero = start_untrimmed
		trim_end_zero = end_untrimmed
