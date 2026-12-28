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
var _age: float = 0.0
var _hit_count: int = 0

@onready var _hitbox: Hitbox = $Hitbox
@onready var _visuals: Visuals = $Visuals


func _ready() -> void:
	_hitbox.hurtbox_detected.connect(_on_hurtbox_detected)
	_hitbox.monitoring = is_active


func _physics_process(delta: float) -> void:
	if not is_active or delta <= 0.0:
		return

	var flight_delta := minf(delta, maxf(0.0, lifetime - _age))
	if flight_delta > 0.0:
		_move(flight_delta)
		_age += flight_delta
		_visuals.record_step(global_position, _velocity.normalized())
	if is_active and _age >= lifetime:
		_finish_flight()


func spawn(world_origin: Vector2, initial_velocity: Vector2, seed_value: float) -> void:
	assert(is_node_ready(), "Projectile must be in the scene tree before calling spawn().")
	_begin_flight(world_origin, initial_velocity, seed_value)
	_hitbox.set_deferred(&"monitoring", true)
	_start_visuals()


func get_target() -> Hurtbox:
	return _target if is_instance_valid(_target) and _target.is_trackable() else null


func get_velocity() -> Vector2:
	return _velocity


func _on_hurtbox_detected(hurtbox: Hurtbox) -> void:
	if not is_active or not is_instance_valid(hurtbox):
		return
	if not hurtbox.receive_hit(HitData.new(self, damage, global_position)):
		return
	_hit_count += 1
	_visuals.impact(global_position)
	impacted.emit(global_position, tint)
	if max_hits > 0 and _hit_count >= max_hits:
		_finish_flight()
		return
	_on_hit(hurtbox)


func _begin_flight(world_origin: Vector2, initial_velocity: Vector2, seed_value: float) -> void:
	global_position = world_origin
	state = State.STRAIGHT
	_target = null
	_visual_seed = seed_value
	_velocity = initial_velocity
	_age = 0.0
	_hit_count = 0
	is_active = true


func _move(delta: float) -> void:
	global_position += _velocity * delta


func _get_target_position() -> Vector2:
	return _target.get_target_position()


func _find_target(search_range: float) -> Hurtbox:
	var closest: Hurtbox
	var minimum := search_range * search_range
	for hurtbox in Hurtbox.get_active(get_tree()):
		if not hurtbox.is_trackable():
			continue
		var distance := global_position.distance_squared_to(hurtbox.get_target_position())
		if distance < minimum:
			minimum = distance
			closest = hurtbox
	return closest


func _on_hit(_hurtbox: Hurtbox) -> void:
	pass


func _start_visuals() -> void:
	_visuals.begin(global_position, _velocity.normalized(), _visual_seed, tint)


func _finish_flight() -> void:
	is_active = false
	_hitbox.set_deferred(&"monitoring", false)
	_visuals.record_step(global_position, _velocity.normalized())
	_visuals.finish(get_parent())
	queue_free()
