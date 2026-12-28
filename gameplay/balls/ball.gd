@tool
class_name Ball
extends CharacterBody2D
## 盤面内を運動する物理アクター。子コンポーネントを協調し、折れ線補間と経由点列を公開する。

signal step_completed(frame_delta: float)
signal repositioned
signal despawned
signal shape_changed

const MIN_RADIUS: float = 1.0

@export_range(6.0, 48.0, 1.0, "suffix:px") var radius: float = 24.0:
	set(value):
		var clamped := maxf(value, MIN_RADIUS)
		if is_equal_approx(radius, clamped):
			return
		radius = clamped
		_sync_shape()

var is_active: bool = true

var _motion: BallMotion
var _hitbox: BallHitbox
var _shape_owner_id: int = -1
var _circle_shape: CircleShape2D


func _ready() -> void:
	_sync_shape()
	if not Engine.is_editor_hint():
		_discover_components()
		_validate_transform()
		if _motion != null:
			_motion.reset_at(global_position)


func _exit_tree() -> void:
	if _motion != null:
		_motion.clear_ignored_flippers()
	_clear_collision()


## 指定したワールド中心座標と初速でボールを配置し、経由点列を再配置先の1点のみへリセットする。
func place_at(world_position: Vector2, initial_velocity: Vector2 = Vector2.ZERO) -> void:
	_validate_transform()
	global_position = world_position
	velocity = (_motion.clamp_velocity(initial_velocity) if _motion != null else initial_velocity)
	is_active = true
	visible = true
	if _motion != null:
		_motion.reset_at(world_position)
	if _hitbox != null:
		_hitbox.reset()
	force_update_transform()
	repositioned.emit()


## ボールを非アクティブ状態（消滅・回収状態）へ遷移させる。
func despawn() -> void:
	if not is_active:
		return
	is_active = false
	velocity = Vector2.ZERO
	if _motion != null:
		_motion.clear_ignored_flippers()
	if _hitbox != null:
		_hitbox.reset()
	despawned.emit()


## 1物理フレームのサブステップループ開始前に呼び出し、始点経由点を初期化する。
func begin_step() -> void:
	if not is_active or _motion == null:
		return
	_motion.begin_step()


func advance_substep(
	sub_delta: float,
	start_ratio: float,
	end_ratio: float,
	flippers: Array[Flipper] = [],
) -> void:
	if not is_active or _motion == null:
		return
	_motion.advance_substep(sub_delta, start_ratio, end_ratio, flippers)


## 全サブステップ完了後に呼び出し、フレーム移動経路の確定と命中処理を行う。
func commit_step(frame_delta: float) -> void:
	if not is_active:
		return
	if _motion != null:
		_motion.commit_step()
	if _hitbox != null:
		_hitbox.resolve_step(get_waypoints(), frame_delta)
	step_completed.emit(frame_delta)


## Engine.get_physics_interpolation_fraction() に基づく折れ線補間後のワールド中心座標を返す。
func get_interpolated_position() -> Vector2:
	if Engine.is_editor_hint() or _motion == null:
		return global_position
	return _motion.get_interpolated_position(Engine.get_physics_interpolation_fraction())


## 当該物理フレームの経由点列の複製を返す。
func get_waypoints() -> Array[BallWaypoint]:
	if _motion == null:
		return []
	return _motion.get_waypoints()


## 非保存で構築された円の Shape2D を返す。
func get_collision_shape() -> Shape2D:
	return _circle_shape


func _discover_components() -> void:
	for child in get_children():
		if child is BallMotion and _motion == null:
			_motion = child as BallMotion
			_motion.configure(self)
		elif child is BallHitbox and _hitbox == null:
			_hitbox = child as BallHitbox
			_hitbox.configure(self)


func _validate_transform() -> void:
	if is_inside_tree() and not PlayfieldGeometry.has_rigid_transform(global_transform):
		push_error("Scale or skew is not allowed.")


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
