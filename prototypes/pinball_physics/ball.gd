## 1ステップ反復連続掃引で移動するピンボール用ボール。
extends AnimatableBody2D

## 盤面との衝突瞬間に、その時点のボール中心座標とフレーム内時刻比率を通知する。
signal bounced(world_position: Vector2, time_ratio: float)
signal moved(previous_position: Vector2, current_position: Vector2, delta: float)
signal placed(world_position: Vector2)
signal despawned

const BallVelocityScript = preload("ball_velocity.gd")
const ContactBodyScript = preload("contact_body.gd")
const FlipperScript = preload("flipper.gd")

const _STATIC_CONTACT_MARGIN: float = 0.03
const _MIN_REMAINING_RATIO: float = 0.0001
const _FLIPPER_SEPARATION_MARGIN: float = 0.05

@export_range(0.0, 5000.0, 10.0, "suffix:px/s²") var gravity: float = 1500.0
@export_range(200.0, 10000.0, 100.0, "suffix:px/s") var max_speed: float = 3600.0
@export_range(1, 32, 1) var max_bounces_per_step: int = 8

var _velocity: BallVelocityScript
var _radius: float = 0.0
var _is_active: bool = false

@onready var _collision_shape: CollisionShape2D = $CollisionShape2D


func _ready() -> void:
	# AnimatableBody2D の自動物理同期を使わず、自前の連続掃引で位置を更新する。
	sync_to_physics = false
	var circle := _collision_shape.shape as CircleShape2D
	assert(circle != null, "CollisionShape2D must use a CircleShape2D.")
	assert(circle.radius > 0.0, "CircleShape2D radius must be positive.")
	_radius = circle.radius
	_velocity = BallVelocityScript.new(max_speed)


## ボールを指定座標と初速で配置し、アクティブ化する。
func place(world_position: Vector2, initial_velocity: Vector2 = Vector2.ZERO) -> void:
	_is_active = true
	global_position = world_position
	force_update_transform()
	_velocity = BallVelocityScript.new(max_speed, initial_velocity)
	placed.emit(world_position)


## ボールを非アクティブ化する。
func despawn() -> void:
	if not _is_active:
		return

	_is_active = false
	despawned.emit()


func is_active() -> bool:
	return _is_active


## 1物理ステップ分の移動と反復連続掃引を実行する。
func step_physics(delta: float, flippers: Array[FlipperScript]) -> void:
	if not _is_active:
		return

	var previous_position := global_position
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

		var static_hit := _find_static_hit(motion, current_velocity)
		var flipper_hit := _find_earliest_flipper_hit(flippers, motion, elapsed_ratio)

		if static_hit == null and flipper_hit == null:
			global_position += motion
			break

		var use_flipper := (
			flipper_hit != null
			and (static_hit == null or flipper_hit.contact.fraction <= static_hit.fraction)
		)
		if use_flipper:
			elapsed_ratio = _resolve_flipper_hit(
				flipper_hit,
				motion,
				elapsed_ratio,
				remaining_ratio,
			)
		else:
			if not _resolve_static_hit(
				static_hit,
				current_velocity,
				elapsed_ratio,
				remaining_ratio,
			):
				break
			elapsed_ratio += remaining_ratio * static_hit.fraction

	# Area2D の body_entered を同一物理ステップで検知できるよう Transform を同期する。
	force_update_transform()
	moved.emit(previous_position, global_position, delta)


func _find_static_hit(motion: Vector2, current_velocity: Vector2) -> _StaticHit:
	var collision := KinematicCollision2D.new()
	if not test_move(global_transform, motion, collision, _STATIC_CONTACT_MARGIN):
		return null

	var travel := collision.get_travel()
	var normal := _compute_static_normal(global_position + travel, collision)
	# マージン境界上で離反向きに引っかかり移動ゼロになった場合は、マージン 0 で再判定する。
	if travel.is_zero_approx() and current_velocity.dot(normal) >= 0.0:
		collision = KinematicCollision2D.new()
		if not test_move(global_transform, motion, collision, 0.0):
			return null
		travel = collision.get_travel()
		normal = _compute_static_normal(global_position + travel, collision)

	var sweep_travel := motion - collision.get_remainder()
	var fraction := clampf(sweep_travel.dot(motion) / motion.length_squared(), 0.0, 1.0)
	return _StaticHit.new(collision, travel, normal, fraction)


func _find_earliest_flipper_hit(
	flippers: Array[FlipperScript],
	motion: Vector2,
	elapsed_ratio: float,
) -> _FlipperHit:
	var earliest: _FlipperHit = null
	for flipper in flippers:
		var candidate := flipper.sweep_step(global_position, _radius, motion, elapsed_ratio, 1.0)
		if (
			candidate != null
			and (earliest == null or candidate.fraction < earliest.contact.fraction)
		):
			earliest = _FlipperHit.new(flipper, candidate)
	return earliest


func _resolve_flipper_hit(
	hit: _FlipperHit,
	motion: Vector2,
	elapsed_ratio: float,
	remaining_ratio: float,
) -> float:
	var hit_fraction := hit.contact.fraction
	var hit_time_ratio := elapsed_ratio + remaining_ratio * hit_fraction
	global_position += motion * hit_fraction
	if hit.contact.penetration > 0.0:
		global_position += (
			hit.contact.normal * (hit.contact.penetration + _FLIPPER_SEPARATION_MARGIN)
		)
	hit.flipper.handle_contact(hit.contact, _velocity)
	bounced.emit(global_position, hit_time_ratio)
	return hit_time_ratio


func _resolve_static_hit(
	hit: _StaticHit,
	current_velocity: Vector2,
	elapsed_ratio: float,
	remaining_ratio: float,
) -> bool:
	var hit_time_ratio := elapsed_ratio + remaining_ratio * hit.fraction
	global_position += hit.travel

	if current_velocity.dot(hit.normal) < 0.0:
		var collider := hit.collision.get_collider()
		assert(
			collider is ContactBodyScript,
			"Static collider on playfield layer must be ContactBody.",
		)
		var contact_body := collider as ContactBodyScript
		(
			contact_body
			. handle_contact(
				hit.collision.get_collider_shape_index(),
				_velocity,
				hit.collision.get_position(),
				hit.normal,
			)
		)
		bounced.emit(global_position, hit_time_ratio)
		return true

	# 反射せず位置も時刻も進まない場合は同一判定の空転を防ぐ。
	return not hit.travel.is_zero_approx() or not is_zero_approx(hit.fraction)


func _compute_static_normal(ball_center: Vector2, collision: KinematicCollision2D) -> Vector2:
	# SegmentShape2D / ConcavePolygonShape2D の頂点接触では get_normal() が辺の法線を返すことがあるため、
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
	var flipper: FlipperScript
	var contact: FlipperScript.Contact

	func _init(p_flipper: FlipperScript, p_contact: FlipperScript.Contact) -> void:
		flipper = p_flipper
		contact = p_contact
