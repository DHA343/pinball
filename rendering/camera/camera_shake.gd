extends Node

signal requested(strength: float)


func request(strength: float) -> void:
	if is_nan(strength):
		return
	strength = clampf(strength, 0.0, 1.0)
	if strength > 0.0:
		requested.emit(strength)
