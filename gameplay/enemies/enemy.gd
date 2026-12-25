@tool
class_name Enemy
extends CharacterBody2D

signal spawned
signal shape_changed
signal health_changed(current: float, maximum: float)
signal damaged(result: HitResult)
signal step_completed(delta: float)
signal removed(enemy: Enemy, reason: ExitReason)

enum ExitReason { KILLED, ESCAPED }

@export_group("Body")
@export_range(6.0, 72.0, 1.5, "suffix:px") var radius: float = 30.0:
	set(value):
		if is_equal_approx(radius, value):
			return
		if is_node_ready() and not Engine.is_editor_hint():
			global_position += global_transform.basis_xform(Vector2.DOWN * (value - radius))
		radius = value
		_sync_shape()
## 実行時に単一 Hurtbox の円形状と位置を radius に自動同期するか。
@export var sync_hurtbox_to_radius: bool = true

@export_group("Lifecycle")
## 出現直後の無敵・追尾対象外時間。Visual の拡大演出の基準時間にもなる。
@export_range(0.0, 1.0, 0.01, "suffix:s") var spawn_immunity_duration: float = 0.12
@export var death_cue: SoundCue

## ワールド座標上の円の中心。ルート原点は Y-sort のため接地点（足元）に置く。
var center_position: Vector2:
	get:
		return to_global(Vector2.UP * radius)
	set(value):
		global_position = value + global_transform.basis_xform(Vector2.DOWN * radius)

var is_active: bool = true

var _health: Health
var _steering: EnemySteering
var _motion: EnemyMotion
var _hurtboxes: Array[Hurtbox] = []
var _shape_owner_id: int = -1
var _circle_shape: CircleShape2D
var _spawn_elapsed: float = 0.0


static func collect_hurtboxes(enemies: Array[Enemy]) -> Array[Hurtbox]:
	var shapes: Array[Hurtbox] = []
	for enemy: Enemy in enemies:
		if not is_instance_valid(enemy) or not enemy.is_active:
			continue
		for box: Hurtbox in enemy.get_hurtboxes():
			if is_instance_valid(box):
				shapes.append(box)
	return shapes


func _ready() -> void:
	_discover_components()
	_sync_shape()
	if Engine.is_editor_hint():
		return
	if _health != null:
		_health.reset()
	if _motion != null:
		_motion.configure(self)
	for box: Hurtbox in _hurtboxes:
		box.receiver = _receive_hit
	_sync_hurtbox_states()


func _exit_tree() -> void:
	_disconnect_health()
	_clear_body_shape()


func place_at(world_center: Vector2) -> void:
	center_position = world_center
	force_update_transform()


func start(context: EnemyContext) -> void:
	is_active = true
	_spawn_elapsed = 0.0
	if _motion != null:
		_motion.reset()
	if _steering != null:
		_steering.configure(self, context)
	_sync_hurtbox_states()
	spawned.emit()


func prepare(delta: float) -> void:
	if not is_active or delta <= 0.0:
		return
	_spawn_elapsed += delta
	_sync_hurtbox_states()
	var desired := Vector2.ZERO
	if _steering != null and (_motion == null or not _motion.is_staggered()):
		desired = _steering.compute_desired_velocity(delta)
	if _motion != null:
		_motion.update_desired_velocity(desired, delta)


func advance(delta: float) -> void:
	if not is_active or delta <= 0.0:
		return
	if _motion != null:
		_motion.move(delta)
	step_completed.emit(delta)


func despawn(reason: ExitReason = ExitReason.ESCAPED) -> void:
	if not is_active:
		return
	is_active = false
	_set_body_collision_disabled(true)
	for box: Hurtbox in _hurtboxes:
		if is_instance_valid(box):
			box.active = false
			box.trackable = false
			box.set_collision_disabled(true)
	visible = false
	removed.emit(self, reason)
	queue_free()


func get_hurtboxes() -> Array[Hurtbox]:
	return _hurtboxes.duplicate()


func get_health_ratio() -> float:
	return _health.get_ratio() if _health != null else 1.0


