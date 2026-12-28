class_name ProjectileSteering
extends Node
## Projectile の操舵と軌道制御を担うコンポーネントの基底。

var _projectile: Projectile


func configure(projectile: Projectile) -> void:
	_projectile = projectile


func start(_initial_velocity: Vector2) -> void:
	pass


func step(_delta: float, velocity: Vector2) -> Vector2:
	return velocity


func on_hit(_hurtbox: Hurtbox) -> void:
	pass
