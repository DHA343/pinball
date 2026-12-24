class_name PlayfieldGeometry
extends RefCounted
## Boundary と Block で共用する角丸クランプ・細分化・幾何検証ロジック。

const EPSILON: float = 0.001
const ARC_EPSILON: float = 0.0001
const ANGLE_EPSILON: float = 0.001
const CHORD_ERROR: float = 0.5
const MAX_ARC_STEP: float = TAU / 16.0
const MAX_ARC_SEGMENTS: int = 64
const MIN_AREA: float = 1.0


## 弦の両端と通過点から円弧の bulge（-1.0〜1.0）を算出する。
static func bulge_through_point(a: Vector2, b: Vector2, point: Vector2) -> float:
	var chord := b - a
	if chord.is_zero_approx():
		return 0.0
	return clampf(chord.cross(point - a) * 2.0 / chord.length_squared(), -1.0, 1.0)


## 弦の両端と bulge から円弧の中心座標を算出する。
static func arc_center(a: Vector2, b: Vector2, bulge: float) -> Vector2:
	var chord := b - a
	return a.lerp(b, 0.5) - chord.orthogonal() * ((bulge * bulge - 1.0) / (4.0 * bulge))


## 弦の両端と bulge で定義される円弧上の補間点（t: 0.0〜1.0）を返す。
static func arc_point(a: Vector2, b: Vector2, bulge: float, t: float) -> Vector2:
	if absf(bulge) < ARC_EPSILON or a.is_equal_approx(b) or t <= 0.0 or t >= 1.0:
		return a.lerp(b, clampf(t, 0.0, 1.0))
	var origin := arc_center(a, b, bulge)
	return origin + (a - origin).rotated(-4.0 * atan(bulge) * t)


## 円弧を比率 t で分割した部分円弧の bulge を返す。
static func split_bulge(bulge: float, t: float) -> float:
	return tan(atan(bulge) * t)


## ポリゴンの頂点巻き順を画面座標系の時計回りに正規化した複製を返す。
static func normalize_clockwise(polygon: PackedVector2Array) -> PackedVector2Array:
	var copy := polygon.duplicate()
	if copy.size() >= 3 and not Geometry2D.is_polygon_clockwise(copy):
		copy.reverse()
	return copy


