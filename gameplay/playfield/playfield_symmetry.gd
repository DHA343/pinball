@tool
extends RefCounted

const Outline = preload("res://gameplay/playfield/playfield_outline.gd")
const Flipper = preload("res://gameplay/playfield/flippers/flipper.gd")
const Contour = preload("res://gameplay/playfield/boundary/boundary_contour.gd")
const HALF := &"_playfield_half"
const AXIS_EPSILON := 0.001


static func _reflected(section: Dictionary) -> Dictionary:
	var result := section.duplicate(true)
	if result.kind == Outline.Kind.FLIPPER:
		result.flipper.root_at_end = not result.flipper.root_at_end
		result.flipper.direction = -result.flipper.direction
		result.flipper.input_side = Flipper.opposite_input(result.flipper.input_side)
	return result


static func new_half(shape: Outline, closed: bool, local: Transform2D) -> Dictionary:
	if shape.points.size() < 2:
		return {}
	# 閉じ辺は中央接続に置き換わるため、既存のフリッパーを暗黙に消さない。
	if closed and shape.kind(-1) == Outline.Kind.FLIPPER:
		return {}
	var first_on_axis := absf((local * shape.points[0]).x) <= AXIS_EPSILON
	var last_on_axis := absf((local * shape.points[-1]).x) <= AXIS_EPSILON
	if not closed and first_on_axis and not last_on_axis:
		shape = _reverse_open_half(shape)
		last_on_axis = true
	var data := {
		"outline": shape.copy(),
		"first": closed and first_on_axis,
		"last": last_on_axis,
		"begin": 0.0,
		"end": 0.0,
	}
	if not shape.sections.is_empty():
		data.begin_section = shape.sections[-1].duplicate()
	return data if valid_half(data, closed, local) else {}


static func compose(data: Dictionary, closed: bool, local: Transform2D) -> Outline:
	var half := data.outline as Outline
	var result := half.copy() as Outline
	var inverse := local.affine_inverse()
	var flip := inverse * Transform2D.FLIP_X * local
	var count := half.points.size()
	var first := closed and bool(data.first)
	var last := bool(data.last)
	if first:
		result.points[0] = on_axis(half.points[0], local)
	if last:
		result.points[count - 1] = on_axis(half.points[count - 1], local)
		result.bulges[count - 1] = half.bulges[count - 2]
		if not half.sections.is_empty():
			result.sections[-1] = _reflected(half.sections[-2])
	else:
		result.bulges[count - 1] = data.end

	var start_index := count - (2 if last else 1)
	for index in range(start_index, 0 if first else -1, -1):
		# 鏡映と頂点列の逆順の両方で符号が変わるため、片側の膨らみをそのまま使う。
		var bulge: float = half.bulges[index - 1] if index > 0 else (data.begin if closed else 0.0)
		var section: Dictionary = data.get("begin_section", {"kind": Outline.Kind.WALL})
		if index > 0 and not half.sections.is_empty():
			section = _reflected(half.sections[index - 1])
		result.append(flip * half.points[index], half.radii[index], bulge, section)
	return result


static func half_side(data: Dictionary, local: Transform2D) -> float:
	return signf((local * data.outline.points[int(data.first)]).x)


static func valid_half(
	data: Dictionary, closed: bool, local: Transform2D, expected_side := 0.0
) -> bool:
	if absf(local.determinant()) < 0.000001 or (data.first and not closed):
		return false
	var half := data.outline as Outline
	var count := half.points.size()
	var first := int(data.first)
	var last := count - int(data.last)
	if count < 2 or last <= first or 2 * count - first - int(data.last) < (3 if closed else 2):
		return false
	if half.bulges.size() != count or half.radii.size() != count:
		return false
	if absf(data.begin) > 1.0 or absf(data.end) > 1.0:
		return false
	if not half.sections.is_empty():
		if not data.last and half.kind(-1) == Outline.Kind.FLIPPER:
			return false
		if not data.first and data.begin_section.kind == Outline.Kind.FLIPPER:
			return false
	var side := half_side(data, local)
	if expected_side != 0.0 and side != expected_side:
		return false
	for index in range(first, last):
		if side * ((local * half.points[index]).x) <= AXIS_EPSILON:
			return false
	var has_arc := not is_zero_approx(data.begin) or not is_zero_approx(data.end)
	for index in count - 1:
		var a := on_axis(half.points[index], local) if index < first else half.points[index]
		var b := (
			on_axis(half.points[index + 1], local) if index + 1 >= last else half.points[index + 1]
		)
		var bulge := half.bulges[index]
		if a.distance_squared_to(b) < 0.000001 or absf(bulge) > 1.0:
			return false
		if absf(bulge) >= Outline.ARC_EPSILON:
			has_arc = true
			if _arc_touches_axis(a, b, bulge, local, side):
				return false
	# 斜めのせん断で鏡映が円を保てない場合、円弧の対称性を維持できない。
	if has_arc:
		var flip := local.affine_inverse() * Transform2D.FLIP_X * local
		return (
			is_equal_approx(flip.x.length_squared(), 1.0)
			and is_equal_approx(flip.y.length_squared(), 1.0)
			and is_zero_approx(flip.x.dot(flip.y))
		)
	return true


