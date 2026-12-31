class_name BallMotion
extends Node
## BallVelocity を所有し、1ステップ反復連続掃引による移動と衝突解決を担うコンポーネント。

signal bounced(world_position: Vector2, time_ratio: float)

const _STATIC_CONTACT_MARGIN: float = 0.03
const _MIN_REMAINING_RATIO: float = 0.0001
const _FLIPPER_SEPARATION_MARGIN: float = 0.05

@export_range(0.0, 5000.0, 10.0, "suffix:px/s²") var gravity: float = 1500.0
@export_range(200.0, 10000.0, 100.0, "suffix:px/s") var max_speed: float = 3600.0
@export_range(1, 32, 1) var max_bounces_per_step: int = 8

var _velocity: BallVelocity


func _ready() -> void:
	_velocity = BallVelocity.new(max_speed)


func reset(initial_velocity: Vector2 = Vector2.ZERO) -> void:
	_velocity = BallVelocity.new(max_speed, initial_velocity)


func get_velocity() -> Vector2:
	return _velocity.get_velocity()


## 1物理ステップ分の移動と反復連続掃引を実行し、確定後のワールド座標を返す。
func step(
	body: PhysicsBody2D,
	radius: float,
	delta: float,
	flippers: Array[Flipper],
) -> Vector2:
	var position := body.global_position
	var body_rotation := body.global_rotation
	_velocity.add_velocity(Vector2(0.0, gravity * delta))

	var elapsed_ratio := 0.0
	for _iteration in range(max_bounces_per_step):
		var remaining_ratio := 1.0 - elapsed_ratio
		if remaining_ratio <= _MIN_REMAINING_RATIO:
			break

		var current_velocity := _velocity.get_velocity()
		var motion := current_velocity * (delta * remaining_ratio)
		if motion.is_zero_approx():
			break

		var static_hit := _find_static_hit(body, body_rotation, position, motion)
		var flipper_hit := _find_earliest_flipper_hit(
			flippers, position, radius, motion, elapsed_ratio
		)

		if static_hit == null and flipper_hit == null:
			position += motion
			break

		var use_flipper := (
			flipper_hit != null
			and (static_hit == null or flipper_hit.contact.fraction <= static_hit.fraction)
		)
		if use_flipper:
			var hit_fraction := flipper_hit.contact.fraction
			var hit_time_ratio := elapsed_ratio + remaining_ratio * hit_fraction
			position += motion * hit_fraction
			if flipper_hit.contact.penetration > 0.0:
				position += (
					flipper_hit.contact.normal
					* (flipper_hit.contact.penetration + _FLIPPER_SEPARATION_MARGIN)
				)
			flipper_hit.flipper.handle_contact(flipper_hit.contact, _velocity)
			bounced.emit(position, hit_time_ratio)
			elapsed_ratio = hit_time_ratio
		else:
			var hit_time_ratio := elapsed_ratio + remaining_ratio * static_hit.fraction
			position += static_hit.travel
			if current_velocity.dot(static_hit.normal) < 0.0:
				var collider := static_hit.collision.get_collider()
				assert(
					collider is ContactBody,
					"Static collider on playfield layer must be ContactBody.",
				)
				var contact_body := collider as ContactBody
				(
					contact_body
					. handle_contact(
						static_hit.collision.get_collider_shape_index(),
						_velocity,
						static_hit.collision.get_position(),
						static_hit.normal,
					)
				)
				bounced.emit(position, hit_time_ratio)
			elif static_hit.travel.is_zero_approx() and is_zero_approx(static_hit.fraction):
				# 反射せず位置も時刻も進まない場合は同一判定の空転を防ぐ。
				break
			elapsed_ratio += remaining_ratio * static_hit.fraction

	return position


func _find_static_hit(
	body: PhysicsBody2D,
	body_rotation: float,
	position: Vector2,
	motion: Vector2,
) -> _StaticHit:
	var collision := KinematicCollision2D.new()
	if not body.test_move(
		Transform2D(body_rotation, position), motion, collision, _STATIC_CONTACT_MARGIN
	):
		return null

	var travel := collision.get_travel()
	var normal := _compute_static_normal(position + travel, collision)
	var sweep_travel := motion - collision.get_remainder()
	var fraction := clampf(sweep_travel.dot(motion) / motion.length_squared(), 0.0, 1.0)
	return _StaticHit.new(collision, travel, normal, fraction)


func _find_earliest_flipper_hit(
	flippers: Array[Flipper],
	position: Vector2,
	radius: float,
	motion: Vector2,
	elapsed_ratio: float,
) -> _FlipperHit:
	var earliest: _FlipperHit = null
	for flipper in flippers:
		var candidate := flipper.sweep_step(position, radius, motion, elapsed_ratio, 1.0)
		if (
			candidate != null
			and (earliest == null or candidate.fraction < earliest.contact.fraction)
		):
			earliest = _FlipperHit.new(flipper, candidate)
	return earliest


func _compute_static_normal(ball_center: Vector2, collision: KinematicCollision2D) -> Vector2:
	# ConcavePolygonShape2D 等の頂点接触では get_normal() が辺の法線を返すことがあるため、
	# 円中心と接触点から真の放射法線を算出する。
	var to_center := ball_center - collision.get_position()
	return to_center.normalized() if not to_center.is_zero_approx() else collision.get_normal()


class _StaticHit:
	extends RefCounted
	var collision: KinematicCollision2D
	var travel: Vector2
	var normal: Vector2
	var fraction: float

	func _init(
		p_collision: KinematicCollision2D,
		p_travel: Vector2,
		p_normal: Vector2,
		p_fraction: float,
	) -> void:
		collision = p_collision
		travel = p_travel
		normal = p_normal
		fraction = p_fraction


class _FlipperHit:
	extends RefCounted
	var flipper: Flipper
	var contact: Flipper.Contact

	func _init(p_flipper: Flipper, p_contact: Flipper.Contact) -> void:
		flipper = p_flipper
		contact = p_contact
