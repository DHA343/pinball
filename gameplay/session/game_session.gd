class_name GameSession
extends Node2D
## 盤面の明示構築・再インスタンス化・60Hz物理フレームとサブステップ分割の更新順を制御する上位セッション。

signal bumper_hit(center: Vector2)

const PlayfieldBackground = preload("res://gameplay/playfield/background/playfield_background.gd")
const DebugCollisionOverlay = preload("res://debug/debug_collision_overlay.gd")
const DEFAULT_PLAYFIELD_SCENE = preload("res://gameplay/playfield/playfield.tscn")
const BUMPER_HIT_SOUND = preload("res://gameplay/playfield/bumpers/bumper_hit_cue.tres")
const WAVE = preload("res://gameplay/attacks/shockwaves/shockwave.tscn")
const OUT_OF_BOUNDS_MARGIN: float = 120.0

@export var playfield_scene: PackedScene = DEFAULT_PLAYFIELD_SCENE
@export_range(1, 8, 1) var physics_substeps: int = 2
@export_range(0.0, 1.0, 0.05, "suffix:s") var respawn_delay: float = 0.45

var enemies: Array[Enemy] = []

var _drains: Array[Drain] = []
var _out_of_bounds_rect: Rect2
var _flippers: Array[Flipper] = []
var _bumpers: Array[Bumper] = []
var _escaped_enemies: Array[Enemy] = []
var _spawn_position: Vector2
var _respawn_remaining: float = 0.0

@onready var ball: Ball = $Actors/Ball
@onready var field: Playfield = $Playfield
@onready var spawner: EnemySpawner = $EnemySpawner
@onready var routes: EnemyRoutes = $Routes
@onready var crowd: EnemyCrowd = $EnemyCrowd
@onready var _background: PlayfieldBackground = $Background
@onready var _ball_combat: BallCombat = $BallCombat
@onready var _damage_numbers: DamageNumberSpawner = $DamageNumbers/Spawner
@onready var _shockwaves: Node2D = $Shockwaves
@onready var _collision_overlay: DebugCollisionOverlay = $CollisionOverlay


func _ready() -> void:
	_spawn_position = ball.global_position
	spawner.setup(_can_spawn_enemy)
	spawner.enemy_spawned.connect(_on_enemy_spawned)
	_ball_combat.setup(ball)
	_setup_playfield()
	reset_ball()


func _physics_process(delta: float) -> void:
	advance(delta)


## 1物理フレーム分のシミュレーションを確定順序で進行させる。
func advance(delta: float) -> void:
	if delta <= 0.0:
		return

	_escaped_enemies.clear()

	# 1. 入力の読み取りと、ボール・フリッパー以外のアクター移動
	var left_pressed := Input.is_action_pressed(&"pinball_left")
	var right_pressed := Input.is_action_pressed(&"pinball_right")
	_advance_enemies(delta)

	# 2. ボール・フリッパーのサブステップ分割ループ
	var substep_count := maxi(physics_substeps, 1)
	var sub_delta := delta / float(substep_count)
	ball.begin_step()
	for step_index in substep_count:
		var start_ratio := float(step_index) / float(substep_count)
		var end_ratio := float(step_index + 1) / float(substep_count)

		for flipper in _flippers:
			var pressed := (
				left_pressed if flipper.input_side == Flipper.InputSide.LEFT else right_pressed
			)
			flipper.plan_substep(pressed, sub_delta)

		ball.advance_substep(sub_delta, start_ratio, end_ratio, _flippers)

		for flipper in _flippers:
			flipper.apply_substep()
	ball.commit_step(delta)

	# 3. フリッパーのステップ確定（物理ボディ同期＋補間3値の確定）
	for flipper in _flippers:
		flipper.commit_step()

	# 4. 確定後の姿勢・移動経路を参照する外部処理
	_ball_combat.resolve_step(delta, Enemy.hurtboxes(enemies))

	if ball.is_active:
		if (
			_crosses_any_drain_waypoint(ball.get_waypoints())
			or _is_out_of_bounds(ball.global_position)
		):
			ball.drain()
			_respawn_remaining = respawn_delay
	else:
		_respawn_remaining -= delta
		if _respawn_remaining <= 0.0:
			reset_ball()

	for index in range(enemies.size() - 1, -1, -1):
		var enemy := enemies[index]
		if enemy in _escaped_enemies:
			enemy.finish(Enemy.ExitReason.ESCAPED)
		elif _is_out_of_bounds(enemy.center_position):
			enemy.finish(Enemy.ExitReason.OUT_OF_BOUNDS)

	spawner.advance(delta)
	if _shockwaves.get_child_count() > 0:
		var hurtboxes := Enemy.hurtboxes(enemies)
		for wave: Shockwave in _shockwaves.get_children():
			if not wave.is_queued_for_deletion():
				wave.advance(delta, hurtboxes)


