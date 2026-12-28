class_name Hurtbox
extends Area2D

const GROUP_NAME: StringName = &"hurtboxes"

var active: bool = true:
	set(value):
		if active == value:
			return
		active = value
		if is_node_ready():
			set_deferred(&"monitorable", active)

var trackable: bool = true
var receiver: Callable

@onready var collision: CollisionShape2D = $CollisionShape2D


static func get_active(tree: SceneTree) -> Array[Hurtbox]:
	var result: Array[Hurtbox] = []
	for node in tree.get_nodes_in_group(GROUP_NAME):
		var hurtbox := node as Hurtbox
		if hurtbox != null and hurtbox.is_active():
			result.append(hurtbox)
	return result


func _enter_tree() -> void:
	add_to_group(GROUP_NAME)


func _ready() -> void:
	monitoring = false
	monitorable = active


func is_active() -> bool:
	return (
		active
		and is_instance_valid(collision)
		and not collision.disabled
		and collision.shape != null
	)


func is_trackable() -> bool:
	return is_active() and trackable


func get_target_position() -> Vector2:
	if is_instance_valid(collision):
		return collision.global_position
	return global_position


func receive_hit(hit: HitData) -> bool:
	return is_active() and receiver.is_valid() and receiver.call(hit)
