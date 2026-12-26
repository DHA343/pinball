class_name CircleSweep
extends RefCounted

var _contacts: Dictionary[int, bool] = {}


## 静止円と Hurtbox 群の重なりをステートレスに判定する。
static func overlap(
	center: Vector2,
	radius: float,
	hurtboxes: Array[Hurtbox],
) -> Array[Contact]:
	var hits: Array[Contact] = []
	for hurtbox: Hurtbox in hurtboxes:
		if not is_instance_valid(hurtbox) or not hurtbox.is_active():
			continue
		var shape := hurtbox.collision.shape
		var id := hurtbox.get_instance_id()
		if shape is RectangleShape2D:
			var hit := _overlap_rectangle(center, radius, hurtbox, id, shape as RectangleShape2D)
			if hit != null:
				hits.append(hit)
		elif shape is CircleShape2D:
			var hit := _overlap_circle(center, radius, hurtbox, id, shape as CircleShape2D)
			if hit != null:
				hits.append(hit)
		else:
			push_error("Unsupported hurtbox shape.")
	hits.sort_custom(_comes_before)
	return hits


func clear() -> void:
	_contacts.clear()


func forget(hurtbox_id: int) -> void:
	_contacts.erase(hurtbox_id)


func has_contacts() -> bool:
	return not _contacts.is_empty()


func detect(
	from: Vector2,
	to: Vector2,
	radius: float,
	hurtboxes: Array[Hurtbox],
) -> Array[Contact]:
	var hits: Array[Contact] = []
	var contacts: Dictionary[int, bool] = {}
	for hurtbox: Hurtbox in hurtboxes:
		if not is_instance_valid(hurtbox) or not hurtbox.is_active():
			continue
		var shape := hurtbox.collision.shape
		var id := hurtbox.get_instance_id()
		if shape is RectangleShape2D:
			var hit := _sweep_rectangle(
				from, to, radius, hurtbox, id, shape as RectangleShape2D, contacts
			)
			if hit != null:
				hits.append(hit)
		elif shape is CircleShape2D:
			var hit := _sweep_circle(
				from, to, radius, hurtbox, id, shape as CircleShape2D, contacts
			)
			if hit != null:
				hits.append(hit)
		else:
			push_error("Unsupported hurtbox shape.")

	_contacts = contacts
	hits.sort_custom(_comes_before)
	return hits


static func _overlap_circle(
	center: Vector2,
	radius: float,
	hurtbox: Hurtbox,
	id: int,
	shape: CircleShape2D,
) -> Contact:
	var target_center := hurtbox.collision.global_position
	var scale := hurtbox.collision.global_transform.get_scale().abs()
	var target_radius := shape.radius * scale.x
	var reach := radius + target_radius
	if center.distance_squared_to(target_center) > reach * reach:
		return null
	return _make_circle_contact(hurtbox, id, target_center, target_radius, center, center, 0.0)


static func _overlap_rectangle(
	center: Vector2,
	radius: float,
	hurtbox: Hurtbox,
	id: int,
	shape: RectangleShape2D,
) -> Contact:
	var transform := hurtbox.collision.global_transform
	var half := shape.size * transform.get_scale().abs() * 0.5
	var frame := transform.orthonormalized()
	var local := frame.affine_inverse() * center
	if local.distance_squared_to(local.clamp(-half, half)) > radius * radius:
		return null
	return _make_rectangle_contact(hurtbox, id, frame, half, local, 0.0)


static func _make_circle_contact(
	hurtbox: Hurtbox,
	id: int,
	target_center: Vector2,
	target_radius: float,
	from: Vector2,
	to: Vector2,
	fraction: float,
) -> Contact:
	var contact := Contact.new()
	contact.hurtbox = hurtbox
	contact.id = id
	contact.fraction = fraction
	contact.center = from.lerp(to, fraction)
	contact.normal = target_center.direction_to(contact.center)
	if contact.normal == Vector2.ZERO:
		contact.normal = to.direction_to(from)
	var surface_normal := contact.normal if contact.normal != Vector2.ZERO else Vector2.RIGHT
	contact.point = target_center + surface_normal * target_radius
	return contact


