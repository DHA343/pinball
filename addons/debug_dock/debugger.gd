@tool
extends EditorDebuggerPlugin

signal changed

const Protocol = preload("protocol.gd")

var _sessions: Dictionary[int, Dictionary] = {}


func _setup_session(session_id: int) -> void:
	var session := get_session(session_id)
	session.started.connect(_on_session_started.bind(session_id))
	session.stopped.connect(_on_session_stopped.bind(session_id))
	if session.is_active():
		_on_session_started(session_id)


func _has_capture(capture: String) -> bool:
	return capture == Protocol.CAPTURE


func _capture(message: String, data: Array, session_id: int) -> bool:
	if message != Protocol.message(Protocol.STATE):
		return false
	if _sessions.has(session_id) and data.size() == 1 and data[0] is Dictionary:
		_sessions[session_id] = data[0]
		changed.emit()
	return true


func get_active_session_ids() -> Array[int]:
	return _sessions.keys()


func get_state(session_id: int) -> Dictionary:
	return _sessions.get(session_id, {})


func send(session_id: int, command: String, data: Array = []) -> void:
	if _sessions.has(session_id):
		var session := get_session(session_id)
		if session.is_active():
			session.send_message(Protocol.message(command), data)


func _on_session_started(session_id: int) -> void:
	_sessions[session_id] = {}
	send(session_id, Protocol.GET_STATE)
	changed.emit()


func _on_session_stopped(session_id: int) -> void:
	_sessions.erase(session_id)
	changed.emit()
