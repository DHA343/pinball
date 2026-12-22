class_name HitData
extends RefCounted

enum Reaction {
	DAMAGE,
	STAGGER,
	KNOCKBACK,
}

var attacker: Node
var damage: float
var point: Vector2
var reaction: Reaction
var impulse: Vector2


func _init(
	source: Node,
	amount: float,
	contact_point: Vector2,
	effect: Reaction = Reaction.DAMAGE,
	knockback: Vector2 = Vector2.ZERO,
) -> void:
	attacker = source
	damage = amount
	point = contact_point
	reaction = effect
	impulse = knockback
