class_name GameSession
extends Node2D

signal bumper_hit(center: Vector2)

const Flipper = preload("res://gameplay/playfield/flippers/flipper.gd")
const ExitCheck = preload("res://gameplay/playfield/playfield_exit_check.gd")
const BumperFlash = preload("res://gameplay/playfield/bumpers/bumper_flash.gd")
const ShotGuide = preload("res://gameplay/shot_guide/shot_guide.gd")
const BUMPER_HIT_SOUND = preload("res://gameplay/playfield/bumpers/bumper_hit_cue.tres")
const WAVE = preload("res://gameplay/attacks/shockwaves/shockwave.tscn")

@export_range(0.0, 1.0, 0.05, "suffix:s") var respawn_delay: float = 0.45

var enemies: Array[Enemy] = []
var _exit := ExitCheck.new()
var _escaped: Array[Node] = []
var _spawn_position: Vector2
var _respawn_remaining: float = 0.0

@onready var ball: Ball = $Actors/Ball
@onready var field: Playfield = $Playfield
@onready var spawner: EnemySpawner = $EnemySpawner
@onready var routes: EnemyRoutes = $Routes
@onready var crowd: EnemyCrowd = $EnemyCrowd
@onready var _damage_numbers: DamageNumberSpawner = $DamageNumbers/Spawner
@onready var _shockwaves: Node2D = $Shockwaves
@onready var _shot_guide: ShotGuide = $ShotGuide


func _ready() -> void:
	_spawn_position = ball.center_position
	ball.bumper_hit.connect(_on_bumper_hit)
	ball.traveled.connect(_on_ball_traveled)
	routes.setup(field)
	spawner.setup(_can_spawn_enemy)
	routes.prepare(spawner.enemy_radius)
	spawner.enemy_spawned.connect(_on_enemy_spawned)
	reset_ball()


func _physics_process(delta: float) -> void:
	advance(delta)


func advance(delta: float) -> void:
	if delta <= 0:
		return
	_escaped.clear()
	routes.refresh()
	_exit.refresh(field, routes.area, routes.passage)
	var left_pressed := Input.is_action_pressed(&"pinball_left")
	var right_pressed := Input.is_action_pressed(&"pinball_right")
	var flippers := field.get_flippers()
	var swings: Array[Flipper.Swing] = []
	for item in flippers:
		var pressed := left_pressed if item.input_side == Flipper.InputSide.LEFT else right_pressed
		swings.append(item.plan_motion(pressed))
	for swing in swings:
		(swing.flipper as Flipper).apply_motion(delta, swing)
	_advance_enemies(delta)
	ball.advance(delta, swings, Enemy.hurtboxes(enemies))
	if ball.active:
		if ball in _escaped or _exit.out_of_bounds(ball.center_position):
			ball.drain()
			_respawn_remaining = respawn_delay
	else:
		_respawn_remaining -= delta
		if _respawn_remaining <= 0:
			reset_ball()
	# 移動処理中に反復対象が変わらないよう、すべての移動が終わってから退出を処理する。
	for index in range(enemies.size() - 1, -1, -1):
		var enemy := enemies[index]
		if enemy in _escaped:
			enemy.finish(Enemy.ExitReason.ESCAPED)
		elif _exit.out_of_bounds(enemy.center_position):
			enemy.finish(Enemy.ExitReason.OUT_OF_BOUNDS)
	spawner.advance(delta)
	if _shockwaves.get_child_count() > 0:
		var hurtboxes := Enemy.hurtboxes(enemies)
		for wave: Shockwave in _shockwaves.get_children():
			if not wave.is_queued_for_deletion():
				wave.advance(delta, hurtboxes)
	_shot_guide.advance(ball, flippers)


func place_ball(point: Vector2, initial_velocity: Vector2 = Vector2.ZERO) -> void:
	ball.reset_at(point, initial_velocity)
	_respawn_remaining = 0.0


func reset_ball() -> void:
	place_ball(_spawn_position)


## 予測した打球の方向付き速度をワールド座標系で返す。予測できない場合はゼロベクトルを返す。
func predict_shot() -> Vector2:
	return _shot_guide.predict_shot(ball, field.get_flippers())


func _advance_enemies(delta: float) -> void:
	for enemy: Enemy in enemies:
		enemy.prepare(delta)
	crowd.calculate(enemies, delta, routes.exit_target)
	for enemy: Enemy in enemies:
		enemy.advance(delta)


func _can_spawn_enemy(point: Vector2, radius: float) -> bool:
	if not routes.is_spawn_point(point, radius):
		return false
	var shape := CircleShape2D.new()
	shape.radius = radius + 1.5
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0.0, point)
	query.collision_mask = 1 << 0  # playfield
	if not ball.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
		return false
	if ball.active and point.distance_to(ball.center_position) < shape.radius + ball.radius:
		return false
	# 成長中の敵も出現位置を確保する。
	for enemy: Enemy in enemies:
		if point.distance_to(enemy.center_position) < shape.radius + enemy.radius:
			return false
	return true


func _on_enemy_spawned(enemy: Enemy) -> void:
	enemies.append(enemy)
	enemy.traveled.connect(_on_enemy_traveled.bind(enemy))
	enemy.removed.connect(_on_enemy_removed)
	enemy.damaged.connect(_damage_numbers.spawn)
	enemy.start(routes)


func _on_enemy_removed(enemy: Enemy, _reason: Enemy.ExitReason) -> void:
	enemies.erase(enemy)


func _on_ball_traveled(start: Vector2, end: Vector2, _from: float, _to: float) -> void:
	if _exit.crosses_passage(start, end):
		_escaped.append(ball)


func _on_enemy_traveled(start: Vector2, end: Vector2, enemy: Enemy) -> void:
	if _exit.crosses_passage(start, end):
		_escaped.append(enemy)


func _on_bumper_hit(bumper: StaticBody2D, point: Vector2) -> void:
	var flash := bumper.get_node_or_null("Flash") as BumperFlash
	if not flash:
		flash = BumperFlash.new()
		flash.name = "Flash"
		bumper.add_child(flash)
	flash.play()
	CameraShake.request(0.35)
	Sound.request(SoundRequest.new(BUMPER_HIT_SOUND, point, bumper))
	bumper_hit.emit(bumper.global_position)
	var wave := WAVE.instantiate() as Shockwave
	wave.position = _shockwaves.to_local(bumper.global_position)
	_shockwaves.add_child(wave)
