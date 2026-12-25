extends "res://addons/debug_dock/runtime.gd"

const Commands = preload("debug_commands.gd")
const CollisionOverlay = preload("debug_collision_overlay.gd")
const EnemyPlacement = preload("debug_enemy_placement.gd")

var _placement: EnemyPlacement
var _overlay: CollisionOverlay


func _ready() -> void:
	super._ready()
	_placement = EnemyPlacement.new()
	_placement.name = &"DebugEnemyPlacement"
	_placement.placement_finished.connect(send_state)
	# 盤面より先に入力を受け取れるよう Viewport の末尾に置く。
	_attach_placement.call_deferred()


func _exit_tree() -> void:
	if is_instance_valid(_placement):
		_placement.queue_free()
	super._exit_tree()


func _get_state() -> Dictionary:
	return {
		"can_show_collision": _overlay != null,
		"can_spawn_enemy": _placement.spawner != null and _placement.spawner.has_enabled_entries(),
		"collision_mode":
		_overlay.get_display_mode() if _overlay else Commands.CollisionMode.NORMAL,
		"placing_enemy": _placement.is_placing_enemy(),
	}


func _receive(command: String, data: Array) -> bool:
	match command:
		Commands.SET_COLLISION_MODE:
			if _overlay != null and data.size() == 1 and data[0] is int:
				var mode: int = data[0]
				if Commands.CollisionMode.values().has(mode):
					_overlay.set_display_mode(mode as Commands.CollisionMode)
		Commands.SET_ENEMY_PLACEMENT:
			if _placement.is_inside_tree() and data.size() == 1 and data[0] is bool:
				_placement.set_enemy_placement(data[0])
		_:
			return false
	return true


func _reset() -> void:
	if _overlay != null:
		_overlay.set_display_mode(Commands.CollisionMode.NORMAL)
	_placement.set_enemy_placement(false)


func _attach_placement() -> void:
	get_viewport().add_child(_placement, false, Node.INTERNAL_MODE_BACK)
	get_tree().scene_changed.connect(_connect_scene)
	_connect_scene()


func _connect_scene() -> void:
	var scene := get_tree().current_scene
	if scene != null:
		_placement.spawner = scene.get_node_or_null(^"EnemySpawner") as EnemySpawner
		if _placement.spawner != null:
			_watch_exit(_placement.spawner, _on_spawner_exiting)
		_overlay = scene.get_node_or_null(^"CollisionOverlay") as CollisionOverlay
		if _overlay != null:
			_watch_exit(_overlay, _on_overlay_exiting)
	send_state()


func _watch_exit(target: Node, callback: Callable) -> void:
	# 初回の接続と scene_changed が同じシーンを指す場合がある。
	if not target.tree_exiting.is_connected(callback):
		target.tree_exiting.connect(callback, CONNECT_ONE_SHOT)


func _on_spawner_exiting() -> void:
	_placement.set_enemy_placement(false)
	_placement.spawner = null
	send_state()


func _on_overlay_exiting() -> void:
	_overlay = null
	send_state()
