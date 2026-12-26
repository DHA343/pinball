@tool
extends Node2D
## Ball の補間座標・経由点列・状態イベントを購読して見た目と軌跡を更新する Visual 子ノード。

const BallSphere = preload("res://gameplay/balls/ball_sphere.gd")
const BallOutline = preload("res://gameplay/balls/ball_outline.gd")
const BallTrail = preload("res://gameplay/balls/ball_trail.gd")
const SHADOW_OFFSET_Y: float = 4.0

## 輪郭色。軌跡にグラデーションがある場合、実行時はその先頭色と同期する。
@export var aura_color: Color = Color(0.38431373, 0.92941177, 0.8627451, 1.0):
	set(value):
		aura_color = value
		if _outline != null:
			_outline.tint = value

var _ball: Ball

@onready var _shadow: DropShadow = $DropShadow
@onready var _outline: BallOutline = $Outline
@onready var _sphere: BallSphere = $Sphere
@onready var _trail: BallTrail = $Trail


func _enter_tree() -> void:
	_ball = get_parent() as Ball
	if _ball == null:
		return
	_ball.shape_changed.connect(_on_ball_shape_changed)
	if Engine.is_editor_hint():
		return
	_ball.step_completed.connect(_on_ball_step_completed)
	_ball.repositioned.connect(_on_ball_repositioned)
	_ball.despawned.connect(_on_ball_despawned)
	_ball.highlight_changed.connect(_on_ball_highlight_changed)


func _ready() -> void:
	var is_runtime := not Engine.is_editor_hint()
	set_process(is_runtime)
	_outline.tint = aura_color
	if is_runtime:
		position = Vector2.ZERO
		_trail.head_position_provider = _get_interpolated_ball_position
		_trail.head_color_changed.connect(_on_trail_head_color_changed)
		_trail.sync_head_color()
	_sync_from_ball()


func _process(_delta: float) -> void:
	if _ball == null:
		return
	global_position = _ball.get_interpolated_position()
	_trail.z_index = _ball.z_index - 1


func _exit_tree() -> void:
	if _ball != null:
		_ball.shape_changed.disconnect(_on_ball_shape_changed)
		if not Engine.is_editor_hint():
			_ball.step_completed.disconnect(_on_ball_step_completed)
			_ball.repositioned.disconnect(_on_ball_repositioned)
			_ball.despawned.disconnect(_on_ball_despawned)
			_ball.highlight_changed.disconnect(_on_ball_highlight_changed)
	_ball = null


func _on_ball_shape_changed() -> void:
	_sync_from_ball()


func _on_ball_step_completed(frame_delta: float) -> void:
	var waypoints := _ball.get_waypoints()
	_sphere.record_waypoints(waypoints, frame_delta)
	_trail.record_step(waypoints, frame_delta)


func _on_ball_repositioned() -> void:
	global_position = _ball.get_interpolated_position()
	_set_body_visible(true)
	_sphere.reset_roll()
	_trail.clear()


func _on_ball_despawned() -> void:
	_set_body_visible(false)
	_trail.begin_despawn()


func _on_ball_highlight_changed(active: bool) -> void:
	_sphere.set_highlight_active(active)


func _on_trail_head_color_changed(head_color: Color) -> void:
	_outline.tint = head_color


func _get_interpolated_ball_position() -> Vector2:
	return _ball.get_interpolated_position() if _ball != null else global_position


func _set_body_visible(show_body: bool) -> void:
	_shadow.visible = show_body
	_outline.visible = show_body
	_sphere.visible = show_body


func _sync_from_ball() -> void:
	if _ball == null or not is_node_ready():
		return
	var r := _ball.radius
	# 非保存スクリプト変数のみ同期し、エディタ上で保存対象プロパティ（position / DropShadow.size 等）は書き換えない。
	_outline.radius = r
	_sphere.radius = r
	if not Engine.is_editor_hint():
		_shadow.position = Vector2(0.0, r + SHADOW_OFFSET_Y)
		_shadow.size = Vector2(1.5, 0.6) * r
		_trail.radius = r
