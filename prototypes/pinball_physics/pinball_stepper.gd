## 入力を読み取り、フリッパー計画 → ボール移動 → フリッパー確定の3段階を自律進行する。
extends Node

const BallScript = preload("ball.gd")
const FlipperScript = preload("flipper.gd")

@export var ball: AnimatableBody2D

var _ball: BallScript
var _flippers: Array[FlipperScript] = []


func _ready() -> void:
	_ball = ball as BallScript
	assert(_ball != null, "ball must be assigned and use ball.gd.")


func _physics_process(delta: float) -> void:
	var left_pressed := Input.is_action_pressed(&"pinball_left")
	var right_pressed := Input.is_action_pressed(&"pinball_right")

	for flipper in _flippers:
		var pressed := (
			left_pressed if flipper.side == FlipperScript.FlipperSide.LEFT else right_pressed
		)
		flipper.plan_step(pressed, delta)

	if _ball.is_active():
		_ball.step_physics(delta, _flippers)

	for flipper in _flippers:
		flipper.commit_step()


## 進行対象の盤面ノードから配下のフリッパー一覧を更新する。
func set_playfield(playfield: Node) -> void:
	_flippers.clear()
	if playfield == null:
		return

	_collect_flippers(playfield)


func _collect_flippers(root: Node) -> void:
	for child in root.get_children():
		if child is FlipperScript:
			_flippers.append(child as FlipperScript)
		else:
			_collect_flippers(child)
