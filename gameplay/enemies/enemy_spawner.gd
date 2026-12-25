class_name EnemySpawner
extends Node

signal enemy_spawned(enemy: Enemy)
signal spawn_skipped

const MAX_ATTEMPTS: int = 16

@export var enabled: bool = true
@export_range(0.1, 30.0, 0.1, "suffix:s") var interval: float = 1.0
@export var entries: Array[EnemySpawnEntry] = []
@export var spawn_area: EnemySpawnArea
@export var spawn_parent: Node2D

var _elapsed: float = 0.0
var _can_spawn: Callable
var _cached_entries: Array[CachedEntry] = []
var _total_weight: float = 0.0


func setup(can_spawn: Callable) -> void:
	_can_spawn = can_spawn
	refresh_entries()


func refresh_entries() -> void:
	_cached_entries.clear()
	_total_weight = 0.0
	for entry: EnemySpawnEntry in entries:
		if entry == null or not entry.enabled or entry.enemy_scene == null:
			continue
		var template := entry.enemy_scene.instantiate() as Enemy
		assert(template != null, "Enemy scene must have an Enemy root.")
		var radius := template.radius
		template.free()
		var weight := maxf(entry.weight, 0.0)
		_cached_entries.append(CachedEntry.new(entry.enemy_scene, radius, weight))
		_total_weight += weight


func has_enabled_entries() -> bool:
	return not _cached_entries.is_empty()


func get_registered_radii() -> Array[float]:
	var radii: Array[float] = []
	for cached: CachedEntry in _cached_entries:
		var exists := false
		for value: float in radii:
			if is_equal_approx(value, cached.radius):
				exists = true
				break
		if not exists:
			radii.append(cached.radius)
	return radii


func advance(delta: float) -> void:
	if not enabled or delta <= 0.0 or _cached_entries.is_empty():
		return
	_elapsed += delta
	while _elapsed + 0.000001 >= interval:
		_elapsed = maxf(0.0, _elapsed - interval)
		_spawn_one()


## 定期生成の判定と経過時間から独立して指定座標へ配置する。entry_index が負の場合は重み付き抽選する。
func spawn_at(point: Vector2, entry_index: int = -1) -> Enemy:
	if _cached_entries.is_empty():
		refresh_entries()
	var cached := _resolve_entry(entry_index)
	if cached == null or spawn_parent == null:
		return null
	return _instantiate_and_place(cached, point)


func _spawn_one() -> void:
	var cached := _pick_weighted_entry()
	if cached == null or spawn_area == null or spawn_parent == null:
		spawn_skipped.emit()
		return
	if spawn_area.fits(cached.radius):
		for _attempt in MAX_ATTEMPTS:
			var point := spawn_area.random_point(cached.radius)
			if _can_spawn.is_valid() and not _can_spawn.call(point, cached.radius):
				continue
			_instantiate_and_place(cached, point)
			return
	spawn_skipped.emit()


func _resolve_entry(entry_index: int) -> CachedEntry:
	if _cached_entries.is_empty():
		return null
	if entry_index >= 0 and entry_index < _cached_entries.size():
		return _cached_entries[entry_index]
	var picked := _pick_weighted_entry()
	return picked if picked != null else _cached_entries[0]


func _pick_weighted_entry() -> CachedEntry:
	if _cached_entries.is_empty() or _total_weight <= 0.0:
		return null
	var roll := randf() * _total_weight
	var accumulated := 0.0
	for cached: CachedEntry in _cached_entries:
		if cached.weight <= 0.0:
			continue
		accumulated += cached.weight
		if roll <= accumulated:
			return cached
	for index in range(_cached_entries.size() - 1, -1, -1):
		if _cached_entries[index].weight > 0.0:
			return _cached_entries[index]
	return null


func _instantiate_and_place(cached: CachedEntry, world_center: Vector2) -> Enemy:
	var enemy := cached.scene.instantiate() as Enemy
	assert(enemy != null, "Enemy scene must have an Enemy root.")
	spawn_parent.add_child(enemy)
	enemy.place_at(world_center)
	enemy_spawned.emit(enemy)
	return enemy


class CachedEntry:
	var scene: PackedScene
	var radius: float
	var weight: float

	func _init(enemy_scene: PackedScene, enemy_radius: float, spawn_weight: float) -> void:
		scene = enemy_scene
		radius = enemy_radius
		weight = spawn_weight
