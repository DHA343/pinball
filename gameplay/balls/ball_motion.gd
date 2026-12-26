class_name BallMotion
extends RefCounted
## Ball が内部所有する連続掃引・衝突解決・経由点列記録・折れ線補間モジュール。

const MAX_CONTACTS: int = 8
const CONTACT_MARGIN: float = 0.03
const SEPARATION_MARGIN: float = 0.001
const DEFAULT_RESTITUTION: float = 0.1
const MIN_REMAINING_TIME: float = 0.000001
const RATIO_EPSILON: float = 0.000001

var ball: Ball
var contact_resolved: Callable

var _waypoints: Array[BallWaypoint] = []
var _ignored_flippers: Array[Flipper] = []
var _native_collision: KinematicCollision2D = KinematicCollision2D.new()


func _init(owner_ball: Ball) -> void:
	ball = owner_ball


## 接触面の法線方向に対する相対接近速度を返す。
static func approach_speed(
	incoming: Vector2,
	normal: Vector2,
	surface_velocity: Vector2 = Vector2.ZERO,
) -> float:
	return -(incoming - surface_velocity).dot(normal)


static func reflected_velocity(
	incoming: Vector2,
	normal: Vector2,
	restitution: float,
	surface_velocity: Vector2 = Vector2.ZERO,
) -> Vector2:
	var speed := approach_speed(incoming, normal, surface_velocity)
	return incoming + normal * maxf(0.0, speed) * (1.0 + restitution)


## 重力加速度と速度上限を適用した1ステップ後の速度ベクトルを返す。
static func step_velocity(
	current: Vector2,
	delta: float,
	acceleration: float,
	speed_limit: float,
) -> Vector2:
	return (current + Vector2.DOWN * acceleration * delta).limit_length(speed_limit)


## フリッパー一覧の計画済み移動に対する最短接触を返す。
static func first_flipper_contact(
	flippers: Array[Flipper],
	center: Vector2,
	velocity: Vector2,
	ball_radius: float,
	elapsed: float,
	duration: float,
	ignored: Array[Flipper] = [],
) -> Flipper.SweepContact:
	var earliest: Flipper.SweepContact = null
	var max_time := duration
	for item in flippers:
		if not is_instance_valid(item) or item in ignored:
			continue
		var hit := item.sweep_planned(center, velocity, ball_radius, elapsed, max_time)
		if hit != null and (earliest == null or hit.time < max_time):
			earliest = hit
			max_time = hit.time
	return earliest


## 指定座標への再配置に伴い、除外状態と経由点列を単一座標へリセットする。
func reset_at(world_position: Vector2) -> void:
	clear_ignored_flippers()
	_waypoints.clear()
	_waypoints.append(BallWaypoint.new(world_position, 0.0))


## フリッパー衝突除外と終了監視の接続をすべて解除する。
func clear_ignored_flippers() -> void:
	for item in _ignored_flippers:
		item.tree_exiting.disconnect(_on_ignored_flipper_exiting.bind(item))
	_ignored_flippers.clear()


## 物理フレーム開始時に経由点列の始点を記録する。
func begin_step() -> void:
	_waypoints.clear()
	_waypoints.append(BallWaypoint.new(ball.global_position, 0.0))


