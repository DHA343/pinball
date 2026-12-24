class_name BallWaypoint
extends RefCounted
## 1物理ステップ内の移動経路を構成するワールド座標と時刻比率（0.0〜1.0）。

var position: Vector2
var time_ratio: float


func _init(world_position: Vector2, ratio: float) -> void:
	position = world_position
	time_ratio = ratio
