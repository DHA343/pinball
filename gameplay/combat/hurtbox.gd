@tool
class_name Hurtbox
extends Area2D

var receiver: Callable

@onready var collision: CollisionShape2D = $CollisionShape2D


func receive_hit(hit: HitData) -> bool:
	return not collision.disabled and receiver.is_valid() and receiver.call(hit)
