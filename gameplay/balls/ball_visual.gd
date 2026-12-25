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

@onready var _shadow: DropShadow = get_node_or_null("DropShadow") as DropShadow
@onready var _outline: BallOutline = get_node_or_null("Outline") as BallOutline
@onready var _sphere: BallSphere = get_node_or_null("Sphere") as BallSphere
@onready var _trail: BallTrail = get_node_or_null("Trail") as BallTrail


func _enter_tree() -> void:
	_ball = get_parent() as Ball
	if _ball != null:
		if not _ball.shape_changed.is_connected(_on_ball_shape_changed):
			_ball.shape_changed.connect(_on_ball_shape_changed)
		if not Engine.is_editor_hint():
			if not _ball.step_completed.is_connected(_on_ball_step_completed):
				_ball.step_completed.connect(_on_ball_step_completed)
			if not _ball.repositioned.is_connected(_on_ball_repositioned):
				_ball.repositioned.connect(_on_ball_repositioned)
			if not _ball.despawned.is_connected(_on_ball_despawned):
				_ball.despawned.connect(_on_ball_despawned)


func _ready() -> void:
	var is_runtime := not Engine.is_editor_hint()
	set_process(is_runtime)
	if is_runtime:
		position = Vector2.ZERO
	if _outline != null:
		_outline.tint = aura_color
	if _trail != null and is_runtime:
		_trail.head_position_provider = _get_interpolated_ball_position
		if not _trail.head_color_changed.is_connected(_on_trail_head_color_changed):
			_trail.head_color_changed.connect(_on_trail_head_color_changed)
		_trail.sync_head_color()
	_sync_from_ball()


func _process(_delta: float) -> void:
	if _ball == null:
		return
	global_position = _ball.get_interpolated_position()
	if _trail != null:
		_trail.z_index = _ball.z_index - 1


func _exit_tree() -> void:
	if is_instance_valid(_ball):
		if _ball.shape_changed.is_connected(_on_ball_shape_changed):
			_ball.shape_changed.disconnect(_on_ball_shape_changed)
		if _ball.step_completed.is_connected(_on_ball_step_completed):
			_ball.step_completed.disconnect(_on_ball_step_completed)
		if _ball.repositioned.is_connected(_on_ball_repositioned):
			_ball.repositioned.disconnect(_on_ball_repositioned)
		if _ball.despawned.is_connected(_on_ball_despawned):
			_ball.despawned.disconnect(_on_ball_despawned)
	_ball = null


## 球体のハイライト表示状態を切り替える。
func set_highlight_active(active: bool) -> void:
	if _sphere != null:
		_sphere.set_highlight_active(active)


func _on_ball_shape_changed() -> void:
	_sync_from_ball()


func _on_ball_step_completed(frame_delta: float) -> void:
	if _ball == null:
		return
	var waypoints := _ball.get_waypoints()
	if _sphere != null:
		_sphere.record_waypoints(waypoints, frame_delta)
	if _trail != null:
		_trail.z_index = _ball.z_index - 1
		_trail.record_step(waypoints, frame_delta)


func _on_ball_repositioned() -> void:
	if _ball != null:
		global_position = _ball.get_interpolated_position()
	_set_body_visible(true)
	if _sphere != null:
		_sphere.reset_roll()
	if _trail != null:
		_trail.clear()


func _on_ball_despawned() -> void:
	_set_body_visible(false)
	if _sphere != null:
		_sphere.set_highlight_active(false)
	if _trail != null:
		_trail.begin_despawn()


func _on_trail_head_color_changed(head_color: Color) -> void:
	if not Engine.is_editor_hint() and _outline != null:
		_outline.tint = head_color


func _get_interpolated_ball_position() -> Vector2:
	return _ball.get_interpolated_position() if _ball != null else global_position


func _set_body_visible(show_body: bool) -> void:
	if _shadow != null:
		_shadow.visible = show_body
	if _outline != null:
		_outline.visible = show_body
	if _sphere != null:
		_sphere.visible = show_body


func _sync_from_ball() -> void:
	if _ball == null or not is_node_ready():
		return
	var r := _ball.radius
	# 非保存スクリプト変数のみ同期し、エディタ上で保存対象プロパティ（position / DropShadow.size 等）は書き換えない。
	if _outline != null:
		_outline.radius = r
	if _sphere != null:
		_sphere.radius = r
	if not Engine.is_editor_hint():
		if _shadow != null:
			_shadow.position = Vector2(0.0, r + SHADOW_OFFSET_Y)
			_shadow.size = Vector2(1.5, 0.6) * r
		if _trail != null:
			_trail.radius = r
