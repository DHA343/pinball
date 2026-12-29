class_name EnemySteering
extends Node

var _enemy: Enemy
var _target: Node2D


func configure(enemy: Enemy, target: Node2D = null) -> void:
	_enemy = enemy
	_target = target
	reset()


func reset() -> void:
	pass


func compute_desired_velocity(_delta: float) -> Vector2:
	return Vector2.ZERO


func get_max_speed() -> float:
	return 0.0
