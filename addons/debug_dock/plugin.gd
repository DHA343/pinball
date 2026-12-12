@tool
extends EditorPlugin

const Debugger = preload("debugger.gd")
const Dock = preload("dock_base.gd")
const Protocol = preload("protocol.gd")
const AUTOLOAD: String = "DebugDock"
const AUTOLOAD_SCRIPT: String = "res://addons/debug_dock/autoload.gd"
const DOCK_SETTING: String = "debug_dock/dock_scene"

var _debugger: Debugger
var _dock: Dock


func _enter_tree() -> void:
	var path: String = ProjectSettings.get_setting(DOCK_SETTING, "")
	if path.is_empty():
		return
	var scene := load(path) as PackedScene
	if scene == null or not scene.can_instantiate():
		push_error("Expected a dock scene in %s." % DOCK_SETTING)
		return
	var root := scene.instantiate()
	_dock = root as Dock
	if _dock == null:
		root.free()
		push_error("The debug dock must extend the plugin's dock script.")
		return
	_debugger = Debugger.new()
	_dock.default_slot = EditorDock.DOCK_SLOT_RIGHT_BR
	_dock.debugger = _debugger
	add_dock(_dock)
	add_debugger_plugin(_debugger)


func _exit_tree() -> void:
	if _dock == null:
		return
	for session_id: int in _debugger.get_active_session_ids():
		_debugger.send(session_id, Protocol.RESET)
	remove_debugger_plugin(_debugger)
	remove_dock(_dock)
	_dock.queue_free()
	_dock = null
	_debugger = null


func _enable_plugin() -> void:
	if not ProjectSettings.has_setting("autoload/" + AUTOLOAD):
		add_autoload_singleton(AUTOLOAD, AUTOLOAD_SCRIPT)


func _disable_plugin() -> void:
	remove_autoload_singleton(AUTOLOAD)
