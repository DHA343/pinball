extends "res://addons/debug_dock/runtime.gd"

const Commands = preload("debug_commands.gd")
const CollisionOverlay = preload("debug_collision_overlay.gd")

@export var collision_overlay: CollisionOverlay
@export var enemy_spawner: EnemySpawner
@export var perspective_view: PerspectiveView

var _placing_enemy: bool = false
var _buttons_to_release: int = 0


func _ready() -> void:
	if not OS.is_debug_build():
		queue_free()
		return
	set_process_input(false)
	super._ready()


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
		if is_left and is_instance_valid(enemy_spawner):
			var world_point := _screen_to_world(click.position)
			if world_point.is_finite():
				enemy_spawner.spawn_at(world_point)
		else:
			_set_enemy_placement(false)
			send_state()
	elif (_buttons_to_release & button_mask) != 0:
		get_viewport().set_input_as_handled()
		_buttons_to_release &= ~button_mask
		set_process_input(_placing_enemy or _buttons_to_release != 0)


func _get_state() -> Dictionary:
	var has_overlay := is_instance_valid(collision_overlay)
	var has_spawner := is_instance_valid(enemy_spawner) and enemy_spawner.has_enabled_entries()
	return {
		"can_show_collision": has_overlay,
		"can_spawn_enemy": has_spawner,
		"collision_mode":
		collision_overlay.get_display_mode() if has_overlay else Commands.CollisionMode.NORMAL,
		"placing_enemy": _placing_enemy,
	}


func _receive(command: String, data: Array) -> bool:
	match command:
		Commands.SET_COLLISION_MODE:
			if is_instance_valid(collision_overlay) and data.size() == 1 and data[0] is int:
				var mode: int = data[0]
				if Commands.CollisionMode.values().has(mode):
					collision_overlay.set_display_mode(mode as Commands.CollisionMode)
		Commands.SET_ENEMY_PLACEMENT:
			if data.size() == 1 and data[0] is bool:
				_set_enemy_placement(data[0])
		_:
			return false
	return true


func _reset() -> void:
	if is_instance_valid(collision_overlay):
		collision_overlay.set_display_mode(Commands.CollisionMode.NORMAL)
	_set_enemy_placement(false)


func _set_enemy_placement(enabled: bool) -> void:
	_placing_enemy = enabled and is_instance_valid(enemy_spawner)
	set_process_input(_placing_enemy or _buttons_to_release != 0)


func _screen_to_world(screen_position: Vector2) -> Vector2:
	if is_instance_valid(perspective_view):
		return perspective_view.unproject_screen_to_world(screen_position)
	return get_viewport().canvas_transform.affine_inverse() * screen_position
