class_name ProjectileEmitter
extends Node2D
## トリガーを受けて Projectile シーンを連射設定に従ってワールドの Attacks へ発射する。

@export var projectile_scene: PackedScene

@export_group("Volley")
@export_range(1, 12, 1) var volley_size: int = 3
@export_range(0.0, 0.5, 0.01, "suffix:s") var shot_interval: float = 0.12
## 上向き（global_rotation = 0）を基準とした発射角の広がり。
@export_range(0.0, 360.0, 1.0, "suffix:°") var spread_angle: float = 360.0
@export_range(0.0, 2400.0, 10.0, "suffix:px/s") var launch_speed_min: float = 420.0
@export_range(0.0, 2400.0, 10.0, "suffix:px/s") var launch_speed_max: float = 720.0

var _pending_shots: int = 0
var _shot_cooldown: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	set_physics_process(false)


func _physics_process(delta: float) -> void:
	if _pending_shots <= 0:
		set_physics_process(false)
		return
	_shot_cooldown -= delta
	_flush_shots()


## 残弾キューへ volley_size を加算し、待機中なら直ちに射出を開始する。
func trigger() -> void:
	if projectile_scene == null:
		push_error("projectile_scene is not assigned.")
		return
	if volley_size <= 0:
		return
	var was_idle := _pending_shots <= 0
	_pending_shots += volley_size
	if was_idle:
		_shot_cooldown = 0.0
		_flush_shots()


func _flush_shots() -> void:
	while _pending_shots > 0 and _shot_cooldown <= 0.0:
		if not _fire_one():
			_pending_shots = 0
			_shot_cooldown = 0.0
			set_physics_process(false)
			return
		_pending_shots -= 1
		if _pending_shots > 0:
			if shot_interval > 0.0:
				_shot_cooldown += shot_interval
			else:
				_shot_cooldown = 0.0
	if _pending_shots > 0:
		set_physics_process(true)
	else:
		_shot_cooldown = 0.0
		set_physics_process(false)


func _fire_one() -> bool:
	var attacks := Attacks.find(get_tree())
	if attacks == null:
		push_error("Attacks node is not found in the scene tree.")
		return false
	var instance := projectile_scene.instantiate()
	var projectile := instance as Projectile
	if projectile == null:
		push_error("Projectile scene must have a Projectile root.")
		if instance != null:
			instance.free()
		return false
	attacks.add_child(projectile)
	var half_spread := deg_to_rad(spread_angle) * 0.5
	var angle_offset := _rng.randf_range(-half_spread, half_spread)
	var direction := Vector2.UP.rotated(global_rotation + angle_offset)
	var speed_low := minf(launch_speed_min, launch_speed_max)
	var speed_high := maxf(launch_speed_min, launch_speed_max)
	var speed := _rng.randf_range(speed_low, speed_high)
	projectile.launch(global_position, direction * speed)
	return true
