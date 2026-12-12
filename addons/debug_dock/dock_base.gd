@tool
extends EditorDock

signal state_changed

const Debugger = preload("debugger.gd")

@export var session_selector: OptionButton

var debugger: Debugger
var _session_ids: Array[int] = []
var _session_id: int = -1


func _ready() -> void:
	if debugger == null:
		return
	if session_selector != null:
		session_selector.item_selected.connect(_on_session_selected)
	debugger.changed.connect(_refresh)
	_refresh()


func send(command: String, data: Array = []) -> void:
	debugger.send(_session_id, command, data)


func get_state() -> Dictionary:
	return debugger.get_state(_session_id)


func has_session() -> bool:
	return _session_id >= 0


func _before_session_change() -> void:
	pass


func _on_session_selected(index: int) -> void:
	_before_session_change()
	_session_id = session_selector.get_item_id(index)
	_refresh()


func _refresh() -> void:
	var session_ids := debugger.get_active_session_ids()
	if session_ids != _session_ids:
		_session_ids = session_ids
		if _session_id not in _session_ids:
			_session_id = -1 if _session_ids.is_empty() else _session_ids.front()
		if session_selector != null:
			_update_sessions()
	state_changed.emit()


func _update_sessions() -> void:
	session_selector.clear()
	for session_id: int in _session_ids:
		session_selector.add_item("実行 %d" % (session_id + 1), session_id)
	var index := session_selector.get_item_index(_session_id) if has_session() else -1
	session_selector.select(index)
	session_selector.visible = _session_ids.size() > 1
