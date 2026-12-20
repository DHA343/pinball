@tool
extends "res://addons/debug_dock/dock_base.gd"

const Commands = preload("res://debug/debug_commands.gd")

var _placing_enemy: bool = false

@onready var _collision_mode: OptionButton = $Controls/CollisionMode
@onready var _placement: Button = $Controls/Placement
@onready var _status: Label = $Controls/Status


func _ready() -> void:
	_collision_mode.add_item("通常", Commands.CollisionMode.NORMAL)
	_collision_mode.add_item("重ね表示", Commands.CollisionMode.OVERLAY)
	_collision_mode.add_item("判定のみ", Commands.CollisionMode.COLLISION_ONLY)
	_collision_mode.item_selected.connect(_on_collision_mode_selected)
	_placement.pressed.connect(_on_placement_pressed)
	state_changed.connect(_on_state_changed)
	super._ready()


func _before_session_change() -> void:
	send(Commands.SET_ENEMY_PLACEMENT, [false])


func _on_collision_mode_selected(index: int) -> void:
	send(Commands.SET_COLLISION_MODE, [_collision_mode.get_item_id(index)])


func _on_placement_pressed() -> void:
	send(Commands.SET_ENEMY_PLACEMENT, [not _placing_enemy])


func _on_state_changed() -> void:
	var state := get_state()
	_placing_enemy = state.get("placing_enemy", false)
	var mode: int = state.get("collision_mode", Commands.CollisionMode.NORMAL)
	_collision_mode.select(_collision_mode.get_item_index(mode))
	_collision_mode.disabled = not state.get("can_show_collision", false)
	_placement.disabled = not state.get("can_spawn_enemy", false)
	_placement.text = "配置を終了" if _placing_enemy else "敵を配置"

	_status.visible = _placing_enemy or (_collision_mode.disabled and _placement.disabled)
	if _placing_enemy:
		_status.text = "ゲーム画面で左クリックして配置、右クリックして終了"
	elif not has_session():
		_status.text = "ゲームを実行すると操作できる"
	elif state.is_empty():
		_status.text = "ゲームの接続待ち"
	else:
		_status.text = "デバッグ操作を提供する対象がない"
