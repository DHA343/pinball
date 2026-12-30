class_name PlaceholderPickupSpawner
extends Node

signal pickup_spawned(pickup: Pickup)

const MAX_ATTEMPTS: int = 16

@export var enabled: bool = true
@export_range(0.05, 30.0, 0.05, "suffix:s") var interval: float = 1.5
## 0 で無制限。
@export_range(0, 200, 1) var max_active: int = 20
@export_range(1.0, 64.0, 1.0, "suffix:px") var spawn_radius: float = 8.0
@export_range(0.0, 32.0, 0.5, "suffix:px") var clearance: float = 1.5
## 出現位置の重なり判定で避ける物理レイヤー。
@export_flags_2d_physics var blocking_mask: int
@export var entries: Array[SpawnEntry] = []
@export var playfield: Playfield
@export var spawn_area: SpawnArea
@export var spawn_parent: Node2D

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


func _spawn_one() -> void:
	if spawn_area == null or spawn_parent == null or playfield == null:
		return
	if max_active > 0 and _count_active_pickups() >= max_active:
		return
	var entry := _table.pick_weighted()
	if entry == null:
		return
	var sample := spawn_area.find_point(spawn_radius, _can_place, MAX_ATTEMPTS)
	if not sample.found:
		return
	var instance := entry.scene.instantiate()
	var pickup := instance as Pickup
	if pickup == null:
		push_error("Pickup scene must have a Pickup root.")
		if instance != null:
			instance.free()
		return
	spawn_parent.add_child(pickup)
	pickup.global_position = sample.point
	pickup_spawned.emit(pickup)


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
	query.collide_with_areas = true
	return world.direct_space_state.intersect_shape(query, 1).is_empty()


func _count_active_pickups() -> int:
	var count := 0
	for child in spawn_parent.get_children():
		var pickup := child as Pickup
		if pickup != null and not pickup.is_collecting():
			count += 1
	return count
