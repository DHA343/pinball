extends Node

const Protocol = preload("protocol.gd")

var _listening: bool = false


func _ready() -> void:
	if OS.is_debug_build() and EngineDebugger.is_active():
		EngineDebugger.register_message_capture(Protocol.CAPTURE, _capture)
		_listening = true
		send_state.call_deferred()


func _exit_tree() -> void:
	if _listening:
		if EngineDebugger.is_active():
			EngineDebugger.send_message(Protocol.message(Protocol.STATE), [{}])
		EngineDebugger.unregister_message_capture(Protocol.CAPTURE)
		_listening = false


func send_state() -> void:
	if _listening and EngineDebugger.is_active():
		EngineDebugger.send_message(Protocol.message(Protocol.STATE), [_get_state()])


func _get_state() -> Dictionary:
	return {}


func _receive(_command: String, _data: Array) -> bool:
	return false


func _reset() -> void:
	pass


func _capture(command: String, data: Array) -> bool:
	match command:
		Protocol.GET_STATE:
			pass
		Protocol.RESET:
			_reset()
		_:
			if not _receive(command, data):
				return false
	send_state()
	return true
