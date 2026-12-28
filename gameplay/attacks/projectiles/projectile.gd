class_name Projectile
extends Node2D
## 寿命・移動委譲・Hitbox による命中判定を管理する飛翔体のルートノード。

signal launched(origin: Vector2, velocity: Vector2)
signal stepped(world_position: Vector2, velocity: Vector2)
signal impacted(point: Vector2)
signal finished(detach_parent: Node)

@export_group("Lifetime")
@export_range(0.1, 20.0, 0.1, "suffix:s") var lifetime: float = 5.0
@export_group("Hit")
@export_range(0.0, 1000.0, 1.0) var damage: float = 50.0
## 受理された命中の総数。0は無制限。
@export_range(0, 64, 1) var max_hits: int = 1

var is_active: bool = false

var _steering: ProjectileSteering
var _velocity: Vector2 = Vector2.ZERO
var _age: float = 0.0
var _hit_count: int = 0

@onready var _hitbox: Hitbox = $Hitbox


func _ready() -> void:
	z_as_relative = false
	z_index = RenderLayers.LAYER_1_ATTACKS
	_discover_steering()
	_hitbox.hurtbox_detected.connect(_on_hurtbox_detected)
	_hitbox.monitoring = is_active


func _physics_process(delta: float) -> void:
	if not is_active or delta <= 0.0:
		return

	var flight_delta := minf(delta, maxf(0.0, lifetime - _age))
	if flight_delta > 0.0:
		if _steering != null:
			_velocity = _steering.step(flight_delta, _velocity)
		global_position += _velocity * flight_delta
		_age += flight_delta
		stepped.emit(global_position, _velocity)
	if is_active and _age >= lifetime:
		_finish_flight()


func launch(world_origin: Vector2, initial_velocity: Vector2) -> void:
	assert(is_node_ready(), "Projectile must be in the scene tree before calling launch().")
	global_position = world_origin
	_velocity = initial_velocity
	_age = 0.0
	_hit_count = 0
	is_active = true
	if _steering != null:
		_steering.start(initial_velocity)
	_hitbox.set_deferred(&"monitoring", true)
	launched.emit(global_position, _velocity)


func get_velocity() -> Vector2:
	return _velocity


func get_age() -> float:
	return _age


func has_overlapping_hurtboxes() -> bool:
	return _hitbox.has_overlapping_areas()


func _on_hurtbox_detected(hurtbox: Hurtbox) -> void:
	if not is_active or not is_instance_valid(hurtbox):
		return
	if not hurtbox.receive_hit(HitData.new(self, damage, global_position)):
		return
	_hit_count += 1
	impacted.emit(global_position)
	if max_hits > 0 and _hit_count >= max_hits:
		_finish_flight()
		return
	if _steering != null:
		_steering.on_hit(hurtbox)


func _discover_steering() -> void:
	for child in get_children():
		if child is ProjectileSteering:
			_steering = child as ProjectileSteering
			_steering.configure(self)
			return


func _finish_flight() -> void:
	is_active = false
	_hitbox.set_deferred(&"monitoring", false)
	stepped.emit(global_position, _velocity)
	finished.emit(get_parent())
	queue_free()
