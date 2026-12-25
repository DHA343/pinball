class_name HitResult
extends RefCounted

var hit: HitData
var damage: float
var health_loss: float
var knockback_velocity: Vector2
var staggered: bool
var killed: bool


func _init(
	hit_data: HitData,
	resolved_damage: float,
	lost_health: float,
	applied_knockback: Vector2 = Vector2.ZERO,
	did_stagger: bool = false,
	did_kill: bool = false,
) -> void:
	hit = hit_data
	damage = resolved_damage
	health_loss = lost_health
	knockback_velocity = applied_knockback
	staggered = did_stagger
	killed = did_kill
