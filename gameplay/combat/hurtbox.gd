@tool
class_name Hurtbox
extends Area2D

var active: bool = true
var target: Node
var receiver: Callable

@onready var collision: CollisionShape2D = $CollisionShape2D


func is_active() -> bool:
	return active and not collision.disabled


func receive_hit(hit: HitData) -> bool:
	return is_active() and receiver.is_valid() and receiver.call(hit)
