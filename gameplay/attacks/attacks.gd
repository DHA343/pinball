class_name Attacks
extends Node2D
## ワールド上に放たれた攻撃インスタンスを収容するノード。

const GROUP_NAME: StringName = &"attacks"


static func find(tree: SceneTree) -> Attacks:
	if tree == null:
		return null
	return tree.get_first_node_in_group(GROUP_NAME) as Attacks


func _enter_tree() -> void:
	add_to_group(GROUP_NAME)


## 収容しているすべての攻撃インスタンスと残像演出を破棄する。
func clear() -> void:
	for child in get_children():
		child.queue_free()
