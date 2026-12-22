extends RefCounted

var _bounds: Rect2
var _passage: Dictionary
var _geometry: Array = []


func refresh(field: Playfield, area: PackedVector2Array, passage: Dictionary) -> void:
	var geometry: Array = [area, passage]
	var items := field.get_flippers()
	for item in items:
		geometry.append_array(
			[item.global_transform, item.polygon, item.pivot(), item.travel, item.direction]
		)
	if geometry == _geometry:
		return
	_geometry = geometry
	_passage = passage
	if area.is_empty():
		_bounds = Rect2()
		return
	_bounds = Rect2(area[0], Vector2.ZERO)
	for point in area:
		_bounds = _bounds.expand(point)
	for item in items:
		_bounds = _bounds.merge(item.motion_bounds())
	_bounds = _bounds.grow(120.0)


func crosses_passage(start: Vector2, end: Vector2) -> bool:
	if _passage.is_empty():
		return false
	var a: Vector2 = _passage.a
	var b: Vector2 = _passage.b
	var normal: Vector2 = _passage.normal
	var before := (start - a).dot(normal)
	var after := (end - a).dot(normal)
	if before > 0.0 or after <= 0.0:
		return false
	var point := start.lerp(end, -before / (after - before))
	var along := (point - a).dot(b - a)
	return along >= 0.0 and along <= a.distance_squared_to(b)


func out_of_bounds(center: Vector2) -> bool:
	return _bounds.has_area() and center != center.clamp(_bounds.position, _bounds.end)
