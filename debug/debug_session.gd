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
	_disconnect_scene_targets()
	var tree := get_tree()
	if tree != null and tree.scene_changed.is_connected(_connect_scene):
		tree.scene_changed.disconnect(_connect_scene)
	if is_instance_valid(_placement):
		_placement.queue_free()
	super._exit_tree()


func _get_state() -> Dictionary:
	var has_overlay := is_instance_valid(_overlay)
	var has_spawner := (
		is_instance_valid(_placement)
		and is_instance_valid(_placement.spawner)
		and _placement.spawner.has_enabled_entries()
	)
	return {
		"can_show_collision": has_overlay,
		"can_spawn_enemy": has_spawner,
		"collision_mode":
		_overlay.get_display_mode() if has_overlay else Commands.CollisionMode.NORMAL,
		"placing_enemy": is_instance_valid(_placement) and _placement.is_placing_enemy(),
	}


func _receive(command: String, data: Array) -> bool:
	match command:
		Commands.SET_COLLISION_MODE:
			if is_instance_valid(_overlay) and data.size() == 1 and data[0] is int:
				var mode: int = data[0]
				if Commands.CollisionMode.values().has(mode):
					_overlay.set_display_mode(mode as Commands.CollisionMode)
		Commands.SET_ENEMY_PLACEMENT:
			if (
				is_instance_valid(_placement)
				and _placement.is_inside_tree()
				and data.size() == 1
				and data[0] is bool
			):
				_placement.set_enemy_placement(data[0])
		_:
			return false
	return true


func _reset() -> void:
	if is_instance_valid(_overlay):
		_overlay.set_display_mode(Commands.CollisionMode.NORMAL)
	if is_instance_valid(_placement):
		_placement.set_enemy_placement(false)


func _on_spawner_exiting() -> void:
	if is_instance_valid(_placement):
		_placement.set_enemy_placement(false)
		_placement.spawner = null
	send_state()


func _on_overlay_exiting() -> void:
	_overlay = null
	send_state()


func _attach_placement() -> void:
	if not is_inside_tree() or not is_instance_valid(_placement):
		return
	get_viewport().add_child(_placement, false, Node.INTERNAL_MODE_BACK)
	get_tree().scene_changed.connect(_connect_scene)
	_connect_scene()


func _connect_scene() -> void:
	_disconnect_scene_targets()
	if is_instance_valid(_placement):
		_placement.set_enemy_placement(false)
		_placement.spawner = null
	_overlay = null
	var tree := get_tree()
	var scene := tree.current_scene if tree != null else null
	if scene != null:
		if is_instance_valid(_placement):
			_placement.spawner = scene.get_node_or_null(^"EnemySpawner") as EnemySpawner
			if is_instance_valid(_placement.spawner):
				_watch_exit(_placement.spawner, _on_spawner_exiting)
		_overlay = scene.get_node_or_null(^"CollisionOverlay") as CollisionOverlay
		if is_instance_valid(_overlay):
			_watch_exit(_overlay, _on_overlay_exiting)
	send_state()


func _disconnect_scene_targets() -> void:
	if is_instance_valid(_placement) and is_instance_valid(_placement.spawner):
		if _placement.spawner.tree_exiting.is_connected(_on_spawner_exiting):
			_placement.spawner.tree_exiting.disconnect(_on_spawner_exiting)
	if is_instance_valid(_overlay):
		if _overlay.tree_exiting.is_connected(_on_overlay_exiting):
			_overlay.tree_exiting.disconnect(_on_overlay_exiting)


func _watch_exit(target: Node, callback: Callable) -> void:
	# 初回の接続と scene_changed が同じシーンを指す場合がある。
	if not target.tree_exiting.is_connected(callback):
		target.tree_exiting.connect(callback, CONNECT_ONE_SHOT)
