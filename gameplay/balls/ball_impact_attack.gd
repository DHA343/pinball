class_name BallImpactAttack
extends Node
## BallHitbox の検出シグナルを購読し、単体の Hurtbox へダメージ・硬直・ヒット音を適用する。

@export_range(0.0, 100.0, 1.0) var damage: float = 20.0
## 座標の3倍化で衝突速度も3倍になるため、速度あたりのダメージは1/3にする。
@export_range(0.0, 0.033333, 0.000333) var damage_per_speed: float = 0.005 / 3.0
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
	attacker: Ball,
	contact: CircleSweep.Contact,
	impact_speed: float,
) -> void:
	var hit_data := (
		HitData
		. new(
			attacker,
			damage + impact_speed * damage_per_speed,
			contact.point,
			HitData.Reaction.STAGGER,
		)
	)
	if contact.hurtbox.receive_hit(hit_data) and hit_sound != null:
		Sound.request(SoundRequest.new(hit_sound, contact.point, attacker))
