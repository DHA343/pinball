class_name GameSession
extends Node2D
## 盤面の明示構築・再インスタンス化・60Hz物理フレームとサブステップ分割の更新順を制御する上位セッション。

signal playfield_changed(playfield: Playfield)

const DEFAULT_PLAYFIELD_SCENE = preload("res://gameplay/playfield/playfield.tscn")
const WAVE = preload("res://gameplay/attacks/shockwaves/shockwave.tscn")

@export var playfield_scene: PackedScene = DEFAULT_PLAYFIELD_SCENE
@export_range(1, 8, 1) var physics_substeps: int = 2
@export_range(0.0, 1.0, 0.05, "suffix:s") var respawn_delay: float = 0.45

var enemies: Array[Enemy] = []

var _flippers: Array[Flipper] = []
var _bumpers: Array[Bumper] = []
var _interior_polygons: Array[PackedVector2Array] = []
var _spawn_position: Vector2
var _respawn_remaining: float = 0.0

@onready var ball: Ball = $Actors/Ball
@onready var field: Playfield = $Playfield
@onready var spawner: EnemySpawner = $EnemySpawner
@onready var pickup_spawner: PickupSpawner = $PickupSpawner
@onready var navigation: PlayfieldNavigation = $Navigation
@onready var crowd: EnemyCrowd = $EnemyCrowd
@onready var _enemy_target: Marker2D = get_node_or_null("EnemyTarget") as Marker2D
@onready var _background: PlayfieldBackground = $Background
@onready var _despawn_areas: Node2D = $DespawnAreas
@onready var _ball_combat: BallCombat = $BallCombat
@onready var _damage_numbers: DamageNumberSpawner = $DamageNumbers
@onready var _shockwaves: Node2D = $Shockwaves
@onready var _pickups: Node2D = $Actors/Pickups


func _ready() -> void:
	_spawn_position = ball.global_position
	_connect_despawn_areas()
	spawner.setup(_can_spawn_enemy)
	spawner.enemy_spawned.connect(_on_enemy_spawned)
	pickup_spawner.setup(_can_spawn_pickup)
	_ball_combat.knockback_active_changed.connect(ball.set_highlight_active)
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
	var hurtboxes := Enemy.collect_hurtboxes(enemies)
	_ball_combat.resolve_step(delta, hurtboxes)

	if not ball.is_active:
		_respawn_remaining -= delta
		if _respawn_remaining <= 0.0:
			reset_ball()

	if _shockwaves.get_child_count() > 0:
		for wave: Shockwave in _shockwaves.get_children():
			if wave.is_active:
				wave.advance(delta, hurtboxes)

	spawner.advance(delta)
	pickup_spawner.advance(delta)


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


func _on_enemy_removed(enemy: Enemy, _reason: Enemy.ExitReason) -> void:
	enemies.erase(enemy)


func _on_despawn_area_body_entered(body: Node2D) -> void:
	if body == ball:
		if ball.is_active:
			ball.despawn()
			_respawn_remaining = respawn_delay
	elif body is Enemy:
		var enemy := body as Enemy
		if enemy.is_active:
			enemy.despawn(Enemy.ExitReason.ESCAPED)


func _on_bumper_hit(_point: Vector2, bumper: Bumper) -> void:
	CameraShake.request(0.35)
	var wave := WAVE.instantiate() as Shockwave
	wave.position = _shockwaves.to_local(bumper.global_position)
	_shockwaves.add_child(wave)


func _connect_despawn_areas() -> void:
	for child in _despawn_areas.get_children():
		var area := child as Area2D
		if area != null:
			area.body_entered.connect(_on_despawn_area_body_entered)


func _setup_playfield() -> void:
	_disconnect_bumpers()
	_flippers.clear()

	field.build()
	_interior_polygons = field.get_interior_polygons()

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
		radii.append(enemy.radius)
	navigation.prepare_radii(radii)
	playfield_changed.emit(field)


func _disconnect_bumpers() -> void:
	for bumper in _bumpers:
		if is_instance_valid(bumper):
			bumper.hit.disconnect(_on_bumper_hit.bind(bumper))
	_bumpers.clear()


func _has_enemy_exit() -> bool:
	return is_instance_valid(_enemy_target)


func _get_enemy_exit_target() -> Vector2:
	return _enemy_target.global_position if _has_enemy_exit() else Vector2.ZERO


func _create_enemy_context() -> EnemyContext:
	return EnemyContext.new(navigation, _has_enemy_exit(), _get_enemy_exit_target())


func _advance_enemies(delta: float) -> void:
	for enemy: Enemy in enemies:
		enemy.prepare(delta)
	var crowd_motions := crowd.calculate(
		enemies, delta, _get_enemy_exit_target(), _has_enemy_exit()
	)
	for index in enemies.size():
		enemies[index].advance(delta, crowd_motions[index])


func _can_spawn_enemy(point: Vector2, radius: float) -> bool:
	var is_navigable := (
		navigation.can_reach(point, _get_enemy_exit_target(), radius)
		if _has_enemy_exit()
		else navigation.is_walkable(point, radius)
	)
	if not is_navigable:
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
		if point.distance_to(enemy.center_position) < clearance_radius + enemy.radius:
			return false
	return true


func _can_spawn_pickup(point: Vector2, radius: float) -> bool:
	var inside_playfield := false
	for polygon: PackedVector2Array in _interior_polygons:
		if Geometry2D.is_point_in_polygon(point, polygon):
			inside_playfield = true
			break
	if not inside_playfield:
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
	var min_pickup_distance := clearance_radius * 2.0
	for child in _pickups.get_children():
		var pickup := child as Pickup
		if (
			pickup != null
			and not pickup.is_collecting()
			and point.distance_to(pickup.global_position) < min_pickup_distance
		):
			return false
	return true