## 1サブステップ分の移動と連続衝突解決を実行し、経由点列へ追記する。
func advance_substep(
	sub_delta: float,
	start_ratio: float,
	end_ratio: float,
	flippers: Array[Flipper],
) -> void:
	if not is_finite(sub_delta) or sub_delta <= 0.0:
		return

	var active_flippers: Array[Flipper] = []
	for item in flippers:
		if is_instance_valid(item):
			active_flippers.append(item)

	ball.velocity = step_velocity(ball.velocity, sub_delta, ball.gravity, ball.max_speed)
	var remaining := sub_delta
	var has_flippers := not active_flippers.is_empty()

	for contact_index in MAX_CONTACTS:
		_refresh_ignored_flippers()
		var motion := ball.velocity * remaining
		var collided := (
			ball
			. test_move(
				ball.global_transform,
				motion,
				_native_collision,
				CONTACT_MARGIN,
				true,
			)
		)
		var travel := motion - _native_collision.get_remainder()
		var recovery := _native_collision.get_travel() - travel
		var elapsed := sub_delta - remaining

		if recovery != Vector2.ZERO:
			ball.global_position += recovery
			ball.force_update_transform()
			var recovery_ratio := _substep_ratio(start_ratio, end_ratio, elapsed, sub_delta)
			_append_waypoint(ball.global_position, recovery_ratio)

		var collision_time := remaining
		if collided:
			collision_time = (
				0.0
				if motion == Vector2.ZERO
				else remaining * clampf(travel.dot(motion) / motion.length_squared(), 0.0, 1.0)
			)

		var flipper_hit: Flipper.SweepContact = null
		if has_flippers:
			flipper_hit = first_flipper_contact(
				active_flippers,
				ball.global_position,
				ball.velocity,
				ball.radius,
				elapsed,
				collision_time,
				_ignored_flippers,
			)

		var flipper_first := (
			flipper_hit != null and (not collided or flipper_hit.time < collision_time)
		)
		var travel_time: float = flipper_hit.time if flipper_first else collision_time
		var elapsed_after := elapsed + travel_time
		var current_ratio := _substep_ratio(start_ratio, end_ratio, elapsed_after, sub_delta)
		var segment_start := ball.global_position
		var segment_end := (
			segment_start + (ball.velocity * travel_time if flipper_first else travel)
		)

		if flipper_first:
			ball.global_position = segment_end
			_append_waypoint(segment_end, current_ratio)
			_resolve_flipper_contact(flipper_hit, current_ratio)
			var hit_flipper := flipper_hit.flipper
			if hit_flipper not in _ignored_flippers:
				var push_normal := flipper_hit.normal
				var push_depth := flipper_hit.depth
				var offset := push_normal * (push_depth + SEPARATION_MARGIN)
				if (
					(
						ball
						. test_move(
							ball.global_transform,
							offset,
							_native_collision,
							CONTACT_MARGIN,
							true,
						)
					)
					and _native_collision.get_normal().dot(push_normal) < -0.9
				):
					_slide_pinned(
						_native_collision.get_normal(),
						remaining - travel_time,
						end_ratio,
					)
					return
				ball.global_position += offset
			ball.force_update_transform()
		else:
			if segment_end != segment_start:
				ball.global_position = segment_end
				ball.force_update_transform()
			_append_waypoint(ball.global_position, current_ratio)
			if not collided:
				break
			_resolve_static_contact(_native_collision, current_ratio)
			if has_flippers and contact_index > 0:
				var near := first_flipper_contact(
					active_flippers,
					ball.global_position,
					ball.velocity,
					ball.radius + CONTACT_MARGIN,
					elapsed_after,
					0.0,
					_ignored_flippers,
				)
				if near != null and _native_collision.get_normal().dot(near.normal) < -0.9:
					_slide_pinned(
						_native_collision.get_normal(),
						remaining - travel_time,
						end_ratio,
					)
					return

		remaining -= travel_time
		if remaining < MIN_REMAINING_TIME:
			break


## 全サブステップ完了後に終点（時刻比率 1.0）を確定する。
func commit_step() -> void:
	_refresh_ignored_flippers()
	_append_waypoint(ball.global_position, 1.0)


func get_interpolated_position(fraction: float) -> Vector2:
	if _waypoints.is_empty():
		return ball.global_position
	if _waypoints.size() == 1:
		return _waypoints[0].position

	var clamped := clampf(fraction, 0.0, 1.0)
	if clamped <= _waypoints[0].time_ratio:
		return _waypoints[0].position

	for index in range(_waypoints.size() - 1):
		var a := _waypoints[index]
		var b := _waypoints[index + 1]
		if clamped <= b.time_ratio:
			var span := b.time_ratio - a.time_ratio
			if span <= RATIO_EPSILON:
				return b.position
			var local_t := clampf((clamped - a.time_ratio) / span, 0.0, 1.0)
			return a.position.lerp(b.position, local_t)

	return _waypoints[-1].position


## 当該物理フレームの経由点列の複製を返す。
func get_waypoints() -> Array[BallWaypoint]:
	var copy: Array[BallWaypoint] = []
	for point in _waypoints:
		copy.append(BallWaypoint.new(point.position, point.time_ratio))
	return copy


func _on_ignored_flipper_exiting(item: Flipper) -> void:
	_ignored_flippers.erase(item)


