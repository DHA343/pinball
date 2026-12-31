class_name PinballStepper
extends Node
## 入力を読み取り、フリッパー計画 → ボール移動 → フリッパー確定の3段階を自律進行する。

@export var ball: Ball
@export var playfield: Playfield

var _flippers: Array[Flipper] = []


func _ready() -> void:
	assert(ball != null, "ball must be assigned.")
	if playfield != null:
		if playfield.is_node_ready():
			set_playfield(playfield)
		else:
			playfield.ready.connect(_on_playfield_ready, CONNECT_ONE_SHOT)


func _physics_process(delta: float) -> void:
	if delta <= 0.0:
		return

	var left_pressed := Input.is_action_pressed(&"pinball_left")
	var right_pressed := Input.is_action_pressed(&"pinball_right")

	for flipper in _flippers:
		var pressed := (
			left_pressed if flipper.input_side == Flipper.InputSide.LEFT else right_pressed
		)
		flipper.plan_step(pressed, delta)

	if ball.is_active():
		ball.step_physics(delta, _flippers)

	for flipper in _flippers:
		flipper.commit_step()


## 進行対象の盤面から有効なフリッパー一覧を更新する。
func set_playfield(target_playfield: Playfield) -> void:
	playfield = target_playfield
	_flippers.clear()
	if playfield == null:
		return

	for element in playfield.get_elements():
		if element is Flipper:
			_flippers.append(element as Flipper)


func _on_playfield_ready() -> void:
	set_playfield(playfield)
