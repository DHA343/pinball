@tool
class_name Projectile
extends Node2D

signal impacted(point: Vector2, tint: Color)

enum State {
	STRAIGHT,
	HOMING,
}

const Visuals = preload("res://gameplay/attacks/projectiles/projectile_visuals.gd")

@export_group("Lifetime")
@export_range(0.1, 20.0, 0.1, "suffix:s") var lifetime: float = 5.0
@export_group("Hit")
@export_range(3.0, 60.0, 0.3, "suffix:px") var hit_radius: float = 18.0
@export_range(0.0, 1000.0, 1.0) var damage: float = 50.0
## 受理された命中の総数。0は無制限。
@export_range(0, 13, 1, "or_greater") var max_hits: int = 1
@export_group("Appearance")
@export var tint: Color = Color("e99cff")

var state: State = State.STRAIGHT
var active: bool = false

var _visual_seed: float = 0.0
var _target: Hurtbox
var _velocity: Vector2 = Vector2.ZERO
var _contact_normal: Vector2
var _age: float = 0.0

var _sweep: CircleSweep = CircleSweep.new()
var _hit_count: int = 0
var _candidates: Array[Hurtbox] = []

@onready var _visuals: Visuals = $Visuals


func _ready() -> void:
	if active:
		_start_visuals()


func spawn(origin: Vector2, initial_velocity: Vector2, seed_value: float) -> void:
	_begin_flight(origin, initial_velocity, seed_value)
	_start_visuals()


func advance(delta: float, hurtboxes: Array[Hurtbox] = []) -> void:
	if not active or delta <= 0.0:
		return

	_candidates = hurtboxes
	var previous_position := global_position
	var flight_delta := minf(delta, maxf(0.0, lifetime - _age))
	if flight_delta > 0.0:
		_move(flight_delta)
		var end_age := _age + flight_delta
		_check_hits(previous_position, flight_delta, hurtboxes)
		if active:
			_age = end_age
	if active and _age >= lifetime:
		_finish_flight()
	_candidates = []


func get_target() -> Hurtbox:
	return _target if is_instance_valid(_target) and _target.is_trackable() else null


func get_velocity() -> Vector2:
	return _velocity


func get_body_direction() -> Vector2:
	return _velocity.normalized()


func should_emit_exhaust() -> bool:
	return true


func get_guidance_state() -> Dictionary:
	var target := get_target()
	if state != State.HOMING or target == null:
		return {}
	var aim := _get_target_position()
	return {
		"method": "direct",
		"origin": position,
		"target": aim,
		"aim": aim,
		"direction": position.direction_to(aim),
		"velocity": _velocity,
	}


func _begin_flight(origin: Vector2, initial_velocity: Vector2, seed_value: float) -> void:
	position = origin
	state = State.STRAIGHT
	_target = null
	_visual_seed = seed_value
	_velocity = initial_velocity
	_age = 0.0
	_sweep.clear()
	_hit_count = 0
	active = true


func _move(delta: float) -> void:
	position += _velocity * delta


func _get_target_position() -> Vector2:
	var center := _target.get_target_position()
	var space := get_parent() as Node2D
	return space.to_local(center) if space != null else center


func _find_target(search_range: float) -> Hurtbox:
	var closest: Hurtbox
	var minimum := search_range * search_range
	for hurtbox: Hurtbox in _candidates:
		if not is_instance_valid(hurtbox) or not hurtbox.is_trackable() or not _can_rehit(hurtbox):
			continue
		var distance := global_position.distance_squared_to(hurtbox.get_target_position())
		if distance < minimum:
			minimum = distance
			closest = hurtbox
	return closest


func _check_hits(
	previous_position: Vector2,
	duration: float,
	hurtboxes: Array[Hurtbox],
) -> void:
	var candidates := hurtboxes
	if candidates.is_empty() and is_instance_valid(_target):
		candidates = [_target]
	var end := global_position
	var start_age := _age
	var contacts := _sweep.detect(previous_position, end, hit_radius, candidates)
	for contact: CircleSweep.Contact in contacts:
		if not is_instance_valid(contact.hurtbox):
			continue
		_age = start_age + duration * contact.fraction
		if not _can_rehit(contact.hurtbox):
			continue
		global_position = contact.center
		if not contact.hurtbox.receive_hit(HitData.new(self, damage, contact.point)):
			continue
		_hit_count += 1
		if is_instance_valid(_visuals):
			_visuals.impact(contact.point)
		impacted.emit(contact.point, tint)
		if not is_instance_valid(contact.hurtbox) or not contact.hurtbox.is_active():
			_sweep.forget(contact.id)
		if max_hits > 0 and _hit_count >= max_hits:
			_finish_flight()
			return
		_contact_normal = contact.normal
		_on_hit(contact.hurtbox)
	global_position = end


func _can_rehit(_hurtbox: Hurtbox) -> bool:
	return true


func _on_hit(_hurtbox: Hurtbox) -> void:
	pass


func _start_visuals() -> void:
	if is_instance_valid(_visuals):
		(
			_visuals
			. follow(
				self,
				get_velocity,
				_visual_seed,
				tint,
				get_body_direction,
				should_emit_exhaust,
			)
		)


func _finish_flight() -> void:
	active = false
	if is_instance_valid(_visuals):
		_visuals.finish(false)
	queue_free()
