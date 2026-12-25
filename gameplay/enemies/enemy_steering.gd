class_name EnemySteering
extends Node

var _enemy: Enemy
var _context: EnemyContext


func configure(enemy: Enemy, context: EnemyContext) -> void:
	_enemy = enemy
	_context = context
	reset()


func reset() -> void:
	pass


func compute_desired_velocity(_delta: float) -> Vector2:
	return Vector2.ZERO


func get_max_speed() -> float:
	return 0.0


func on_staggered() -> void:
	pass
