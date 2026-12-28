class_name AttackEmitter
extends Node2D
## トリガーを受けて単発の攻撃シーンをワールドの Attacks へ生成する。

@export var attack_scene: PackedScene


## 自身のワールド座標へ攻撃シーンを生成して配置する。
func trigger() -> void:
	if attack_scene == null:
		push_error("attack_scene is not assigned.")
		return
	var attacks := Attacks.find(get_tree())
	if attacks == null:
		push_error("Attacks node is not found in the scene tree.")
		return
	var instance := attack_scene.instantiate()
	var attack := instance as Node2D
	if attack == null:
		push_error("Attack scene must have a Node2D root.")
		if instance != null:
			instance.free()
		return
	attack.position = attacks.to_local(global_position)
	attacks.add_child(attack)