static func _arc_touches_axis(
	a: Vector2, b: Vector2, bulge: float, local: Transform2D, side: float
) -> bool:
	var center := Outline.center(a, b, bulge)
	var sweep := -4.0 * atan(bulge)
	var start := (a - center).angle()
	# 盤面Xが最小になる円上の方向。もう一方の極値は軸に最も遠い。
	var normal := Vector2(local.x.x, local.y.x) * -side
	var travel := fposmod((normal.angle() - start) * signf(sweep), TAU)
	if travel <= 0.000001 or travel >= absf(sweep) - 0.000001:
		return false
	var point := center + normal.normalized() * center.distance_to(a)
	return side * ((local * point).x) <= AXIS_EPSILON


static func on_axis(point: Vector2, local: Transform2D) -> Vector2:
	var field_point := local * point
	field_point.x = 0.0
	return local.affine_inverse() * field_point


static func seam(data: Dictionary, closed: bool, edge: int, size: int) -> StringName:
	var half := data.outline as Outline
	if not data.last and edge == half.points.size() - 1:
		return &"end"
	if closed and not data.first and edge == size - 1:
		return &"begin"
	return &""


static func split_seam(data: Dictionary, edge: StringName, midpoint: Vector2) -> void:
	var half := data.outline as Outline
	var bulge := Outline.split_bulge(data[edge], 0.5)
	if edge == &"end":
		data.last = true
		half.bulges[half.points.size() - 1] = bulge
		half.append(midpoint, 0, 0, half.sections[-1] if not half.sections.is_empty() else {})
	else:
		data.first = true
		half.extend(midpoint, true)
		half.bulges[0] = bulge
		if not half.sections.is_empty():
			half.sections[0] = data.get("begin_section", {"kind": Outline.Kind.WALL}).duplicate()


static func remove_shared(data: Dictionary, index: int) -> void:
	var half := data.outline as Outline
	if index == 0 and data.first:
		if not half.sections.is_empty():
			data.begin_section = half.sections[0].duplicate()
		data.first = false
		data.begin = _join_seam(half.bulges[0])
	elif index == half.points.size() - 1 and data.last:
		data.last = false
		data.end = _join_seam(half.bulges[index - 1])
	half.remove_vertex(index, false)


static func _join_seam(bulge: float) -> float:
	return tan(clampf(2.0 * atan(bulge), -PI * 0.25, PI * 0.25))


static func half_outline(half: Variant) -> Outline:
	if half is Dictionary and half.get("outline") is Outline:
		return half.get("outline") as Outline
	return null


static func valid_boundary_mirror(half: Variant, outline: Outline) -> bool:
	if not half is Dictionary or not outline:
		return false
	var source := half_outline(half)
	if not source or not half.has_all(["begin", "end", "first", "last"]):
		return false
	if (
		not half.first is bool
		or not half.last is bool
		or not Contour.data_error(source, 2).is_empty()
	):
		return false
	if half.has("begin_section") and not half.begin_section is Dictionary:
		return false
	if (
		not half.first
		and (
			not half.get("begin_section") is Dictionary or not half.begin_section.get("kind") is int
		)
	):
		return false
	for key in ["begin", "end"]:
		var bulge: Variant = half[key]
		if typeof(bulge) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(bulge):
			return false
	if (
		(half.first and absf(source.points[0].x) > AXIS_EPSILON)
		or (half.last and absf(source.points[-1].x) > AXIS_EPSILON)
	):
		return false
	if not valid_half(half, true, Transform2D.IDENTITY):
		return false
	return _matches_outline(compose(half, true, Transform2D.IDENTITY), outline)


static func _matches_outline(expected: Outline, actual: Outline) -> bool:
	var n := expected.points.size()
	if (
		actual.points.size() != n
		or actual.radii.size() != n
		or actual.bulges.size() != n
		or actual.sections.size() != n
	):
		return false
	for i in n:
		if (
			expected.points[i].distance_to(actual.points[i]) > Contour.EPSILON
			or not is_equal_approx(expected.radii[i], actual.radii[i])
			or not is_equal_approx(expected.bulges[i], actual.bulges[i])
			or not _same_settings(expected.sections[i], actual.sections[i])
		):
			return false
	return true


static func _same_settings(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for key in a:
		if not b.has(key):
			return false
		if a[key] is float and b[key] is float:
			if not is_equal_approx(a[key], b[key]):
				return false
		elif a[key] is Dictionary and b[key] is Dictionary and key == "flipper":
			if not _same_settings(a[key], b[key]):
				return false
		elif a[key] != b[key]:
			return false
	return true


static func _reverse_open_half(shape: Outline) -> Outline:
	var result := shape.copy() as Outline
	result.points.reverse()
	result.radii.reverse()
	for i in range(result.points.size() - 1):
		result.bulges[i] = -shape.bulges[shape.points.size() - 2 - i]
	result.bulges[result.points.size() - 1] = 0.0
	return result
