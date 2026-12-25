@tool
class_name FlipperConfig
extends Resource
## Flipper 間で共有する形状・動作・物理・打球設定リソース。

enum ShotMode {
	PHYSICS,
	CUSTOM,
}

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

@export_range(90.0, 1440.0, 10.0, "suffix:°/s") var raise_speed: float = 720.0:
	set(value):
		if is_equal_approx(raise_speed, value):
			return
		raise_speed = value
		emit_changed()

@export_range(90.0, 1440.0, 10.0, "suffix:°/s") var return_speed: float = 420.0:
	set(value):
		if is_equal_approx(return_speed, value):
			return
		return_speed = value
		emit_changed()

@export_group("Physics")
@export_range(0.0, 1.0, 0.01) var restitution: float = 0.5:
	set(value):
		if is_equal_approx(restitution, value):
			return
		restitution = value
		emit_changed()

@export_group("Shot")
## CUSTOM では上昇打球時の速度と打ち出し角度を根元〜先端の比率で補間して上書きする。
@export var shot_mode: ShotMode = ShotMode.PHYSICS:
	set(value):
		if shot_mode == value:
			return
		shot_mode = value
		emit_changed()

@export_range(0.0, 4800.0, 10.0, "suffix:px/s") var root_speed: float = 1400.0:
	set(value):
		if is_equal_approx(root_speed, value):
			return
		root_speed = value
		emit_changed()

@export_range(0.0, 4800.0, 10.0, "suffix:px/s") var tip_speed: float = 2600.0:
	set(value):
		if is_equal_approx(tip_speed, value):
			return
		tip_speed = value
		emit_changed()

## 打面法線からの角度補正。正の値で先端側へ傾ける。
@export_range(-180.0, 180.0, 0.1, "suffix:°") var root_offset: float = -12.0:
	set(value):
		if is_equal_approx(root_offset, value):
			return
		root_offset = value
		emit_changed()

## 打面法線からの角度補正。正の値で先端側へ傾ける。
@export_range(-180.0, 180.0, 0.1, "suffix:°") var tip_offset: float = 12.0:
	set(value):
		if is_equal_approx(tip_offset, value):
			return
		tip_offset = value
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
		and is_finite(raise_speed)
		and raise_speed >= 0.0
		and is_finite(return_speed)
		and return_speed >= 0.0
		and is_finite(restitution)
		and restitution >= 0.0
		and restitution <= 1.0
		and is_finite(root_speed)
		and root_speed >= 0.0
		and is_finite(tip_speed)
		and tip_speed >= 0.0
		and is_finite(root_offset)
		and is_finite(tip_offset)
	)
