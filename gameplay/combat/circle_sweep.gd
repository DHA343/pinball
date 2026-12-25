class_name CircleSweep
extends RefCounted

var _contacts: Dictionary[int, bool] = {}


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
		var rectangle := hurtbox.collision.shape as RectangleShape2D
		if rectangle != null:
			var hit := _sweep_rectangle(from, to, radius, hurtbox, rectangle, contacts)
			if hit != null:
				hits.append(hit)
			continue
		var shape := hurtbox.collision.shape as CircleShape2D
		assert(shape != null, "Expected a circle or rectangle.")
		var center := hurtbox.collision.global_position
		var target_radius := shape.radius * absf(hurtbox.collision.global_scale.x)
		var reach := radius + target_radius
		var id := hurtbox.get_instance_id()
		if to.distance_squared_to(center) <= reach * reach:
			contacts[id] = true
		var starts_inside := from.distance_squared_to(center) <= reach * reach
		if starts_inside and _contacts.has(id):
			continue
		var fraction := 0.0
		if not starts_inside:
			if from == to:
				continue
			fraction = Geometry2D.segment_intersects_circle(from, to, center, reach)
			if fraction < 0.0:
				continue

		var contact := Contact.new()
		contact.hurtbox = hurtbox
		contact.id = id
		contact.fraction = fraction
		contact.center = from.lerp(to, fraction)
		contact.normal = center.direction_to(contact.center)
		if contact.normal == Vector2.ZERO:
			contact.normal = to.direction_to(from)
		var surface_normal := contact.normal if contact.normal != Vector2.ZERO else Vector2.RIGHT
		contact.point = center + surface_normal * target_radius
		hits.append(contact)

	_contacts = contacts
	hits.sort_custom(_comes_before)
	return hits


func _sweep_rectangle(
	from: Vector2,
	to: Vector2,
	radius: float,
	hurtbox: Hurtbox,
	shape: RectangleShape2D,
	contacts: Dictionary[int, bool]
) -> Contact:
	var transform := hurtbox.collision.global_transform
	var half := shape.size * transform.get_scale().abs() * 0.5
	var frame := transform.orthonormalized()
	var inverse := frame.affine_inverse()
	var start := inverse * from
	var end := inverse * to
	var id := hurtbox.get_instance_id()
	if end.distance_squared_to(end.clamp(-half, half)) <= radius * radius:
		contacts[id] = true
	var fraction := 0.0
	if start.distance_squared_to(start.clamp(-half, half)) <= radius * radius:
		if _contacts.has(id):
			return null
	else:
		fraction = _rectangle_entry(start, end, half, radius)
		if fraction < 0:
			return null
	var center := start.lerp(end, fraction)
	var point := center.clamp(-half, half)
	var normal := point.direction_to(center)
	if center == point:
		# 内部から始まった場合は最も近い辺を使う。
		var gap := half - center.abs()
		var axis := 0 if gap.x < gap.y else 1
		normal[axis] = 1.0 if center[axis] >= 0 else -1.0
		point[axis] = half[axis] * normal[axis]
	var hit := Contact.new()
	hit.hurtbox = hurtbox
	hit.id = id
	hit.fraction = fraction
	hit.center = frame * center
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


class Contact:
	var hurtbox: Hurtbox
	var id: int
	var fraction: float
	var center: Vector2
	var point: Vector2
	var normal: Vector2
