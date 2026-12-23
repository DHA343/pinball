extends Node2D

const Prediction = preload("res://gameplay/shot_guide/shot_prediction.gd")
const Flipper = preload("res://gameplay/playfield/flippers/flipper.gd")

var _prediction := Prediction.new()
var _origin: Vector2 = Vector2.ZERO
var _shot_velocity: Vector2 = Vector2.ZERO


func _draw() -> void:
	if _shot_velocity == Vector2.ZERO:
		return
	var start := to_local(_origin)
	var end := to_local(_origin + _shot_velocity.normalized() * 270.0)
	draw_line(start, end, Color(0.6, 0.8, 0.85), 3.0)


func advance(ball: Ball, flippers: Array[Flipper]) -> void:
	_origin = ball.center_position
	_shot_velocity = predict_shot(ball, flippers)
	queue_redraw()


func predict_shot(ball: Ball, flippers: Array[Flipper]) -> Vector2:
	return _prediction.predict(ball, flippers)