## 頂点配列の外接矩形を返す。空の場合は面積ゼロの Rect2 を返す。
static func compute_bounds(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var bounds := Rect2(points[0], Vector2.ZERO)
	for i in range(1, points.size()):
		bounds = bounds.expand(points[i])
	return bounds


## 隣接頂点の角丸が可能であるか（折り返し・一直線でないか）を判定する。
static func has_valid_corner_angle(prev: Vector2, current: Vector2, next: Vector2) -> bool:
	var before := prev - current
	var after := next - current
	if before.length_squared() <= EPSILON * EPSILON or after.length_squared() <= EPSILON * EPSILON:
		return false
	var angle := absf(before.angle_to(after))
	return angle >= ANGLE_EPSILON and angle <= PI - ANGLE_EPSILON


## 閉じた頂点列に対して比例縮小クランプ付きの角丸と円弧細分化を適用する。
static func tessellate_closed(
	points: PackedVector2Array,
	radii: PackedFloat32Array,
	bulges: PackedFloat32Array,
	roundable: Array[bool],
) -> TessellationResult:
	var result := TessellationResult.new()
	var count := points.size()
	if count < 3:
		return result

	var requested := PackedFloat32Array()
	requested.resize(count)
	for i in count:
		if not roundable[i] or radii[i] <= 0.0:
			continue
		var prev := posmod(i - 1, count)
		var next := (i + 1) % count
		if not has_valid_corner_angle(points[prev], points[i], points[next]):
			continue
		var before := points[prev] - points[i]
		var after := points[next] - points[i]
		var tan_half := tan(absf(before.angle_to(after)) * 0.5)
		if tan_half > 0.0:
			requested[i] = radii[i] / tan_half

	var factors := PackedFloat32Array()
	factors.resize(count)
	factors.fill(1.0)
	for i in count:
		var next := (i + 1) % count
		var trim_sum := requested[i] + requested[next]
		var edge_length := points[i].distance_to(points[next])
		if trim_sum > edge_length and trim_sum > 0.0:
			result.clamped = true
			var factor := edge_length / trim_sum
			factors[i] = minf(factors[i], factor)
			factors[next] = minf(factors[next], factor)

	result.trims.resize(count)
	for i in count:
		result.trims[i] = requested[i] * factors[i]

	var loop := PackedVector2Array()
	var sources := PackedInt32Array()

	for i in count:
		var point := points[i]
		var prev := posmod(i - 1, count)
		var next := (i + 1) % count
		var trim := result.trims[i]
		var applied_fillet := false

		if trim > ARC_EPSILON:
			var before_dir := (points[prev] - point).normalized()
			var after_dir := (points[next] - point).normalized()
			var half := absf(before_dir.angle_to(after_dir)) * 0.5
			var applied_radius := trim * tan(half)
			if applied_radius > ARC_EPSILON and sin(half) > ARC_EPSILON:
				applied_fillet = true
				var origin := (
					point + (before_dir + after_dir).normalized() * (applied_radius / sin(half))
				)
				var start := point + before_dir * trim
				var end := point + after_dir * trim
				if i == 0:
					loop.append(start)
				else:
					_append_tagged_point(loop, sources, start, prev)
				var sweep := (start - origin).angle_to(end - origin)
				_append_tagged_arc(loop, sources, origin, start, end, sweep, i, true)

		if not applied_fillet:
			if i == 0:
				loop.append(point)
			else:
				_append_tagged_point(loop, sources, point, prev)

		var bulge := clampf(bulges[i], -1.0, 1.0)
		if absf(bulge) >= ARC_EPSILON and point.distance_to(points[next]) > EPSILON:
			var arc_origin := arc_center(point, points[next], bulge)
			var arc_sweep := -4.0 * atan(bulge)
			_append_tagged_arc(loop, sources, arc_origin, point, points[next], arc_sweep, i, false)

	if not loop.is_empty():
		if loop[-1].distance_to(loop[0]) <= EPSILON:
			loop[loop.size() - 1] = loop[0]
		else:
			loop.append(loop[0])
			sources.append(count - 1)

	if loop.size() >= 4:
		result.loop = loop
		result.polygon = loop.slice(0, loop.size() - 1)
		result.edge_sources = sources
	return result


## 閉じたループ（末尾と先頭が一致）のゼロ長線分・折り返し・自己交差・面積不足を検証し、エラー文言（正常時は空文字列）を返す。
static func validate_closed_loop(loop: PackedVector2Array) -> String:
	var count := loop.size() - 1
	if count < 3:
		return "Outline area is insufficient."

	var double_area := 0.0
	var bounds: Array[Rect2] = []
	var order: Array[int] = []
	var span := Vector2.ZERO
	var extent := Rect2(loop[0], Vector2.ZERO)

	for i in count:
		var a := loop[i]
		var b := loop[i + 1]
		if not a.is_finite() or not b.is_finite() or a.distance_to(b) <= EPSILON:
			return "Tessellated outline contains an invalid or zero-length segment."
		double_area += (a - loop[0]).cross(b - loop[0])
		var prev := loop[posmod(i - 1, count)]
		if a.direction_to(prev).dot(a.direction_to(b)) > 0.999999:
			return "Adjacent segments fold back onto each other."
		var seg_box := Rect2(a, b - a).abs()
		bounds.append(seg_box)
		order.append(i)
		span += seg_box.size
		extent = extent.expand(a)

	var axis := 0 if span.x * extent.size.y <= span.y * extent.size.x else 1
	order.sort_custom(
		func(i: int, j: int) -> bool: return bounds[i].position[axis] < bounds[j].position[axis]
	)

	for k in count:
		var i := order[k]
		var box := bounds[i].grow(EPSILON)
		var right := box.end[axis]
		for n in range(k + 1, count):
			var j := order[n]
			if bounds[j].position[axis] > right:
				break
			if absi(i - j) == 1 or absi(i - j) == count - 1 or not box.intersects(bounds[j], true):
				continue
			var closest := Geometry2D.get_closest_points_between_segments(
				loop[i], loop[i + 1], loop[j], loop[j + 1]
			)
			if closest[0].distance_to(closest[1]) <= EPSILON:
				return "Outline has self-intersecting or touching segments."

	if not is_finite(double_area) or absf(double_area) * 0.5 < MIN_AREA:
		return "Outline area is insufficient."
	return ""


static func _append_tagged_point(
	loop: PackedVector2Array,
	sources: PackedInt32Array,
	point: Vector2,
	edge_index: int,
) -> void:
	if loop.is_empty():
		loop.append(point)
		return
	if loop[-1].distance_to(point) > EPSILON:
		loop.append(point)
		sources.append(edge_index)


static func _arc_subdivision_count(radius: float, sweep: float) -> int:
	var step := MAX_ARC_STEP
	if radius > CHORD_ERROR:
		step = minf(step, 2.0 * acos(clampf(1.0 - CHORD_ERROR / radius, -1.0, 1.0)))
	return clampi(ceili(absf(sweep) / maxf(step, 0.0001)), 1, MAX_ARC_SEGMENTS)


static func _append_tagged_arc(
	loop: PackedVector2Array,
	sources: PackedInt32Array,
	origin: Vector2,
	start: Vector2,
	end: Vector2,
	sweep: float,
	edge_index: int,
	include_end: bool,
) -> void:
	var segments := _arc_subdivision_count(origin.distance_to(start), sweep)
	for s in range(1, segments):
		var intermediate := origin + (start - origin).rotated(sweep * float(s) / float(segments))
		_append_tagged_point(loop, sources, intermediate, edge_index)
	if include_end:
		_append_tagged_point(loop, sources, end, edge_index)


class StraightEdge:
	var start: Vector2
	var end: Vector2
	var solid_normal: Vector2
	var edge_index: int
	var can_snap_start: bool
	var can_snap_end: bool

	func _init(
		edge_start: Vector2,
		edge_end: Vector2,
		normal: Vector2,
		index: int,
		snap_start: bool = true,
		snap_end: bool = true,
	) -> void:
		start = edge_start
		end = edge_end
		solid_normal = normal
		edge_index = index
		can_snap_start = snap_start
		can_snap_end = snap_end


class TessellationResult:
	var loop: PackedVector2Array
	var polygon: PackedVector2Array
	var edge_sources: PackedInt32Array
	var trims: PackedFloat32Array
	var clamped: bool = false
