extends Node2D
## ShotPrediction が算出したフリッパー打球の初速方向をガイド線として描画する。

const GUIDE_LENGTH: float = 270.0
const GUIDE_COLOR: Color = Color(0.6, 0.8, 0.85)
const GUIDE_WIDTH: float = 3.0

var _prediction: ShotPrediction = ShotPrediction.new()
var _origin: Vector2 = Vector2.ZERO
var _shot_velocity: Vector2 = Vector2.ZERO


func _draw() -> void:
	if _shot_velocity == Vector2.ZERO:
		return
	var start := to_local(_origin)
	var end := to_local(_origin + _shot_velocity.normalized() * GUIDE_LENGTH)
	draw_line(start, end, GUIDE_COLOR, GUIDE_WIDTH)


## 現在フレームの予測結果を更新して再描画を予約する。
func advance(ball: Ball, flippers: Array[Flipper], substeps: int = 2) -> void:
	_origin = ball.global_position
	_shot_velocity = predict_shot(ball, flippers, substeps)
	queue_redraw()


## フリッパー打球の予測初速ベクトルを返す。
func predict_shot(ball: Ball, flippers: Array[Flipper], substeps: int = 2) -> Vector2:
	return _prediction.predict(ball, flippers, substeps)
