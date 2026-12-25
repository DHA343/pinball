@tool
class_name Bumper
extends PlayfieldElement
## 円形衝突形状と最小法線反発速度を保証する反発要素。

signal hit(point: Vector2)
signal shape_changed

@export_group("Shape")
@export_range(4.0, 120.0, 1.0, "suffix:px") var radius: float = 22.0:
	set(value):
		if is_equal_approx(radius, value):
			return
		radius = value
		if Engine.is_editor_hint() and is_node_ready():
			_sync_shape(false)

@export_group("Physics")
@export_range(0.0, 3600.0, 10.0, "suffix:px/s") var min_rebound_speed: float = 1000.0:
	set(value):
		if is_equal_approx(min_rebound_speed, value):
			return
		min_rebound_speed = value
		if Engine.is_editor_hint() and is_node_ready():
			_sync_shape(false)


func _ready() -> void:
	var body := _get_body()
	if is_instance_valid(body) and not body.contacted.is_connected(_on_body_contacted):
		body.contacted.connect(_on_body_contacted)
	if Engine.is_editor_hint():
		set_notify_transform(true)
		_sync_shape(false)


func _exit_tree() -> void:
	var body := _get_body()
	if is_instance_valid(body):
		if body.contacted.is_connected(_on_body_contacted):
			body.contacted.disconnect(_on_body_contacted)
		body.clear_shapes()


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
	if not is_finite(radius) or radius <= 0.0:
		warnings.append("Radius must be positive.")
	if not is_finite(min_rebound_speed) or min_rebound_speed < 0.0:
		warnings.append("Minimum rebound speed must be non-negative.")
	return warnings


## 非保存の円形衝突形状と接触応答を構築する。
func build() -> void:
	_sync_shape(not Engine.is_editor_hint())


## パラメータと剛体変換が有効であるかを返す。
func is_valid() -> bool:
	if not is_finite(radius) or radius <= 0.0:
		return false
	if not is_finite(min_rebound_speed) or min_rebound_speed < 0.0:
		return false
	return not is_inside_tree() or PlayfieldGeometry.has_rigid_transform(global_transform)


func _on_body_contacted(point: Vector2) -> void:
	hit.emit(point)


func _get_body() -> ContactBody:
	return get_node_or_null("Body") as ContactBody


func _sync_shape(log_runtime_issues: bool) -> void:
	var body := _get_body()
	if is_instance_valid(body):
		body.clear_shapes()

	var valid := is_valid()
	if log_runtime_issues and not valid:
		if is_inside_tree() and not PlayfieldGeometry.has_rigid_transform(global_transform):
			push_error("Scale or skew is not allowed on Bumper.")
		if not is_finite(radius) or radius <= 0.0:
			push_error("Bumper radius must be positive.")
		if not is_finite(min_rebound_speed) or min_rebound_speed < 0.0:
			push_error("Bumper min_rebound_speed must be non-negative.")
	elif valid and is_instance_valid(body):
		var circle := CircleShape2D.new()
		circle.radius = radius
		var response := ContactResponse.new()
		response.mode = ContactResponse.Mode.BOUNCE
		response.restitution = 1.0
		response.min_normal_speed = min_rebound_speed
		body.register_shape(circle, response)

	if Engine.is_editor_hint():
		update_configuration_warnings()
	shape_changed.emit()
