@tool
class_name PlayfieldSurface
extends Resource
## Boundary・Block・Lane で共用する壁面の反発属性リソース。

@export_range(0.0, 1.0, 0.01) var restitution: float = 0.45:
	set(value):
		if is_equal_approx(restitution, value):
			return
		restitution = value
		emit_changed()


## 設定値が物理計算に使用可能な範囲内にあるかを返す。
func is_valid() -> bool:
	return is_finite(restitution) and restitution >= 0.0 and restitution <= 1.0
