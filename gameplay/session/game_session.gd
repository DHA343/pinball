class_name GameSession
extends Node2D
## 盤面の管理・再インスタンス化・リスポーン待機・イベント中継を制御する上位セッション。

signal playfield_changed(playfield: Playfield)

const DEFAULT_PLAYFIELD_SCENE = preload("res://gameplay/playfield/playfield.tscn")

@export var playfield_scene: PackedScene = DEFAULT_PLAYFIELD_SCENE
@export_range(0.0, 1.0, 0.01, "suffix:s") var respawn_delay: float = 0.45

var _spawn_position: Vector2
var _respawn_remaining: float = 0.0

@onready var ball: Ball = $Actors/Ball
@onready var field: Playfield = $Playfield
@onready var spawner: EnemySpawner = $EnemySpawner
@onready var _background: PlayfieldBackground = $Background
@onready var _despawn_areas: Node2D = $DespawnAreas
@onready var _damage_numbers: DamageNumberSpawner = $DamageNumbers
@onready var _attacks: Attacks = $Attacks


func _ready() -> void:
	_spawn_position = ball.global_position
	_connect_despawn_areas()
	spawner.enemy_spawned.connect(_on_enemy_spawned)
	_setup_playfield()
	reset_ball()


func _physics_process(delta: float) -> void:
	if delta <= 0.0:
		return
	if not ball.is_active():
		_respawn_remaining -= delta
		if _respawn_remaining <= 0.0:
			reset_ball()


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

	_attacks.clear()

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
	ball.place(point, initial_velocity)
	_respawn_remaining = 0.0


## 初期出現位置へボールを再配置する。
func reset_ball() -> void:
	place_ball(_spawn_position)


func _on_enemy_spawned(enemy: Enemy) -> void:
	enemy.damaged.connect(_on_enemy_damaged)


func _on_enemy_damaged(result: HitResult) -> void:
	_damage_numbers.spawn(result.damage, result.hit.point, result.knockback_velocity)


func _on_despawn_area_body_entered(body: Node2D) -> void:
	if body == ball:
		if ball.is_active():
			ball.despawn()
			_respawn_remaining = respawn_delay
	elif body is Enemy:
		var enemy := body as Enemy
		if enemy.is_active:
			enemy.despawn(Enemy.ExitReason.ESCAPED)


func _connect_despawn_areas() -> void:
	for child in _despawn_areas.get_children():
		var area := child as Area2D
		if area != null:
			area.body_entered.connect(_on_despawn_area_body_entered)


func _setup_playfield() -> void:
	_background.refresh(field)
	playfield_changed.emit(field)
