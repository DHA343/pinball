class_name Hurtbox
extends Area2D
## 被弾形状の窓口。ノード自体を形状中心へ配置し、子 CollisionShape2D にオフセットを持たせない。

const GROUP_NAME: StringName = &"hurtboxes"

var active: bool = true:
	set(value):
		if active == value:
			return
		active = value
		if is_node_ready():
			set_deferred(&"monitorable", active)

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
	assert(
		collision.position.is_zero_approx(),
		"CollisionShape2D must not have a local offset.",
	)
	monitoring = false
	monitorable = active


func is_active() -> bool:
	return (
		active
		and is_instance_valid(collision)
		and not collision.disabled
		and collision.shape != null
	)


func receive_hit(hit: HitData) -> bool:
	return is_active() and receiver.is_valid() and receiver.call(hit)