func _refresh_ignored_flippers() -> void:
	for i in range(_ignored_flippers.size() - 1, -1, -1):
		var item := _ignored_flippers[i]
		if not is_instance_valid(item):
			_ignored_flippers.remove_at(i)
			continue
		if item.overlaps_motion_range(ball.global_position, ball.radius):
			continue
		item.tree_exiting.disconnect(_on_ignored_flipper_exiting.bind(item))
		_ignored_flippers.remove_at(i)


func _substep_ratio(
	start_ratio: float,
	end_ratio: float,
	elapsed: float,
	sub_delta: float,
) -> float:
	return lerpf(start_ratio, end_ratio, clampf(elapsed / sub_delta, 0.0, 1.0))


func _append_waypoint(world_position: Vector2, ratio: float) -> void:
	var clamped_ratio := clampf(ratio, 0.0, 1.0)
	if not _waypoints.is_empty():
		var last := _waypoints[-1]
		if absf(last.time_ratio - clamped_ratio) <= RATIO_EPSILON:
			if not last.position.is_equal_approx(world_position):
				last.position = world_position
			return
	_waypoints.append(BallWaypoint.new(world_position, clamped_ratio))


func _slide_pinned(wall_normal: Vector2, remaining_time: float, end_ratio: float) -> void:
	if remaining_time <= 0.0:
		return
	ball.velocity = ball.velocity.slide(wall_normal).limit_length(ball.max_speed)
	var motion := ball.velocity * remaining_time
	ball.move_and_collide(motion, false, CONTACT_MARGIN)
	_append_waypoint(ball.global_position, end_ratio)


func _apply_contact_response(response: ContactResponse, normal: Vector2) -> void:
	if response == null:
		ball.velocity = reflected_velocity(ball.velocity, normal, DEFAULT_RESTITUTION).limit_length(
			ball.max_speed
		)
		return
	match response.mode:
		ContactResponse.Mode.BOUNCE:
			ball.velocity = reflected_velocity(
				ball.velocity,
				normal,
				clampf(response.restitution, 0.0, 1.0),
				response.surface_velocity,
			)
			if response.min_normal_speed > 0.0:
				var normal_speed := ball.velocity.dot(normal)
				if normal_speed < response.min_normal_speed:
					ball.velocity += normal * (response.min_normal_speed - normal_speed)
			ball.velocity = ball.velocity.limit_length(ball.max_speed)
		ContactResponse.Mode.LAUNCH:
			ball.velocity = response.launch_velocity.limit_length(ball.max_speed)


func _resolve_static_contact(collision: KinematicCollision2D, time_ratio: float) -> void:
	var collider := collision.get_collider()
	var normal := collision.get_normal()
	var point := collision.get_position()
	var before := ball.velocity
	if approach_speed(before, normal) <= 0.0:
		return

	var contact_body := collider as ContactBody
	var response: ContactResponse = (
		contact_body.on_contact(collision.get_collider_shape_index(), point)
		if contact_body != null
		else null
	)
	_apply_contact_response(response, normal)
	var is_active_strike := response != null and response.is_active_strike
	_emit_contact(collider, point, normal, before, ball.velocity, time_ratio, is_active_strike)


func _resolve_flipper_contact(hit: Flipper.SweepContact, time_ratio: float) -> void:
	var before := ball.velocity
	if approach_speed(before, hit.normal, hit.surface_velocity) <= 0.0:
		return

	var item := hit.flipper
	var response := item.create_contact_response(before, hit)
	_apply_contact_response(response, hit.normal)
	if response.ignore_after_contact and item not in _ignored_flippers:
		_ignored_flippers.append(item)
		item.tree_exiting.connect(_on_ignored_flipper_exiting.bind(item), CONNECT_ONE_SHOT)

	_emit_contact(
		item, hit.point, hit.normal, before, ball.velocity, time_ratio, response.is_active_strike
	)


func _emit_contact(
	collider: Object,
	point: Vector2,
	normal: Vector2,
	before: Vector2,
	after: Vector2,
	time_ratio: float,
	is_active_strike: bool,
) -> void:
	if contact_resolved.is_valid():
		contact_resolved.call(
			BallContact.new(collider, point, normal, before, after, time_ratio, is_active_strike)
		)
