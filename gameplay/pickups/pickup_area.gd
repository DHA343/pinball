@tool
class_name PickupArea
extends Area2D

signal collected(pickup: Pickup)

@export_range(6.0, 512.0, 1.0, "suffix:px") var detect_radius: float = 24.0:
	set(value):
		if is_equal_approx(detect_radius, value):
			return
		detect_radius = value
		_sync_shape()

@export_range(0.0, 128.0, 1.0, "suffix:px") var collect_radius: float = 16.0
## 未設定時は自身を目標とする。
@export var attract_target: Node2D

@onready var _collision_shape: CollisionShape2D = $CollisionShape2D


func _ready() -> void:
	_sync_shape()
	if not Engine.is_editor_hint():
		area_entered.connect(_on_area_entered)


func enable() -> void:
	set_deferred(&"monitoring", true)


func disable() -> void:
	set_deferred(&"monitoring", false)


func get_attract_target() -> Node2D:
	return attract_target if is_instance_valid(attract_target) else self


func _on_area_entered(area: Area2D) -> void:
	var pickup := area as Pickup
	if pickup == null:
		return
	if pickup.collect(get_attract_target(), collect_radius):
		pickup.collected.connect(_on_pickup_collected, CONNECT_ONE_SHOT)


func _on_pickup_collected(pickup: Pickup) -> void:
	collected.emit(pickup)


func _sync_shape() -> void:
	if not is_node_ready():
		return
	var circle := _collision_shape.shape as CircleShape2D
	assert(circle != null, "CollisionShape2D must have a CircleShape2D.")
	circle.radius = detect_radius
