class_name EnemySpawner
extends Node

signal enemy_spawned(enemy: Enemy)

const MAX_ATTEMPTS: int = 16

@export var enabled: bool = true
@export_range(0.1, 30.0, 0.1, "suffix:s") var interval: float = 1.0
@export_range(0.0, 32.0, 0.5, "suffix:px") var clearance: float = 1.5
## 出現位置の重なり判定で避ける物理レイヤー。
@export_flags_2d_physics var blocking_mask: int
@export var entries: Array[SpawnEntry] = []
@export var playfield: Playfield
@export var spawn_area: SpawnArea
@export var spawn_parent: Node2D
@export var target: Node2D

var _elapsed: float = 0.0
var _table: SpawnTable = SpawnTable.new()


func _ready() -> void:
	refresh_entries()


func _physics_process(delta: float) -> void:
	if not enabled or delta <= 0.0 or interval <= 0.0 or not _table.has_weighted_entries():
		return
	_elapsed += delta
	if _elapsed + 0.000001 >= interval:
		_elapsed = minf(maxf(0.0, _elapsed - interval), interval)
		_spawn_one()


func set_playfield(target_playfield: Playfield) -> void:
	playfield = target_playfield


func refresh_entries() -> void:
	_table.rebuild(entries)


func has_enabled_entries() -> bool:
	return not _table.is_empty()


## 定期生成の判定と経過時間から独立して指定座標へ配置する。
## entry_index は有効エントリ一覧の添字。負の場合は重み付き抽選する。
func spawn_at(point: Vector2, entry_index: int = -1) -> Enemy:
	var entry := _table.resolve(entry_index)
	if entry == null or spawn_parent == null:
		return null
	var enemy := _instantiate_enemy(entry.scene)
	if enemy == null:
		return null
	_place_enemy(enemy, point)
	return enemy


func _spawn_one() -> void:
	var entry := _table.pick_weighted()
	if entry == null or spawn_area == null or spawn_parent == null or playfield == null:
		return
	var enemy := _instantiate_enemy(entry.scene)
	if enemy == null:
		return
	var sample := spawn_area.find_point(enemy.radius, _can_place, MAX_ATTEMPTS)
	if not sample.found:
		enemy.free()
		return
	_place_enemy(enemy, sample.point)


func _can_place(point: Vector2, radius: float) -> bool:
	if not playfield.contains_point(point):
		return false
	if blocking_mask == 0:
		return true
	var world := spawn_area.get_world_2d()
	if world == null:
		return false
	var shape := CircleShape2D.new()
	shape.radius = radius + clearance
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0.0, point)
	query.collision_mask = blocking_mask
	return world.direct_space_state.intersect_shape(query, 1).is_empty()


func _instantiate_enemy(enemy_scene: PackedScene) -> Enemy:
	var instance := enemy_scene.instantiate()
	var enemy := instance as Enemy
	if enemy == null:
		push_error("Enemy scene must have an Enemy root.")
		if instance != null:
			instance.free()
		return null
	return enemy


func _place_enemy(enemy: Enemy, world_center: Vector2) -> void:
	spawn_parent.add_child(enemy)
	enemy.place_at(world_center)
	enemy.start(target)
	enemy_spawned.emit(enemy)
