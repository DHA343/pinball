@tool
class_name BallMotion
extends RefCounted

const Flipper = preload("res://gameplay/playfield/flippers/flipper.gd")
const Boundary = preload("res://gameplay/playfield/boundary/playfield_boundary.gd")
const Wall = preload("res://gameplay/playfield/walls/wall.gd")
const Bumper = preload("res://gameplay/playfield/bumpers/bumper.gd")

const MAX_CONTACTS: int = 8
const CONTACT_MARGIN: float = 0.03
const SEPARATION_MARGIN: float = 0.001

var body: CharacterBody2D
## ボディのローカル座標で表した、スイープに使う円の中心。
var center_offset: Vector2 = Vector2.ZERO
var radius: float = 15.0
var gravity: float = 2100.0
var max_speed: float = 1950.0
var contact_recorded: Callable
var segment_traveled: Callable
var trajectory_changed: Callable
var elapsed_in_step: float = 0.0
var _center_position: Vector2:
	get:
		return body.to_global(center_offset)
	set(value):
		body.global_position = value - body.global_transform.basis_xform(center_offset)

var _ignored: Array[Flipper] = []
var _native_collision := KinematicCollision2D.new()


func _init(target: CharacterBody2D) -> void:
	body = target


static func reflected_velocity(
	incoming: Vector2,
	normal: Vector2,
	restitution: float,
	surface_velocity: Vector2,
) -> Vector2:
	var speed := -(incoming - surface_velocity).dot(normal)
	return incoming + normal * maxf(0.0, speed) * (1.0 + restitution)


static func flipper_approach_speed(incoming: Vector2, hit: Dictionary) -> float:
	return -(incoming - (hit.surface_velocity as Vector2)).dot(hit.normal)


static func is_flip_shot(hit: Dictionary, approach_speed: float) -> bool:
	return hit.raising and approach_speed > 0.0 and hit.surface_velocity.dot(hit.normal) > 0.0


static func can_collide(target: PhysicsBody2D, item: Flipper) -> bool:
	return (
		(target.collision_mask & item.collision_layer) != 0
		and item not in target.get_collision_exceptions()
		and target not in item.get_collision_exceptions()
	)


static func first_contact(
	swings: Array[Flipper.Swing],
	center: Vector2,
	velocity: Vector2,
	ball_radius: float,
	elapsed: float,
	duration: float,
	ignored: Array[Flipper] = [],
) -> Dictionary:
	var earliest := {}
	for swing in swings:
		var item := swing.flipper as Flipper
		if item in ignored:
			continue
		var hit := item.sweep_motion(swing, center, velocity, ball_radius, elapsed, duration)
		if not hit.is_empty() and (earliest.is_empty() or hit.time < duration):
			earliest = hit
			duration = hit.time
	return earliest


static func step_velocity(
	current: Vector2, delta: float, acceleration: float, speed_limit: float
) -> Vector2:
	return (current + Vector2.DOWN * acceleration * delta).limit_length(speed_limit)


func reset() -> void:
	for item in _ignored:
		item.tree_exiting.disconnect(_forget.bind(item))
	_ignored.clear()


func ignored_flippers() -> Array[Flipper]:
	return _ignored.duplicate()


func _forget(item: Flipper) -> void:
	_ignored.erase(item)


func _refresh_ignored(stationary: Array[Flipper]) -> void:
	for i in range(_ignored.size() - 1, -1, -1):
		var item := _ignored[i]
		if item.overlaps_motion(_center_position, radius):
			continue
		item.tree_exiting.disconnect(_forget.bind(item))
		_ignored.remove_at(i)
		if item in stationary:
			body.remove_collision_exception_with(item)
			stationary.erase(item)


func advance(delta: float, swings: Array[Flipper.Swing] = [], substeps: int = 1) -> void:
	var active: Array[Flipper.Swing] = []
	var stationary: Array[Flipper] = []
	for swing in swings:
		if swing.omega != 0.0 and can_collide(body, swing.flipper):
			active.append(swing)
			body.add_collision_exception_with(swing.flipper)
	# 回転中の例外と重複せず、この更新で追加したものだけを解除する。
	for item in _ignored:
		if can_collide(body, item):
			stationary.append(item)
			body.add_collision_exception_with(item)
	var step := delta / substeps
	for i in substeps:
		_advance_step(step, i * step, active, stationary)
	_refresh_ignored(stationary)
	for item in stationary:
		if is_instance_valid(item):
			body.remove_collision_exception_with(item)
	for swing in active:
		if is_instance_valid(swing.flipper):
			body.remove_collision_exception_with(swing.flipper)


