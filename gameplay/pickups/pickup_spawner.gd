class_name PickupSpawner
extends Node

signal pickup_spawned(pickup: Pickup)

const MAX_ATTEMPTS: int = 16

@export var enabled: bool = true
@export_range(0.05, 30.0, 0.05, "suffix:s") var interval: float = 1.5
## 0 で無制限。
@export_range(0, 200, 1) var max_active: int = 20
@export_range(0.0, 64.0, 1.0, "suffix:px") var spawn_radius: float = 8.0
@export var entries: Array[SpawnEntry] = []
@export var spawn_area: SpawnArea
@export var spawn_parent: Node2D

var _elapsed: float = 0.0
var _can_spawn: Callable
var _table: SpawnTable = SpawnTable.new()


func _ready() -> void:
	refresh_entries()


func _physics_process(delta: float) -> void:
	if not enabled or not _table.has_weighted_entries():
		return
	_elapsed += delta
	while _elapsed + 0.000001 >= interval:
		_elapsed = maxf(0.0, _elapsed - interval)
		_spawn_one()


func setup(can_spawn: Callable) -> void:
	_can_spawn = can_spawn


func refresh_entries() -> void:
	_table.rebuild(entries)


func _spawn_one() -> void:
	if spawn_area == null or spawn_parent == null:
		return
	if max_active > 0 and _count_active_pickups() >= max_active:
		return
	var entry := _table.pick_weighted()
	var sample := spawn_area.find_point(spawn_radius, _can_spawn, MAX_ATTEMPTS)
	if not sample.found:
		return
	var pickup := entry.scene.instantiate() as Pickup
	assert(pickup != null, "Pickup scene must have a Pickup root.")
	spawn_parent.add_child(pickup)
	pickup.global_position = sample.point
	pickup_spawned.emit(pickup)


func _count_active_pickups() -> int:
	var count := 0
	for child in spawn_parent.get_children():
		var pickup := child as Pickup
		if pickup != null and not pickup.is_collecting():
			count += 1
	return count
