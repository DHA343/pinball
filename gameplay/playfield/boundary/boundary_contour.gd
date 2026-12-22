@tool
extends RefCounted

const Outline = preload("res://gameplay/playfield/playfield_outline.gd")
const Flipper = preload("res://gameplay/playfield/flippers/flipper.gd")
const EPSILON := 0.001

var line: PackedVector2Array
var sources: PackedInt32Array
var error: String
var readable: bool
var clockwise: bool
var _geometry: Array


func _init(shape: Outline, previous: RefCounted = null) -> void:
	error = data_error(shape)
	if not error.is_empty():
		return
	readable = true
	if previous and previous.error.is_empty() and previous.matches_geometry(shape):
		_geometry = previous._geometry
		line = previous.line
		sources = previous.sources
		clockwise = previous.clockwise
		return
	# Resource の辞書全体を複製せず、細分化に使う配列だけを退避する。
	var kinds := PackedByteArray()
	for section in shape.sections:
		kinds.append(section.kind)
	_geometry = [shape.points.duplicate(), shape.radii.duplicate(), shape.bulges.duplicate(), kinds]
	for i in shape.points.size():
		if shape.points[i].distance_to(shape.points[i - 1]) <= EPSILON:
			error = "長さがゼロの区間がある"
			line = shape.points.duplicate()
			line.append(line[0])
			return
	line = shape.tessellate(true, sources)
	error = _polygon_error()


func matches_geometry(shape: Outline) -> bool:
	if (
		not _geometry
		or _geometry[0] != shape.points
		or _geometry[1] != shape.radii
		or _geometry[2] != shape.bulges
	):
		return false
	for i in shape.sections.size():
		if _geometry[3][i] != shape.sections[i].kind:
			return false
	return true


static func data_error(shape: Outline, minimum := 3) -> String:
	if not shape or shape.points.size() < minimum:
		return "外周には3頂点以上が必要"
	var size := shape.points.size()
	if shape.radii.size() != size or shape.bulges.size() != size or shape.sections.size() != size:
		return "頂点数と丸め・円弧・区間設定の数が一致しない"
	for i in size:
		if not shape.points[i].is_finite() or not is_finite(shape.radii[i]) or shape.radii[i] < 0:
			return "頂点座標または丸め半径が不正"
		if not is_finite(shape.bulges[i]) or absf(shape.bulges[i]) > 1.0:
			return "円弧の膨らみが不正"
		var section := shape.sections[i]
		if typeof(section.get("kind")) != TYPE_INT or section.kind not in Outline.Kind.values():
			return "区間の種類が不正"
		var value: Variant = section.get("restitution", 0.0)
		if (
			typeof(value) not in [TYPE_FLOAT, TYPE_INT]
			or not is_finite(value)
			or value < 0
			or value > 1
		):
			return "区間の反発係数が不正"
		if section.kind == Outline.Kind.FLIPPER:
			if shape.bulges[i] != 0:
				return "Flipper は直線のみ。先に「Straighten」を選ぶ"
			if not Flipper.valid_settings(section.get("flipper")):
				return "フリッパーの形状・動作設定が不正"
			if minimum == 3:
				var length := shape.points[i].distance_to(shape.points[(i + 1) % size])
				if length < Flipper.LENGTH_RANGE.x or length > Flipper.LENGTH_RANGE.y:
					return (
						"Flipper の長さは %d〜%d px" % [Flipper.LENGTH_RANGE.x, Flipper.LENGTH_RANGE.y]
					)
	return ""


func _polygon_error() -> String:
	var count := line.size() - 1
	if count < 3:
		return "外周の面積が不足"
	var area := 0.0
	var bounds: Array[Rect2] = []
	var order: Array[int] = []
	var span := Vector2.ZERO
	var extent := Rect2(line[0], Vector2.ZERO)
	for i in count:
		var a := line[i]
		var b := line[i + 1]
		if not a.is_finite() or not b.is_finite() or a.distance_to(b) <= EPSILON:
			return "細分化後の線分が不正"
		area += (a - line[0]).cross(b - line[0])
		var prev := line[posmod(i - 1, count)]
		if a.direction_to(prev).dot(a.direction_to(b)) > 0.999999:
			return "隣接する線分が折り返している"
		bounds.append(Rect2(a, b - a).abs())
		order.append(i)
		span += bounds[i].size
		extent = extent.expand(a)
	clockwise = area > 0.0
	# 全体幅に対して線分の投影が短い軸を選ぶ。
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
			var a := line[i]
			var b := line[i + 1]
			var c := line[j]
			var d := line[j + 1]
			var closest := Geometry2D.get_closest_points_between_segments(a, b, c, d)
			if closest[0].distance_to(closest[1]) <= EPSILON:
				return "外周が自己交差・接触・重複している"
	if not is_finite(area) or absf(area) < EPSILON:
		return "外周の面積が不足"
	return ""