func _advance_step(
	delta: float, start: float, swings: Array[Flipper.Swing], stationary: Array[Flipper]
) -> void:
	body.velocity = step_velocity(body.velocity, delta, gravity, max_speed)
	var remaining := delta
	var swept := not swings.is_empty()
	var segment_end := _center_position
	for _index in MAX_CONTACTS:
		_refresh_ignored(stationary)
		var motion := body.velocity * remaining
		# move_and_collide() は残りの移動量にも位置回復の投影を含める場合がある。
		var collided := body.test_move(
			body.global_transform, motion, _native_collision, CONTACT_MARGIN, true
		)
		var travel := motion - _native_collision.get_remainder()
		var recovery := _native_collision.get_travel() - travel
		var elapsed := start + (delta - remaining)
		if recovery != Vector2.ZERO:
			if segment_traveled.is_valid():
				var before := _center_position
				segment_traveled.call(before, before, elapsed, elapsed)
			_center_position += recovery
			body.force_update_transform()

		var collision_time := remaining
		if collided:
			collision_time = (
				0.0
				if motion == Vector2.ZERO
				else remaining * clampf(travel.dot(motion) / motion.length_squared(), 0.0, 1.0)
			)
		var hit := {}
		if swept:
			hit = first_contact(
				swings, _center_position, body.velocity, radius, elapsed, collision_time, _ignored
			)
		var flipper_first: bool = not hit.is_empty() and (not collided or hit.time < collision_time)
		var travel_time: float = hit.time if flipper_first else collision_time
		elapsed_in_step = elapsed + travel_time
		var segment_start := _center_position
		segment_end = segment_start + (body.velocity * travel_time if flipper_first else travel)
		if segment_traveled.is_valid():
			segment_traveled.call(segment_start, segment_end, elapsed, elapsed_in_step)
		if flipper_first:
			# めり込みの解消は移動区間に含めない。
			_center_position = segment_end
			_respond_to_flipper(hit)
			if hit.flipper not in _ignored:
				var offset: Vector2 = hit.normal * (hit.depth + SEPARATION_MARGIN)
				# 固定壁で分離できない場合、両面の間で位置回復を繰り返さず壁に沿って進む。
				if (
					body.test_move(
						body.global_transform, offset, _native_collision, CONTACT_MARGIN, true
					)
					and _native_collision.get_normal().dot(hit.normal) < -0.9
				):
					_slide_pinned(_native_collision.get_normal(), start + delta)
					return
				_center_position += offset
			body.force_update_transform()
		else:
			if segment_end != segment_start:
				_center_position = segment_end
				body.force_update_transform()
			if not collided:
				break
			resolve_contact(_native_collision)
			if swept and _index > 0:
				var near := first_contact(
					swings,
					segment_end,
					body.velocity,
					radius + CONTACT_MARGIN,
					elapsed_in_step,
					0.0,
					_ignored
				)
				if not near.is_empty() and _native_collision.get_normal().dot(near.normal) < -0.9:
					_slide_pinned(_native_collision.get_normal(), start + delta)
					return
		remaining -= travel_time
		body.velocity = body.velocity.limit_length(max_speed)
		if remaining < 0.000001:
			break
	if segment_traveled.is_valid() and not (segment_end - _center_position).is_zero_approx():
		var point := _center_position
		segment_traveled.call(point, point, elapsed_in_step, elapsed_in_step)


func _slide_pinned(normal: Vector2, step_end: float) -> void:
	body.velocity = body.velocity.slide(normal).limit_length(max_speed)
	var motion := body.velocity * (step_end - elapsed_in_step)
	var collision := body.move_and_collide(motion, false, CONTACT_MARGIN)
	var travel := motion - collision.get_remainder() if collision else motion
	if segment_traveled.is_valid() and not travel.is_zero_approx():
		segment_traveled.call(
			_center_position - travel, _center_position, elapsed_in_step, step_end
		)
	elapsed_in_step = step_end


func resolve_contact(collision: KinematicCollision2D) -> void:
	var item := collision.get_collider()
	var normal := collision.get_normal()
	var point := collision.get_position()
	var incoming := -body.velocity.dot(normal)
	if incoming <= 0.0:
		return
	if item is Bumper:
		body.velocity = item.rebound_velocity(body.velocity, normal)
		if incoming > 30.0:
			item.trigger_hit(point)
	else:
		var restitution := 0.1
		if item is Boundary:
			var boundary_restitution: float = item.restitution_for_shape(
				collision.get_collider_shape_index()
			)
			if boundary_restitution >= 0.0:
				restitution = boundary_restitution
		elif item is Wall or item is Flipper:
			restitution = item.restitution
		body.velocity = reflected_velocity(body.velocity, normal, restitution, Vector2.ZERO)
	_record(point, normal, incoming, false)


func _respond_to_flipper(hit: Dictionary) -> void:
	var approach := flipper_approach_speed(body.velocity, hit)
	if approach <= 0.0:
		return
	var strike := is_flip_shot(hit, approach)
	body.velocity = flipper_velocity(body.velocity, hit, strike)
	var item: Flipper = hit.flipper
	if strike and item.shot_mode == Flipper.ShotMode.CUSTOM and item not in _ignored:
		_ignored.append(item)
		item.tree_exiting.connect(_forget.bind(item), CONNECT_ONE_SHOT)
	_record(hit.point, hit.normal, approach, strike)


static func flipper_velocity(incoming: Vector2, hit: Dictionary, strike: bool) -> Vector2:
	var item: Flipper = hit.flipper
	var physical := reflected_velocity(incoming, hit.normal, item.restitution, hit.surface_velocity)
	if strike and item.shot_mode == Flipper.ShotMode.CUSTOM:
		return item.adjusted_shot(physical, hit.ratio)
	return physical


func _record(point: Vector2, normal: Vector2, speed: float, is_flip: bool) -> void:
	if trajectory_changed.is_valid():
		trajectory_changed.call(is_flip, elapsed_in_step)
	if speed > 30.0 and contact_recorded.is_valid():
		contact_recorded.call(point, normal)
