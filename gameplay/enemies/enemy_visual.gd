@tool
extends Node2D

const SETTLE_EPSILON: float = 0.001

@export var full_health_color: Color = Color(0.2, 0.7, 1.0):
	set(value):
		full_health_color = value
		queue_redraw()
@export var low_health_color: Color = Color(1.0, 0.3, 0.3):
	set(value):
		low_health_color = value
		queue_redraw()
@export_range(1.0, 2.0, 0.05) var spawn_peak: float = 1.3
@export_range(0.0, 1.0, 0.05) var hit_scale_pull: float = 0.25
@export_range(10.0, 500.0, 10.0) var spring_stiffness: float = 200.0
@export_range(0.0, 40.0, 1.0) var spring_damping: float = 10.0

var radius: float = 30.0:
	set(value):
		radius = value
		queue_redraw()
var health_ratio: float = 1.0:
	set(value):
		health_ratio = clampf(value, 0.0, 1.0)
		queue_redraw()

var _enemy: Enemy
var _scale_factor: float = 1.0
var _spring_velocity: float = 0.0
var _spawn_growing: bool = false
var _animating: bool = false

@onready var _shadow: DropShadow = get_node_or_null("DropShadow") as DropShadow


func _enter_tree() -> void:
	if Engine.is_editor_hint():
		return
	_enemy = get_parent() as Enemy
	if _enemy == null:
		return
	if not _enemy.shape_changed.is_connected(_on_enemy_shape_changed):
		_enemy.shape_changed.connect(_on_enemy_shape_changed)
	if not _enemy.spawned.is_connected(_on_enemy_spawned):
		_enemy.spawned.connect(_on_enemy_spawned)
	if not _enemy.health_changed.is_connected(_on_enemy_health_changed):
		_enemy.health_changed.connect(_on_enemy_health_changed)
	if not _enemy.damaged.is_connected(_on_enemy_damaged):
		_enemy.damaged.connect(_on_enemy_damaged)
	if not _enemy.step_completed.is_connected(_on_enemy_step_completed):
		_enemy.step_completed.connect(_on_enemy_step_completed)


func _ready() -> void:
	if Engine.is_editor_hint():
		_scale_factor = 1.0
		queue_redraw()
		return
	_reset()
	_sync_from_enemy()


func _exit_tree() -> void:
	if is_instance_valid(_enemy):
		if _enemy.shape_changed.is_connected(_on_enemy_shape_changed):
			_enemy.shape_changed.disconnect(_on_enemy_shape_changed)
		if _enemy.spawned.is_connected(_on_enemy_spawned):
			_enemy.spawned.disconnect(_on_enemy_spawned)
		if _enemy.health_changed.is_connected(_on_enemy_health_changed):
			_enemy.health_changed.disconnect(_on_enemy_health_changed)
		if _enemy.damaged.is_connected(_on_enemy_damaged):
			_enemy.damaged.disconnect(_on_enemy_damaged)
		if _enemy.step_completed.is_connected(_on_enemy_step_completed):
			_enemy.step_completed.disconnect(_on_enemy_step_completed)
	_enemy = null


func _draw() -> void:
	draw_circle(
		Vector2.UP * radius,
		radius * _scale_factor,
		low_health_color.lerp(full_health_color, health_ratio),
	)


func _on_enemy_shape_changed() -> void:
	_sync_from_enemy()


func _on_enemy_spawned() -> void:
	_reset()
	_sync_from_enemy()


func _on_enemy_health_changed(current: float, maximum: float) -> void:
	health_ratio = clampf(current / maximum, 0.0, 1.0) if maximum > 0.0 else 0.0


func _on_enemy_damaged(_result: HitResult) -> void:
	_scale_factor = 1.0 + hit_scale_pull
	_spring_velocity = 0.0
	_spawn_growing = false
	_animating = true
	queue_redraw()


func _on_enemy_step_completed(delta: float) -> void:
	if _enemy == null or not _animating:
		return
	var grow_duration := _enemy.spawn_immunity_duration
	var spawn_elapsed := _enemy.get_spawn_elapsed()
	if _spawn_growing:
		if grow_duration > 0.0 and spawn_elapsed < grow_duration:
			var ratio := clampf(spawn_elapsed / grow_duration, 0.0, 1.0)
			_scale_factor = lerpf(0.1, spawn_peak, 1.0 - (1.0 - ratio) * (1.0 - ratio))
			queue_redraw()
			return
		_scale_factor = spawn_peak
		_spawn_growing = false
	_spring_velocity += (
		(-spring_stiffness * (_scale_factor - 1.0) - spring_damping * _spring_velocity) * delta
	)
	_spring_velocity = clampf(_spring_velocity, -10.0, 10.0)
	_scale_factor = maxf(0.01, _scale_factor + _spring_velocity * delta)
	if absf(_scale_factor - 1.0) < SETTLE_EPSILON and absf(_spring_velocity) < SETTLE_EPSILON:
		_scale_factor = 1.0
		_spring_velocity = 0.0
		_animating = false
	queue_redraw()


func _reset() -> void:
	var has_grow := _enemy != null and _enemy.spawn_immunity_duration > 0.0
	_spawn_growing = has_grow
	_animating = has_grow
	_scale_factor = 0.1 if has_grow else 1.0
	_spring_velocity = 0.0
	queue_redraw()


func _sync_from_enemy() -> void:
	if _enemy == null or not is_node_ready():
		return
	radius = _enemy.radius
	health_ratio = _enemy.get_health_ratio()
	if _shadow != null:
		_shadow.size = Vector2(1.5, 0.6) * radius
