class_name ProjectileVisual
extends Node2D
## 親 Projectile のシグナルを購読して本体・排気・煙・着弾演出を描画し、本体消滅後も残像を再生する。

## 1920×1080のゲーム座標上で、従来の1ドットを3単位で表す。
const PIXEL_SIZE: float = 3.0
const TAIL_LIFETIME: float = 1.2

@export var tint: Color = Color("e99cff")
@export var show_halo: bool = true:
	set(value):
		show_halo = value
		if is_node_ready():
			_sync_halo_parameter()

var _projectile: Projectile
var _random: RandomNumberGenerator = RandomNumberGenerator.new()
var _body_position: Vector2 = Vector2.ZERO
var _body_direction: Vector2 = Vector2.ZERO
var _exhaust_remainder: float = 0.0
var _tail_elapsed: float = 0.0
var _flying: bool = false

@onready var _particles: GPUParticles2D = $Particles


func _enter_tree() -> void:
	var parent_projectile := get_parent() as Projectile
	if parent_projectile == null:
		return
	_projectile = parent_projectile
	_projectile.launched.connect(_on_projectile_launched)
	_projectile.stepped.connect(_on_projectile_stepped)
	_projectile.impacted.connect(_on_projectile_impacted)
	_projectile.finished.connect(_on_projectile_finished)


func _ready() -> void:
	# 粒子を、飛行中の本体の位置・回転から独立させる。
	top_level = true
	z_as_relative = false
	z_index = RenderLayers.LAYER_1_ATTACKS
	global_transform = Transform2D.IDENTITY
	set_process(false)


func _process(delta: float) -> void:
	_tail_elapsed += delta
	if _tail_elapsed >= TAIL_LIFETIME:
		queue_free()


func _exit_tree() -> void:
	_disconnect_projectile()


func _notification(what: int) -> void:
	if not is_node_ready():
		return
	if what == NOTIFICATION_PAUSED:
		_particles.speed_scale = 0.0
	elif what == NOTIFICATION_UNPAUSED:
		_particles.speed_scale = 1.0


func _draw() -> void:
	if _flying:
		_draw_body()


func _on_projectile_launched(world_position: Vector2, velocity: Vector2) -> void:
	_random.randomize()
	_body_position = world_position
	_body_direction = velocity.normalized() if not velocity.is_zero_approx() else Vector2.UP
	_exhaust_remainder = 0.0
	_tail_elapsed = 0.0
	_flying = true
	set_process(false)
	_particles.restart()
	_sync_halo_parameter()
	queue_redraw()


func _on_projectile_stepped(world_position: Vector2, velocity: Vector2) -> void:
	if not _flying:
		return
	var previous_position := _body_position
	_body_position = world_position
	if not velocity.is_zero_approx():
		_body_direction = velocity.normalized()
	_emit_exhaust(previous_position)
	queue_redraw()


func _on_projectile_impacted(point: Vector2) -> void:
	_emit_impact(point, tint)


func _on_projectile_finished(detach_parent: Node) -> void:
	if not _flying:
		return
	_flying = false
	_tail_elapsed = 0.0
	queue_redraw()
	_disconnect_projectile()
	if detach_parent != null:
		# ミサイルを解放しても、残った煙と着弾粒子は寿命まで残す。
		reparent(detach_parent, true)
		set_process(true)


func _disconnect_projectile() -> void:
	if is_instance_valid(_projectile):
		_projectile.launched.disconnect(_on_projectile_launched)
		_projectile.stepped.disconnect(_on_projectile_stepped)
		_projectile.impacted.disconnect(_on_projectile_impacted)
		_projectile.finished.disconnect(_on_projectile_finished)
	_projectile = null


func _emit_exhaust(previous_position: Vector2) -> void:
	var distance := previous_position.distance_to(_body_position)
	var direction := _body_direction
	var next_distance := PIXEL_SIZE - _exhaust_remainder
	while next_distance <= distance:
		var point := (
			previous_position.lerp(_body_position, next_distance / distance) - direction * 9.0
		)
		_emit_exhaust_particle(point, direction, tint)
		next_distance += PIXEL_SIZE
	_exhaust_remainder = fmod(_exhaust_remainder + distance, PIXEL_SIZE)


func _draw_body() -> void:
	var direction := _body_direction
	for index in range(5, -1, -1):
		var point := (_body_position - direction * float(index) * PIXEL_SIZE).snapped(
			Vector2.ONE * PIXEL_SIZE
		)
		var color := tint if index > 1 else Color("fff8dc")
		draw_rect(Rect2(point, Vector2.ONE * PIXEL_SIZE), color)
	var center := _body_position.snapped(Vector2.ONE * PIXEL_SIZE)
	draw_rect(Rect2(center - Vector2.ONE * PIXEL_SIZE, Vector2(9, 9)), tint * Color(1, 1, 1, 0.3))
	draw_rect(Rect2(center, Vector2.ONE * PIXEL_SIZE), Color.WHITE)


func _emit_exhaust_particle(point: Vector2, velocity: Vector2, color: Color) -> void:
	var drift := -velocity.normalized() * _random.randf_range(21, 60)
	drift += Vector2(_random.randf_range(-27, 27), _random.randf_range(-27, 27))
	_add_particle(point, drift, color, _random.randf_range(0.3, 0.65), false)
	if _random.randf() < 0.18:
		_add_particle(
			point, drift * 0.3 + Vector2(0, -15), color, _random.randf_range(0.45, 0.9), true
		)


func _emit_impact(point: Vector2, color: Color) -> void:
	for index in range(36):
		var direction := Vector2.from_angle(_random.randf_range(0, TAU))
		_add_particle(
			point,
			direction * _random.randf_range(45, 315),
			color,
			_random.randf_range(0.18, 0.65),
			false
		)
	for index in range(8):
		_add_particle(
			point,
			Vector2(_random.randf_range(-42, 42), _random.randf_range(-66, 0)),
			color,
			0.8,
			true
		)


func _add_particle(
	point: Vector2, velocity: Vector2, color: Color, duration: float, smoke: bool
) -> void:
	# 発生位置・乱数の順番は従来通りとし、その後の更新と描画をGPUへ渡す。
	var particle_size := float(_random.randi_range(1, 3)) * PIXEL_SIZE
	var custom := Color(duration, 0.0, 1.0 if smoke else 0.0, particle_size)
	var flags := GPUParticles2D.EMIT_FLAG_POSITION | GPUParticles2D.EMIT_FLAG_ROTATION_SCALE
	flags |= (
		GPUParticles2D.EMIT_FLAG_VELOCITY
		| GPUParticles2D.EMIT_FLAG_COLOR
		| GPUParticles2D.EMIT_FLAG_CUSTOM
	)
	_particles.emit_particle(Transform2D(0.0, point), velocity, color, custom, flags)


func _sync_halo_parameter() -> void:
	var particle_material := _particles.material as ShaderMaterial
	assert(particle_material != null, "Expected a ShaderMaterial on Particles.")
	particle_material.set_shader_parameter(&"show_halo", show_halo)