func get_spawn_elapsed() -> float:
	return _spawn_elapsed


func get_move_speed() -> float:
	return _steering.get_max_speed() if _steering != null else 0.0


func set_crowd_motion(motion: Vector2) -> void:
	if _motion != null:
		_motion.crowd_motion = motion


func add_crowd_motion(motion: Vector2) -> void:
	if _motion != null:
		_motion.crowd_motion += motion


func get_crowd_motion() -> Vector2:
	return _motion.crowd_motion if _motion != null else Vector2.ZERO


func can_receive_hit() -> bool:
	return is_active and _spawn_elapsed >= spawn_immunity_duration


func can_be_tracked() -> bool:
	return is_active and _spawn_elapsed >= spawn_immunity_duration


func _on_health_changed(current: float, maximum: float) -> void:
	health_changed.emit(current, maximum)


func _receive_hit(hit: HitData) -> bool:
	if not can_receive_hit():
		return false

	var resolved_damage := maxf(hit.damage, 0.0)
	var health_loss := 0.0
	var killed := false
	if _health != null:
		health_loss = _health.apply_damage(resolved_damage)
		killed = _health.is_depleted()

	var knockback_velocity := Vector2.ZERO
	var staggered := false
	if _motion != null:
		var outcome := _motion.apply_hit_reaction(hit, killed)
		knockback_velocity = outcome.knockback_velocity
		staggered = outcome.staggered

	var result := (
		HitResult
		. new(
			hit,
			resolved_damage,
			health_loss,
			knockback_velocity,
			staggered,
			killed,
		)
	)
	damaged.emit(result)

	if killed:
		despawn(ExitReason.KILLED)
		return true

	if staggered and _steering != null:
		_steering.on_staggered()
	return true


func _discover_components() -> void:
	_disconnect_health()
	_health = null
	_steering = null
	_motion = null
	_hurtboxes.clear()

	for child in get_children():
		if child is Health and _health == null:
			_health = child as Health
		elif child is EnemySteering and _steering == null:
			_steering = child as EnemySteering
		elif child is EnemyMotion and _motion == null:
			_motion = child as EnemyMotion
		elif child is Hurtbox:
			_hurtboxes.append(child as Hurtbox)

	if _health != null and not _health.health_changed.is_connected(_on_health_changed):
		_health.health_changed.connect(_on_health_changed)


func _disconnect_health() -> void:
	if is_instance_valid(_health) and _health.health_changed.is_connected(_on_health_changed):
		_health.health_changed.disconnect(_on_health_changed)


func _sync_hurtbox_states() -> void:
	var trackable := can_be_tracked()
	for box: Hurtbox in _hurtboxes:
		if is_instance_valid(box):
			box.active = is_active
			box.trackable = trackable


func _sync_shape() -> void:
	if is_inside_tree():
		if _shape_owner_id == -1 or _shape_owner_id not in get_shape_owners():
			_shape_owner_id = create_shape_owner(self)
			_circle_shape = CircleShape2D.new()
			shape_owner_add_shape(_shape_owner_id, _circle_shape)
		_circle_shape.radius = radius
		shape_owner_set_transform(_shape_owner_id, Transform2D(0.0, Vector2.UP * radius))
		_set_body_collision_disabled(not is_active)

	if not Engine.is_editor_hint() and sync_hurtbox_to_radius and _hurtboxes.size() == 1:
		var box := _hurtboxes[0]
		if is_instance_valid(box):
			box.position = Vector2.UP * radius
			if is_instance_valid(box.collision):
				var circle := CircleShape2D.new()
				circle.radius = radius
				box.collision.shape = circle

	shape_changed.emit()


func _set_body_collision_disabled(disabled: bool) -> void:
	if _shape_owner_id != -1 and _shape_owner_id in get_shape_owners():
		shape_owner_set_disabled(_shape_owner_id, disabled)


func _clear_body_shape() -> void:
	if _shape_owner_id != -1:
		if _shape_owner_id in get_shape_owners():
			remove_shape_owner(_shape_owner_id)
		_shape_owner_id = -1
	_circle_shape = null
