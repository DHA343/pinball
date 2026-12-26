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
@export_range(0, 64, 1) var max_hits: int = 1
@export_group("Appearance")
@export var tint: Color = Color("e99cff")

var state: State = State.STRAIGHT
var is_active: bool = false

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
	if is_active:
		_start_visuals()


func spawn(world_origin: Vector2, initial_velocity: Vector2, seed_value: float) -> void:
	_begin_flight(world_origin, initial_velocity, seed_value)
	if is_node_ready():
		_start_visuals()


func advance(delta: float, hurtboxes: Array[Hurtbox] = []) -> void:
	if not is_active or delta <= 0.0:
		return

	_candidates = hurtboxes
	var previous_position := global_position
	var flight_delta := minf(delta, maxf(0.0, lifetime - _age))
	if flight_delta > 0.0:
		_move(flight_delta)
		var end_age := _age + flight_delta
		_check_hits(previous_position, flight_delta, hurtboxes)
		if is_active:
			_age = end_age
			_visuals.record_step(global_position, _velocity.normalized())
	if is_active and _age >= lifetime:
		_finish_flight()
	_candidates = []


func get_target() -> Hurtbox:
	return _target if is_instance_valid(_target) and _target.is_trackable() else null


func get_velocity() -> Vector2:
	return _velocity


func _begin_flight(world_origin: Vector2, initial_velocity: Vector2, seed_value: float) -> void:
	global_position = world_origin
	state = State.STRAIGHT
	_target = null
	_visual_seed = seed_value
	_velocity = initial_velocity
	_age = 0.0
	_sweep.clear()
	_hit_count = 0
	is_active = true


func _move(delta: float) -> void:
	global_position += _velocity * delta


func _get_target_position() -> Vector2:
	return _target.get_target_position()


func _find_target(search_range: float) -> Hurtbox:
	var closest: Hurtbox
	var minimum := search_range * search_range
	for hurtbox: Hurtbox in _candidates:
		if not is_instance_valid(hurtbox) or not hurtbox.is_trackable():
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
		global_position = contact.center
		if not contact.hurtbox.receive_hit(HitData.new(self, damage, contact.point)):
			continue
		_hit_count += 1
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


func _on_hit(_hurtbox: Hurtbox) -> void:
	pass


func _start_visuals() -> void:
	_visuals.begin(global_position, _velocity.normalized(), _visual_seed, tint)


func _finish_flight() -> void:
	is_active = false
	_visuals.record_step(global_position, _velocity.normalized())
	_visuals.finish(get_parent())
	queue_free()
