class_name EnemySpawner
extends Node

signal enemy_spawned(enemy: Enemy)
signal spawn_skipped

const MAX_ATTEMPTS: int = 16

@export var enabled: bool = true
@export_range(0.1, 30.0, 0.1, "suffix:s") var interval: float = 1.0
@export var entries: Array[SpawnEntry] = []
@export var spawn_area: SpawnArea
@export var spawn_parent: Node2D

var _elapsed: float = 0.0
var _can_spawn: Callable
var _table: SpawnTable = SpawnTable.new()
var _radius_by_scene: Dictionary[PackedScene, float] = {}


func setup(can_spawn: Callable) -> void:
	_can_spawn = can_spawn
	refresh_entries()


func refresh_entries() -> void:
	_table.rebuild(entries)
	_radius_by_scene.clear()
	for entry: SpawnEntry in _table.get_entries():
		if _radius_by_scene.has(entry.scene):
			continue
		var template := entry.scene.instantiate() as Enemy
		assert(template != null, "Enemy scene must have an Enemy root.")
		_radius_by_scene[entry.scene] = template.radius
		template.free()


func has_enabled_entries() -> bool:
	return not _table.is_empty()


func get_registered_radii() -> Array[float]:
	var radii: Array[float] = []
	for radius: float in _radius_by_scene.values():
		var exists := false
		for value: float in radii:
			if is_equal_approx(value, radius):
				exists = true
				break
		if not exists:
			radii.append(radius)
	return radii


func advance(delta: float) -> void:
	if not enabled or delta <= 0.0 or _table.is_empty():
		return
	_elapsed += delta
	while _elapsed + 0.000001 >= interval:
		_elapsed = maxf(0.0, _elapsed - interval)
		_spawn_one()


## 定期生成の判定と経過時間から独立して指定座標へ配置する。entry_index が負の場合は重み付き抽選する。
func spawn_at(point: Vector2, entry_index: int = -1) -> Enemy:
	if _table.is_empty():
		refresh_entries()
	var entry := _table.resolve(entry_index)
	if entry == null or spawn_parent == null:
		return null
	return _instantiate_and_place(entry.scene, point)


func _spawn_one() -> void:
	var entry := _table.pick_weighted()
	if entry == null or spawn_area == null or spawn_parent == null:
		spawn_skipped.emit()
		return
	var radius: float = _radius_by_scene.get(entry.scene, 0.0)
	var sample := spawn_area.find_point(radius, _can_spawn, MAX_ATTEMPTS)
	if sample.found:
		_instantiate_and_place(entry.scene, sample.point)
		return
	spawn_skipped.emit()


func _instantiate_and_place(enemy_scene: PackedScene, world_center: Vector2) -> Enemy:
	var enemy := enemy_scene.instantiate() as Enemy
	assert(enemy != null, "Enemy scene must have an Enemy root.")
	spawn_parent.add_child(enemy)
	enemy.place_at(world_center)
	enemy_spawned.emit(enemy)
	return enemy
