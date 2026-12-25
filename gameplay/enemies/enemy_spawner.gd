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


func _ready() -> void:
	refresh_entries()


func setup(can_spawn: Callable) -> void:
	_can_spawn = can_spawn
	refresh_entries()


func refresh_entries() -> void:
	_radius_by_scene.clear()
	var valid_entries: Array[SpawnEntry] = []
	for entry: SpawnEntry in entries:
		if entry == null or not entry.enabled or entry.scene == null:
			continue
		if not _radius_by_scene.has(entry.scene):
			var instance := entry.scene.instantiate()
			var template := instance as Enemy
			if template == null:
				push_error("Enemy scene must have an Enemy root.")
				if instance != null:
					instance.free()
				continue
			_radius_by_scene[entry.scene] = template.radius
			template.free()
		valid_entries.append(entry)
	_table.rebuild(valid_entries)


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
	if not enabled or delta <= 0.0 or interval <= 0.0 or not _table.has_weighted_entries():
		return
	_elapsed += delta
	while _elapsed + 0.000001 >= interval:
		_elapsed = maxf(0.0, _elapsed - interval)
		_spawn_one()


## 定期生成の判定と経過時間から独立して指定座標へ配置する。
## entry_index は有効エントリ一覧の添字。負の場合は重み付き抽選する。
func spawn_at(point: Vector2, entry_index: int = -1) -> Enemy:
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
	if sample.found and _instantiate_and_place(entry.scene, sample.point) != null:
		return
	spawn_skipped.emit()


func _instantiate_and_place(enemy_scene: PackedScene, world_center: Vector2) -> Enemy:
	var instance := enemy_scene.instantiate()
	var enemy := instance as Enemy
	if enemy == null:
		push_error("Enemy scene must have an Enemy root.")
		if instance != null:
			instance.free()
		return null
	spawn_parent.add_child(enemy)
	enemy.place_at(world_center)
	enemy_spawned.emit(enemy)
	return enemy
