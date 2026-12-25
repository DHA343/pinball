extends Node

const Runtime = preload("runtime.gd")
const SESSION_SETTING: String = "debug_dock/session_script"


func _ready() -> void:
	if not OS.is_debug_build() or not EngineDebugger.is_active():
		return
	var path: String = ProjectSettings.get_setting(SESSION_SETTING, "")
	if path.is_empty():
		return
	var script := load(path) as GDScript
	if script == null or not script.can_instantiate():
		push_error("Expected a session script in %s." % SESSION_SETTING)
		return

	var session: Object = script.new()
	if not session is Runtime:
		if session != null and not session is RefCounted:
			session.free()
		push_error("The debug session must extend the plugin's runtime script.")
		return
	add_child(session)
