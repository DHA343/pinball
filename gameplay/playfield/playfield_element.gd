@tool
class_name PlayfieldElement
extends Node2D
## Playfield 直下に配置される盤面要素の共通基底クラス。

signal shape_changed

var _fatal_error: String = ""
var _warning_message: String = ""
var _built_valid: bool = false
var _last_rigid_valid: bool = true
var _watched_resources: Array[Resource] = []


func _enter_tree() -> void:
	if Engine.is_editor_hint():
		_sync_watched_resources()
		if is_node_ready():
			_last_rigid_valid = has_rigid_transform()
			_rebuild(false)


func _ready() -> void:
	if Engine.is_editor_hint():
		set_notify_transform(true)
		_last_rigid_valid = has_rigid_transform()
		_rebuild(false)


func _exit_tree() -> void:
	_unwatch_resources()
	if is_node_ready():
		_clear_element_data()


func _notification(what: int) -> void:
	if (
		Engine.is_editor_hint()
		and is_node_ready()
		and is_inside_tree()
		and what == NOTIFICATION_TRANSFORM_CHANGED
	):
		var rigid_valid := has_rigid_transform()
		if rigid_valid != _last_rigid_valid:
			_last_rigid_valid = rigid_valid
			update_configuration_warnings()
			shape_changed.emit()


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if not _fatal_error.is_empty():
		warnings.append(_fatal_error)
	if not _warning_message.is_empty():
		warnings.append(_warning_message)
	if not has_rigid_transform():
		warnings.append("Scale or skew is not allowed.")
	return warnings


## 衝突形状や内部幾何データを構築する。
func build() -> void:
	if Engine.is_editor_hint():
		_sync_watched_resources()
	_rebuild(not Engine.is_editor_hint())


## 構築済みの形状・設定と剛体変換が有効な状態であるかを返す。
func is_valid() -> bool:
	return _built_valid and has_rigid_transform()


## 拡大縮小やせん断を含まない剛体変換であるかを返す。
func has_rigid_transform() -> bool:
	return not is_inside_tree() or PlayfieldGeometry.has_rigid_transform(global_transform)


## 静的衝突ボディを持つ要素はその ContactBody を返し、持たない要素は null を返す。
func get_contact_body() -> ContactBody:
	return null


func _on_watched_resource_changed() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	_sync_watched_resources()
	_rebuild(false)


func _request_editor_rebuild(rewatch: bool = false) -> void:
	if not Engine.is_editor_hint() or not is_node_ready():
		return
	if rewatch:
		_sync_watched_resources()
	_rebuild(false)


func _rebuild(log_runtime_issues: bool) -> void:
	_clear_element_data()
	_fatal_error = ""
	_warning_message = ""
	if not Engine.is_editor_hint() and not has_rigid_transform():
		_fatal_error = "Scale or skew is not allowed."
	else:
		_fatal_error = _build_element()
		_built_valid = _fatal_error.is_empty()

	if log_runtime_issues:
		if not _fatal_error.is_empty():
			push_error(_fatal_error)
		elif not _warning_message.is_empty():
			push_warning(_warning_message)

	if Engine.is_editor_hint():
		update_configuration_warnings()
	shape_changed.emit()


func _clear_element_data() -> void:
	_built_valid = false
	_clear_generated()


func _sync_watched_resources() -> void:
	_unwatch_resources()
	for resource in _get_watched_resources():
		if resource != null and resource not in _watched_resources:
			resource.changed.connect(_on_watched_resource_changed)
			_watched_resources.append(resource)


func _unwatch_resources() -> void:
	for resource in _watched_resources:
		resource.changed.disconnect(_on_watched_resource_changed)
	_watched_resources.clear()


func _build_element() -> String:
	return ""


func _clear_generated() -> void:
	pass


func _get_watched_resources() -> Array[Resource]:
	return []
