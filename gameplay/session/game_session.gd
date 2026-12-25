class_name GameSession
extends Node2D
## 盤面の明示構築・再インスタンス化・60Hz物理フレームとサブステップ分割の更新順を制御する上位セッション。

signal bumper_hit(center: Vector2)

const PlayfieldBackground = preload("res://gameplay/playfield/background/playfield_background.gd")
const DebugCollisionOverlay = preload("res://debug/debug_collision_overlay.gd")
const DEFAULT_PLAYFIELD_SCENE = preload("res://gameplay/playfield/playfield.tscn")
const BUMPER_HIT_SOUND = preload("res://gameplay/playfield/bumpers/bumper_hit_cue.tres")
const WAVE = preload("res://gameplay/attacks/shockwaves/shockwave.tscn")

@export var playfield_scene: PackedScene = DEFAULT_PLAYFIELD_SCENE
@export_range(1, 8, 1) var physics_substeps: int = 2
@export_range(0.0, 1.0, 0.05, "suffix:s") var respawn_delay: float = 0.45

var enemies: Array[Enemy] = []

var _flippers: Array[Flipper] = []
var _bumpers: Array[Bumper] = []
var _spawn_position: Vector2
var _respawn_remaining: float = 0.0

@onready var ball: Ball = $Actors/Ball
@onready var field: Playfield = $Playfield
@onready var spawner: EnemySpawner = $EnemySpawner
@onready var navigation: PlayfieldNavigation = $Navigation
@onready var crowd: EnemyCrowd = $EnemyCrowd
@onready var _enemy_target: Marker2D = get_node_or_null("EnemyTarget") as Marker2D
@onready var _background: PlayfieldBackground = $Background
@onready var _despawn_areas: Node2D = $DespawnAreas
@onready var _ball_combat: BallCombat = $BallCombat
@onready var _damage_numbers: DamageNumberSpawner = $DamageNumbers/Spawner
@onready var _shockwaves: Node2D = $Shockwaves
@onready var _collision_overlay: DebugCollisionOverlay = $CollisionOverlay


func _ready() -> void:
	_spawn_position = ball.global_position
	_connect_despawn_areas()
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
	_ball_combat.resolve_step(delta, Enemy.collect_hurtboxes(enemies))

	if not ball.is_active:
		_respawn_remaining -= delta
		if _respawn_remaining <= 0.0:
			reset_ball()

	spawner.advance(delta)
	if _shockwaves.get_child_count() > 0:
		var hurtboxes := Enemy.collect_hurtboxes(enemies)
		for wave: Shockwave in _shockwaves.get_children():
			if not wave.is_queued_for_deletion():
				wave.advance(delta, hurtboxes)


## 現在の Playfield を破棄して playfield.tscn から再インスタンス化し、外部モジュール群を再同期する。
func rebuild_playfield() -> void:
	if playfield_scene == null:
		push_error("playfield_scene is not assigned.")
		return
	var instance := playfield_scene.instantiate()
	var next_field := instance as Playfield
	if next_field == null:
		push_error("Playfield scene must have a Playfield root.")
		if instance != null:
			instance.free()
		return

	_disconnect_bumpers()
	_flippers.clear()

	var previous_transform := Transform2D.IDENTITY
	var insert_index := get_child_count()
	if is_instance_valid(field):
		previous_transform = field.transform
		insert_index = field.get_index()
		remove_child(field)
		field.free()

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
	enemy.removed.connect(_on_enemy_removed)
	enemy.damaged.connect(_on_enemy_damaged)
	enemy.start(_create_enemy_context())


func _on_enemy_damaged(result: HitResult) -> void:
	_damage_numbers.spawn(result.damage, result.hit.point, result.knockback_velocity)


func _on_enemy_removed(enemy: Enemy, reason: Enemy.ExitReason) -> void:
	if reason == Enemy.ExitReason.KILLED and enemy.death_cue != null:
		Sound.request(SoundRequest.new(enemy.death_cue, enemy.center_position, enemy))
	enemies.erase(enemy)


