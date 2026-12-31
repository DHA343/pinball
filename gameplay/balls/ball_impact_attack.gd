class_name BallImpactAttack
extends Node
## BallHitbox の検出シグナルを購読し、単体の Hurtbox へダメージ・硬直・ヒット音を適用する。

@export_range(0.0, 100.0, 1.0) var damage: float = 20.0
## 1000 px/s あたりの追加ダメージ。
@export_range(0.0, 20.0, 0.1) var damage_per_1000_speed: float = 1.7
@export var hit_sound: SoundCue

var _hitbox: BallHitbox


func _enter_tree() -> void:
	_hitbox = get_parent() as BallHitbox
	if _hitbox != null:
		_hitbox.hurtbox_detected.connect(_on_hurtbox_detected)


func _exit_tree() -> void:
	if is_instance_valid(_hitbox):
		_hitbox.hurtbox_detected.disconnect(_on_hurtbox_detected)
	_hitbox = null


func _on_hurtbox_detected(
	attacker: Node,
	hurtbox: Hurtbox,
	point: Vector2,
	impact_speed: float,
) -> void:
	var hit_data := (
		HitData
		. new(
			attacker,
			damage + (impact_speed / 1000.0) * damage_per_1000_speed,
			point,
			HitData.Reaction.STAGGER,
		)
	)
	if hurtbox.receive_hit(hit_data) and hit_sound != null:
		Sound.request(SoundRequest.new(hit_sound, point, attacker))
