extends Node2D

signal placement_finished

var spawner: EnemySpawner
var _placing_enemy: bool = false
var _buttons_to_release: int = 0


func _ready() -> void:
	set_process_input(false)


func _input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or click.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		return
	var is_left := click.button_index == MOUSE_BUTTON_LEFT
	var button_mask := MOUSE_BUTTON_MASK_LEFT if is_left else MOUSE_BUTTON_MASK_RIGHT
	if click.pressed:
		if not _placing_enemy:
			# ウィンドウ外で解放した場合でも、次の通常クリックは押下と解放を通す。
			_buttons_to_release &= ~button_mask
			set_process_input(_buttons_to_release != 0)
			return
		_buttons_to_release |= button_mask
		get_viewport().set_input_as_handled()
		if is_left:
			if not is_instance_valid(spawner):
				set_enemy_placement(false)
				placement_finished.emit()
				return
			var world_point := get_canvas_transform().affine_inverse() * click.position
			spawner.spawn_at(world_point)
		else:
			set_enemy_placement(false)
			placement_finished.emit()
	elif (_buttons_to_release & button_mask) != 0:
		get_viewport().set_input_as_handled()
		_buttons_to_release &= ~button_mask
		set_process_input(_placing_enemy or _buttons_to_release != 0)


func is_placing_enemy() -> bool:
	return _placing_enemy


func set_enemy_placement(enabled: bool) -> void:
	_placing_enemy = enabled and is_instance_valid(spawner)
	set_process_input(_placing_enemy or _buttons_to_release != 0)