func _on_despawn_area_body_entered(body: Node2D) -> void:
	if body == ball:
		if ball.is_active:
			ball.despawn()
			_respawn_remaining = respawn_delay
		return
	var enemy := body as Enemy
	if enemy != null and enemy.is_active:
		enemy.despawn(Enemy.ExitReason.ESCAPED)


func _on_bumper_hit(point: Vector2, bumper: Bumper) -> void:
	CameraShake.request(0.35)
	Sound.request(SoundRequest.new(BUMPER_HIT_SOUND, point, bumper))
	bumper_hit.emit(bumper.global_position)
	var wave := WAVE.instantiate() as Shockwave
	wave.position = _shockwaves.to_local(bumper.global_position)
	_shockwaves.add_child(wave)


func _connect_despawn_areas() -> void:
	for child in _despawn_areas.get_children():
		var area := child as Area2D
		if area != null and not area.body_entered.is_connected(_on_despawn_area_body_entered):
			area.body_entered.connect(_on_despawn_area_body_entered)


func _setup_playfield() -> void:
	_disconnect_bumpers()
	_flippers.clear()

	field.build()

	for element in field.get_elements():
		if element is Flipper:
			_flippers.append(element as Flipper)
		elif element is Bumper:
			var bumper := element as Bumper
			_bumpers.append(bumper)
			bumper.hit.connect(_on_bumper_hit.bind(bumper))

	_background.refresh(field)
	navigation.setup(field)
	var radii := spawner.get_registered_radii()
	for enemy: Enemy in enemies:
		if is_instance_valid(enemy) and enemy.is_active:
			radii.append(enemy.radius)
	navigation.prepare_radii(radii)
	_collision_overlay.set_playfield(field)


func _disconnect_bumpers() -> void:
	for bumper in _bumpers:
		if is_instance_valid(bumper):
			var handler := _on_bumper_hit.bind(bumper)
			if bumper.hit.is_connected(handler):
				bumper.hit.disconnect(handler)
	_bumpers.clear()


func _has_enemy_exit() -> bool:
	return is_instance_valid(_enemy_target)


func _get_enemy_exit_target() -> Vector2:
	return _enemy_target.global_position if _has_enemy_exit() else Vector2.ZERO


func _create_enemy_context() -> EnemyContext:
	return EnemyContext.new(navigation, _has_enemy_exit(), _get_enemy_exit_target())


func _advance_enemies(delta: float) -> void:
	for enemy: Enemy in enemies.duplicate():
		if is_instance_valid(enemy) and enemy.is_active:
			enemy.prepare(delta)
	crowd.calculate(enemies, delta, _get_enemy_exit_target(), _has_enemy_exit())
	for enemy: Enemy in enemies.duplicate():
		if is_instance_valid(enemy) and enemy.is_active:
			enemy.advance(delta)


func _can_spawn_enemy(point: Vector2, radius: float) -> bool:
	if _has_enemy_exit():
		if not navigation.can_reach(point, _get_enemy_exit_target(), radius):
			return false
	elif not navigation.is_walkable(point, radius):
		return false

	var clearance_radius := radius + PlayfieldNavigation.AGENT_CLEARANCE
	if not (
		PhysicsQuery
		. is_circle_clear(
			get_world_2d(),
			point,
			clearance_radius,
			PhysicsLayers.PLAYFIELD | PhysicsLayers.FLIPPER,
		)
	):
		return false
	if ball.is_active and point.distance_to(ball.global_position) < clearance_radius + ball.radius:
		return false
	for enemy: Enemy in enemies:
		if (
			is_instance_valid(enemy)
			and enemy.is_active
			and point.distance_to(enemy.center_position) < clearance_radius + enemy.radius
		):
			return false
	return true
