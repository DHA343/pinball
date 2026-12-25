@tool
class_name Drain
extends PlayfieldElement
## 盤面の排出口・脱出口を表す非物理要素。ローカル X 軸上の線分と +Y 方向の退出法線を持つ。

signal shape_changed

@export_range(8.0, 1024.0, 1.0, "suffix:px") var width: float = 84.0:
	set(value):
		if is_equal_approx(width, value):
			return
		width = value
		if Engine.is_editor_hint() and is_node_ready():
			update_configuration_warnings()
		shape_changed.emit()


func _ready() -> void:
	if Engine.is_editor_hint():
		set_notify_transform(true)
		update_configuration_warnings()


func _notification(what: int) -> void:
	if (
		Engine.is_editor_hint()
		and is_node_ready()
		and is_inside_tree()
		and what == NOTIFICATION_TRANSFORM_CHANGED
	):
		update_configuration_warnings()


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if is_inside_tree() and not PlayfieldGeometry.has_rigid_transform(global_transform):
		warnings.append("Scale or skew is not allowed.")
	if not is_finite(width) or width <= PlayfieldGeometry.EPSILON:
		warnings.append("Width must be positive.")
	return warnings


## パラメータと剛体変換を検証する。
func build() -> void:
	if Engine.is_editor_hint():
		update_configuration_warnings()
		return
	if is_inside_tree() and not PlayfieldGeometry.has_rigid_transform(global_transform):
		push_error("Scale or skew is not allowed on Drain.")
	if not is_finite(width) or width <= PlayfieldGeometry.EPSILON:
		push_error("Drain width must be positive.")


## 幅と剛体変換が有効であるかを返す。
func is_valid() -> bool:
	if not is_finite(width) or width <= PlayfieldGeometry.EPSILON:
		return false
	return not is_inside_tree() or PlayfieldGeometry.has_rigid_transform(global_transform)


## ワールド座標系の開口線分 [start, end] を返す。
func get_world_segment() -> PackedVector2Array:
	var half := width * 0.5
	return PackedVector2Array(
		[
			global_transform * Vector2(-half, 0.0),
			global_transform * Vector2(half, 0.0),
		]
	)


## ワールド座標系の正規化済み退出法線（ローカル +Y 方向）を返す。
func get_world_outward_normal() -> Vector2:
	return global_transform.basis_xform(Vector2.DOWN).normalized()


## ワールド線分 start -> end が開口線分を内側から外側（退出法線側）へ横切ったかを判定する。
func crosses_segment(start: Vector2, end: Vector2) -> bool:
	if not is_valid():
		return false
	var segment := get_world_segment()
	var seg_start := segment[0]
	var seg_end := segment[1]
	var outward := get_world_outward_normal()
	var before := (start - seg_start).dot(outward)
	var after := (end - seg_start).dot(outward)
	if before > 0.0 or after <= 0.0:
		return false
	var point := start.lerp(end, -before / (after - before))
	var along := (point - seg_start).dot(seg_end - seg_start)
	return along >= 0.0 and along <= seg_start.distance_squared_to(seg_end)
