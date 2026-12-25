class_name Health
extends Node

signal health_changed(current: float, maximum: float)
signal depleted

@export_range(1.0, 10000.0, 1.0) var max_health: float = 100.0

var current_health: float = 100.0


func _ready() -> void:
	reset()


func reset() -> void:
	current_health = max_health
	health_changed.emit(current_health, max_health)


func get_ratio() -> float:
	if max_health <= 0.0:
		return 0.0
	return clampf(current_health / max_health, 0.0, 1.0)


func is_depleted() -> bool:
	return current_health <= 0.0


func apply_damage(amount: float) -> float:
	var clamped := maxf(amount, 0.0)
	if clamped <= 0.0 or is_depleted():
		return 0.0
	var previous := current_health
	current_health = maxf(0.0, current_health - clamped)
	var loss := previous - current_health
	health_changed.emit(current_health, max_health)
	if current_health <= 0.0:
		depleted.emit()
	return loss
