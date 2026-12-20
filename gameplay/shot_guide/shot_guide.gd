extends Node2D

const Prediction = preload("res://gameplay/shot_guide/shot_prediction.gd")

@export var session: GameSession

var _prediction := Prediction.new()
var _shot_velocity: Vector2 = Vector2.ZERO


func _physics_process(_delta: float) -> void:
	_shot_velocity = predict_shot()
	queue_redraw()


func _draw() -> void:
	if _shot_velocity == Vector2.ZERO:
		return
	var start := to_local(session.ball.center_position)
	var end := to_local(session.ball.center_position + _shot_velocity.normalized() * 270.0)
	draw_line(start, end, Color(0.6, 0.8, 0.85), 3.0)


func predict_shot() -> Vector2:
	return _prediction.predict(session.ball, session.field.get_flippers())
