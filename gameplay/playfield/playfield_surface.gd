@tool
class_name PlayfieldSurface
extends Resource
## Boundary と Block で共用する壁面の反発属性リソース。

@export_range(0.0, 1.0, 0.01) var restitution: float = 0.45:
	set(value):
		if is_equal_approx(restitution, value):
			return
		restitution = value
		emit_changed()

@export_range(0.0, 3600.0, 10.0, "suffix:px/s") var min_normal_speed: float = 0.0:
	set(value):
		if is_equal_approx(min_normal_speed, value):
			return
		min_normal_speed = value
		emit_changed()


## 設定値が物理計算に使用可能な範囲内にあるかを返す。
func is_valid() -> bool:
	return (
		is_finite(restitution)
		and restitution >= 0.0
		and restitution <= 1.0
		and is_finite(min_normal_speed)
		and min_normal_speed >= 0.0
	)


## 接触したボールへ表面設定に基づく単機能反発操作を適用する。
func apply_to_ball(ball: Ball, normal: Vector2) -> void:
	ball.bounce(normal, restitution)
	if min_normal_speed > 0.0:
		ball.ensure_min_normal_speed(normal, min_normal_speed)
