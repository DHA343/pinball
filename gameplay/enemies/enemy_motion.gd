class_name EnemyMotion
extends Node

const MAX_CONTACTS: int = 8

@export_range(0.0, 3000.0, 30.0, "suffix:px/s²") var acceleration: float = 540.0
## 自力移動を止める硬直時間。
@export_range(0.0, 1.0, 0.01, "suffix:s") var stagger_duration: float = 0.2
@export_range(0.0, 1.0, 0.01) var knockback_resistance: float = 0.0
@export_range(0.0, 15000.0, 30.0, "suffix:px/s") var max_knockback: float = 3600.0
@export_range(0.01, 2.0, 0.01, "suffix:s") var knockback_duration: float = 0.24

var _body: CharacterBody2D
var _movement_velocity: Vector2 = Vector2.ZERO
var _stagger_remaining: float = 0.0
var _knockback_initial: Vector2 = Vector2.ZERO
var _knockback_elapsed: float = 0.0
var _last_contact_normal: Vector2 = Vector2.ZERO


func configure(body: CharacterBody2D) -> void:
	_body = body
	reset()


func reset() -> void:
	_movement_velocity = Vector2.ZERO
	_stagger_remaining = 0.0
	_knockback_initial = Vector2.ZERO
	_knockback_elapsed = 0.0
	_last_contact_normal = Vector2.ZERO


func get_last_contact_normal() -> Vector2:
	return _last_contact_normal


func is_staggered() -> bool:
	return _stagger_remaining > 0.0


func get_knockback_velocity() -> Vector2:
	if _knockback_initial.is_zero_approx() or knockback_duration <= 0.0:
		return Vector2.ZERO
	var ratio := 1.0 - clampf(_knockback_elapsed / knockback_duration, 0.0, 1.0)
	return _knockback_initial * ratio * ratio


func update_desired_velocity(desired: Vector2, delta: float) -> void:
	if delta <= 0.0:
		return
	if _stagger_remaining > 0.0:
		_stagger_remaining = maxf(0.0, _stagger_remaining - delta)
		_movement_velocity = _movement_velocity.move_toward(Vector2.ZERO, acceleration * delta)
	else:
		_movement_velocity = _movement_velocity.move_toward(desired, acceleration * delta)


func move(delta: float, external_motion: Vector2 = Vector2.ZERO) -> void:
	if _body == null or delta <= 0.0:
		return
	var before := _body.global_position
	var motion := (_movement_velocity + get_knockback_velocity()) * delta + external_motion
	_last_contact_normal = Vector2.ZERO
	for _contact in MAX_CONTACTS:
		var collision := _body.move_and_collide(motion, false, 0.03, true)
		if collision == null:
			break
		var normal := collision.get_normal()
		if _last_contact_normal.is_zero_approx():
			_last_contact_normal = normal
		motion = collision.get_remainder().slide(normal)
		if _movement_velocity.dot(normal) < 0.0:
			_movement_velocity = _movement_velocity.slide(normal)
		if _knockback_initial.dot(normal) < 0.0:
			_knockback_initial = _knockback_initial.slide(normal)
		if motion.length_squared() < 0.000001:
			break
	_body.velocity = (_body.global_position - before) / delta
	_knockback_elapsed += delta
	if _knockback_elapsed >= knockback_duration:
		_knockback_initial = Vector2.ZERO


func apply_hit_reaction(hit: HitData, is_fatal: bool) -> ReactionOutcome:
	var staggers := hit.reaction == HitData.Reaction.STAGGER
	var knocks_back := hit.reaction == HitData.Reaction.KNOCKBACK
	var impulse_velocity := Vector2.ZERO
	if knocks_back and not hit.impulse.is_zero_approx():
		impulse_velocity = hit.impulse * (1.0 - knockback_resistance)
	var applies_knockback := not impulse_velocity.is_zero_approx()
	var applied_knockback := Vector2.ZERO
	if applies_knockback:
		applied_knockback = (get_knockback_velocity() + impulse_velocity).limit_length(
			max_knockback
		)

	var applied_stagger := false
	if not is_fatal:
		if applies_knockback:
			_knockback_initial = applied_knockback
			_knockback_elapsed = 0.0
			_stagger_remaining = 0.0
		elif staggers:
			_stagger_remaining = stagger_duration
			applied_stagger = _stagger_remaining > 0.0
			if applied_stagger:
				_movement_velocity = Vector2.ZERO

	return ReactionOutcome.new(applied_knockback, applied_stagger)


class ReactionOutcome:
	var knockback_velocity: Vector2
	var staggered: bool

	func _init(applied_knockback: Vector2, did_stagger: bool) -> void:
		knockback_velocity = applied_knockback
		staggered = did_stagger