## 現在の Playfield を破棄して playfield.tscn から再インスタンス化し、外部モジュール群を再同期する。
func rebuild_playfield() -> void:
	_disconnect_bumpers()
	_flippers.clear()
	_drains.clear()

	var previous_transform := Transform2D.IDENTITY
	var insert_index := get_child_count()
	if is_instance_valid(field):
		previous_transform = field.transform
		insert_index = field.get_index()
		remove_child(field)
		field.free()

	var next_field := playfield_scene.instantiate() as Playfield
	assert(next_field != null, "Playfield scene must have a Playfield root.")
	next_field.name = "Playfield"
	next_field.transform = previous_transform
	add_child(next_field)
	move_child(next_field, mini(insert_index, get_child_count() - 1))
	field = next_field
	_setup_playfield()


## 指定したワールド中心座標と初速でボールを再配置する。
func place_ball(point: Vector2, initial_velocity: Vector2 = Vector2.ZERO) -> void:
	ball.place_at(point, initial_velocity)
	_respawn_remaining = 0.0


## 初期出現位置へボールを再配置する。
func reset_ball() -> void:
	place_ball(_spawn_position)


func _on_enemy_spawned(enemy: Enemy) -> void:
	enemies.append(enemy)
	enemy.traveled.connect(_on_enemy_traveled.bind(enemy))
	enemy.removed.connect(_on_enemy_removed)
	enemy.damaged.connect(_damage_numbers.spawn)
	enemy.start(routes)


func _on_enemy_removed(enemy: Enemy, _reason: Enemy.ExitReason) -> void:
	enemies.erase(enemy)


func _on_enemy_traveled(start: Vector2, end: Vector2, enemy: Enemy) -> void:
	if _crosses_any_drain(start, end):
		_escaped_enemies.append(enemy)


func _on_bumper_hit(point: Vector2, bumper: Bumper) -> void:
	CameraShake.request(0.35)
	Sound.request(SoundRequest.new(BUMPER_HIT_SOUND, point, bumper))
	bumper_hit.emit(bumper.global_position)
	var wave := WAVE.instantiate() as Shockwave
	wave.position = _shockwaves.to_local(bumper.global_position)
	_shockwaves.add_child(wave)


func _setup_playfield() -> void:
	_disconnect_bumpers()
	_flippers.clear()
	_drains.clear()

	field.build()

	for element in field.get_elements():
		if element is Flipper:
			_flippers.append(element as Flipper)
		elif element is Bumper:
			var bumper := element as Bumper
			_bumpers.append(bumper)
			bumper.hit.connect(_on_bumper_hit.bind(bumper))
		elif element is Drain:
			_drains.append(element as Drain)

	var bounds := field.get_boundary_bounds()
	_out_of_bounds_rect = bounds.grow(OUT_OF_BOUNDS_MARGIN) if bounds.has_area() else Rect2()

	_background.refresh(field)
	routes.setup(field)
	routes.prepare(spawner.enemy_radius)
	_collision_overlay.set_playfield(field)


func _disconnect_bumpers() -> void:
	for bumper in _bumpers:
		if is_instance_valid(bumper):
			var handler := _on_bumper_hit.bind(bumper)
			if bumper.hit.is_connected(handler):
				bumper.hit.disconnect(handler)
	_bumpers.clear()


func _crosses_any_drain(start: Vector2, end: Vector2) -> bool:
	for drain in _drains:
		if is_instance_valid(drain) and drain.crosses_segment(start, end):
			return true
	return false


func _crosses_any_drain_waypoint(waypoints: Array[BallWaypoint]) -> bool:
	for index in range(waypoints.size() - 1):
		if _crosses_any_drain(waypoints[index].position, waypoints[index + 1].position):
			return true
	return false


func _is_out_of_bounds(center: Vector2) -> bool:
	return (
		_out_of_bounds_rect.has_area()
		and center != center.clamp(_out_of_bounds_rect.position, _out_of_bounds_rect.end)
	)


func _advance_enemies(delta: float) -> void:
	for enemy: Enemy in enemies:
		enemy.prepare(delta)
	crowd.calculate(enemies, delta, routes.exit_target, routes.has_exit)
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
	query.collision_mask = (1 << 0) | (1 << 2)
	if not ball.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
		return false
	if ball.is_active and point.distance_to(ball.global_position) < shape.radius + ball.radius:
		return false
	for enemy: Enemy in enemies:
		if point.distance_to(enemy.center_position) < shape.radius + enemy.radius:
			return false
	return true
