@tool
class_name FlipperConfig
extends Resource
## Flipper 間で共有する形状・動作・物理設定リソース。

@export_group("Shape")
@export_range(24.0, 320.0, 1.0, "suffix:px") var length: float = 96.0:
	set(value):
		if is_equal_approx(length, value):
			return
		length = value
		emit_changed()

@export_range(4.0, 80.0, 1.0, "suffix:px") var root_diameter: float = 36.0:
	set(value):
		if is_equal_approx(root_diameter, value):
			return
		root_diameter = value
		emit_changed()

@export_range(4.0, 64.0, 1.0, "suffix:px") var tip_diameter: float = 18.0:
	set(value):
		if is_equal_approx(tip_diameter, value):
			return
		tip_diameter = value
		emit_changed()

@export_group("Motion")
@export_range(0.0, 110.0, 1.0, "suffix:°") var travel: float = 45.0:
	set(value):
		if is_equal_approx(travel, value):
			return
		travel = value
		emit_changed()

@export_range(90.0, 1440.0, 10.0, "suffix:°/s") var angular_speed: float = 600.0:
	set(value):
		if is_equal_approx(angular_speed, value):
			return
		angular_speed = value
		emit_changed()

@export_group("Physics")
@export_range(0.0, 1.0, 0.01) var restitution: float = 0.5:
	set(value):
		if is_equal_approx(restitution, value):
			return
		restitution = value
		emit_changed()


## 設定値が物理・形状計算に使用可能な範囲内にあるかを返す。
func is_valid() -> bool:
	return (
		is_finite(length)
		and length > 0.0
		and is_finite(root_diameter)
		and root_diameter > 0.0
		and is_finite(tip_diameter)
		and tip_diameter > 0.0
		and is_finite(travel)
		and travel >= 0.0
		and is_finite(angular_speed)
		and angular_speed > 0.0
		and is_finite(restitution)
		and restitution >= 0.0
		and restitution <= 1.0
	)
