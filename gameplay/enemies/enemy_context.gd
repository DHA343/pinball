class_name EnemyContext
extends RefCounted

var navigation: PlayfieldNavigation
var has_exit: bool = false
var exit_target: Vector2 = Vector2.ZERO


func _init(
	playfield_navigation: PlayfieldNavigation = null,
	exit_enabled: bool = false,
	exit_position: Vector2 = Vector2.ZERO,
) -> void:
	navigation = playfield_navigation
	has_exit = exit_enabled
	exit_target = exit_position
