@tool
class_name Ball
extends CharacterBody2D
## 盤面内を運動する物理アクター。単機能物理操作 API・折れ線補間・経由点列・接触イベントを公開する。

signal collided(contact: BallContact)
signal step_completed(frame_delta: float)
signal repositioned
signal drained
signal shape_changed

@export_range(6.0, 48.0, 1.0, "suffix:px") var radius: float = 24.0:
	set(value):
		if is_equal_approx(radius, value):
			return
		radius = value
		_sync_shape()

@export_range(0.0, 4200.0, 30.0, "suffix:px/s²") var gravity: float = 1500.0
@export_range(300.0, 4800.0, 30.0, "suffix:px/s") var max_speed: float = 3600.0

var is_active: bool = true

var _motion: BallMotion
var _shape_owner_id: int = -1
var _circle_shape: CircleShape2D


func _init() -> void:
	_motion = BallMotion.new(self)
	_motion.contact_resolved = _on_motion_contact_resolved


func _ready() -> void:
	_sync_shape()
	if not Engine.is_editor_hint():
		_validate_transform()
		_sync_motion_parameters()
		_motion.reset_at(global_position)


func _exit_tree() -> void:
	_clear_collision()


## 指定したワールド中心座標と初速でボールを配置し、経由点列を再配置先の1点のみへリセットする。
func place_at(world_position: Vector2, initial_velocity: Vector2 = Vector2.ZERO) -> void:
	_validate_transform()
	global_position = world_position
	velocity = initial_velocity.limit_length(max_speed)
	is_active = true
	visible = true
	_sync_motion_parameters()
	_motion.reset_at(world_position)
	force_update_transform()
	repositioned.emit()


## ボールを非アクティブ状態（回収・ロスト状態）へ遷移させる。
func drain() -> void:
	if not is_active:
		return
	is_active = false
	velocity = Vector2.ZERO
	drained.emit()


## 法線方向に沿って指定の反発係数で速度を反射する（単機能物理操作 API）。
func bounce(normal: Vector2, restitution: float) -> void:
	_motion.mark_contact_responded()
	velocity = (
		BallMotion
		. reflected_velocity(velocity, normal, clampf(restitution, 0.0, 1.0))
		. limit_length(max_speed)
	)


## 法線方向の離脱速度が下限未満のとき、接線速度を保ったまま下限まで引き上げる（単機能物理操作 API）。
func ensure_min_normal_speed(normal: Vector2, min_speed: float) -> void:
	_motion.mark_contact_responded()
	if min_speed <= 0.0:
		return
	var normal_speed := velocity.dot(normal)
	if normal_speed < min_speed:
		velocity = (velocity + normal * (min_speed - normal_speed)).limit_length(max_speed)


## 1物理フレームのサブステップループ開始前に呼び出し、除外設定と始点経由点を初期化する。
func begin_step(flippers: Array[Flipper] = []) -> void:
	if not is_active:
		return
	_sync_motion_parameters()
	_motion.begin_step(flippers)


## 1サブステップ分の移動と掃引衝突解決を実行する。
func advance_substep(
	sub_delta: float,
	start_ratio: float,
	end_ratio: float,
	flippers: Array[Flipper] = [],
) -> void:
	if not is_active:
		return
	_sync_motion_parameters()
	_motion.advance_substep(sub_delta, start_ratio, end_ratio, flippers)


## 全サブステップ完了後に呼び出し、除外設定の復帰とフレーム移動経路の確定通知を行う。
func commit_step(frame_delta: float) -> void:
	if not is_active:
		return
	_motion.commit_step()
	step_completed.emit(frame_delta)


## Engine.get_physics_interpolation_fraction() に基づく折れ線補間後のワールド中心座標を返す。
func get_interpolated_position() -> Vector2:
	if Engine.is_editor_hint():
		return global_position
	return _motion.get_interpolated_position(Engine.get_physics_interpolation_fraction())


## 当該物理フレームで記録された経由点列（ワールド座標と時刻比率 0.0〜1.0）を返す。
func get_waypoints() -> Array[BallWaypoint]:
	return _motion.get_waypoints()


## 指定打球直後の衝突除外対象となっているフリッパー一覧を返す。
func get_ignored_flippers() -> Array[Flipper]:
	return _motion.get_ignored_flippers()


## 指定したフリッパーと衝突可能であるかを返す。
func can_collide_with_flipper(flipper: Flipper) -> bool:
	return _motion.can_ball_collide_with_flipper(flipper)


## 非保存で構築された円の Shape2D を返す。
func get_collision_shape() -> Shape2D:
	return _circle_shape


func _on_motion_contact_resolved(contact: BallContact) -> void:
	collided.emit(contact)


func _validate_transform() -> void:
	if is_inside_tree() and not PlayfieldElement.has_rigid_transform(global_transform):
		push_error("Non-uniform scale or skew is not allowed on Ball.")


func _sync_motion_parameters() -> void:
	_motion.radius = radius
	_motion.gravity = gravity
	_motion.max_speed = max_speed


func _clear_collision() -> void:
	if _shape_owner_id != -1:
		if _shape_owner_id in get_shape_owners():
			remove_shape_owner(_shape_owner_id)
		_shape_owner_id = -1
	_circle_shape = null


func _sync_shape() -> void:
	if is_inside_tree():
		if _shape_owner_id == -1 or _shape_owner_id not in get_shape_owners():
			_shape_owner_id = create_shape_owner(self)
			_circle_shape = CircleShape2D.new()
			shape_owner_add_shape(_shape_owner_id, _circle_shape)
		_circle_shape.radius = radius
	shape_changed.emit()