static func _make_rectangle_contact(
	hurtbox: Hurtbox,
	id: int,
	frame: Transform2D,
	half: Vector2,
	local_center: Vector2,
	fraction: float,
) -> Contact:
	var point := local_center.clamp(-half, half)
	var normal := point.direction_to(local_center)
	if local_center == point:
		# 内部から始まった場合は最も近い辺を使う。
		var gap := half - local_center.abs()
		var axis := 0 if gap.x < gap.y else 1
		normal[axis] = 1.0 if local_center[axis] >= 0.0 else -1.0
		point[axis] = half[axis] * normal[axis]
	var hit := Contact.new()
	hit.hurtbox = hurtbox
	hit.id = id
	hit.fraction = fraction
	hit.center = frame * local_center
	hit.point = frame * point
	hit.normal = frame.basis_xform(normal)
	return hit


static func _rectangle_entry(start: Vector2, end: Vector2, half: Vector2, radius: float) -> float:
	# 弾の半径だけ広げた矩形に入り、角に当たる場合だけ円弧との交点を求める。
	var extent := half + Vector2.ONE * radius
	var motion := end - start
	var enter := 0.0
	var leave := 1.0
	for axis in 2:
		if motion[axis] == 0:
			if absf(start[axis]) > extent[axis]:
				return -1
			continue
		var a := (-extent[axis] - start[axis]) / motion[axis]
		var b := (extent[axis] - start[axis]) / motion[axis]
		enter = maxf(enter, minf(a, b))
		leave = minf(leave, maxf(a, b))
		if enter > leave:
			return -1
	var entry := start.lerp(end, enter)
	if absf(entry.x) <= half.x or absf(entry.y) <= half.y:
		return enter
	if start == end:
		return -1
	return Geometry2D.segment_intersects_circle(start, end, entry.sign() * half, radius)


static func _comes_before(left: Contact, right: Contact) -> bool:
	if left.fraction == right.fraction:
		return left.id < right.id
	return left.fraction < right.fraction


func _sweep_circle(
	from: Vector2,
	to: Vector2,
	radius: float,
	hurtbox: Hurtbox,
	id: int,
	shape: CircleShape2D,
	contacts: Dictionary[int, bool],
) -> Contact:
	var target_center := hurtbox.collision.global_position
	var scale := hurtbox.collision.global_transform.get_scale().abs()
	var target_radius := shape.radius * scale.x
	var reach := radius + target_radius
	if to.distance_squared_to(target_center) <= reach * reach:
		contacts[id] = true
	var starts_inside := from.distance_squared_to(target_center) <= reach * reach
	if starts_inside and _contacts.has(id):
		return null
	var fraction := 0.0
	if not starts_inside:
		if from == to:
			return null
		fraction = Geometry2D.segment_intersects_circle(from, to, target_center, reach)
		if fraction < 0.0:
			return null
	return _make_circle_contact(hurtbox, id, target_center, target_radius, from, to, fraction)


func _sweep_rectangle(
	from: Vector2,
	to: Vector2,
	radius: float,
	hurtbox: Hurtbox,
	id: int,
	shape: RectangleShape2D,
	contacts: Dictionary[int, bool],
) -> Contact:
	var transform := hurtbox.collision.global_transform
	var half := shape.size * transform.get_scale().abs() * 0.5
	var frame := transform.orthonormalized()
	var inverse := frame.affine_inverse()
	var start := inverse * from
	var end := inverse * to
	if end.distance_squared_to(end.clamp(-half, half)) <= radius * radius:
		contacts[id] = true
	var fraction := 0.0
	if start.distance_squared_to(start.clamp(-half, half)) <= radius * radius:
		if _contacts.has(id):
			return null
	else:
		fraction = _rectangle_entry(start, end, half, radius)
		if fraction < 0.0:
			return null
	return _make_rectangle_contact(hurtbox, id, frame, half, start.lerp(end, fraction), fraction)


class Contact:
	var hurtbox: Hurtbox
	var id: int
	var fraction: float
	var center: Vector2
	var point: Vector2
	var normal: Vector2
