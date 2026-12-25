@tool
class_name Hurtbox
extends Area2D

var active: bool = true
var trackable: bool = true
var receiver: Callable

@onready var collision: CollisionShape2D = $CollisionShape2D


func is_active() -> bool:
	return active and is_instance_valid(collision) and not collision.disabled


func is_trackable() -> bool:
	return is_active() and trackable


func get_target_position() -> Vector2:
	if is_instance_valid(collision):
		return collision.global_position
	return global_position


func set_collision_disabled(disabled: bool) -> void:
	if is_instance_valid(collision):
		collision.set_deferred("disabled", disabled)


func receive_hit(hit: HitData) -> bool:
	return is_active() and receiver.is_valid() and receiver.call(hit)
