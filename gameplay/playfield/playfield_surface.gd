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


## この表面設定に対応する BOUNCE の ContactResponse を生成して返す。
func create_contact_response() -> ContactResponse:
	var response := ContactResponse.new()
	response.mode = ContactResponse.Mode.BOUNCE
	response.restitution = restitution
	response.min_normal_speed = min_normal_speed
	return response
