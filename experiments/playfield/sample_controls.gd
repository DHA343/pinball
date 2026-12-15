extends Node

const Flipper = preload("res://experiments/playfield/flippers/flipper.gd")

@onready var _field: Playfield = get_parent()


func _ready() -> void:
	if get_tree().current_scene != _field:
		set_physics_process(false)
		return
	var camera := Camera2D.new()
	camera.process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS
	camera.position.y = -40.0
	add_child(camera)


func _physics_process(delta: float) -> void:
	var left := Input.is_action_pressed(&"pinball_left")
	var right := Input.is_action_pressed(&"pinball_right")
	for item in _field.get_flippers():
		item.advance(delta, left if item.input_side == Flipper.InputSide.LEFT else right)
