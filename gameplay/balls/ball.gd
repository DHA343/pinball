class_name Ball
extends AnimatableBody2D
## 盤面内を運動する物理アクター。ライフサイクル・移動進行・状態公開・外部通知を担う。

## 盤面との衝突瞬間に、その時点のボール中心座標とフレーム内時刻比率を通知する。
signal bounced(world_position: Vector2, time_ratio: float)
signal moved(previous_position: Vector2, current_position: Vector2, delta: float)
signal placed(world_position: Vector2)
signal despawned

var _radius: float = 0.0
var _is_active: bool = false

@onready var _collision_shape: CollisionShape2D = $CollisionShape2D
@onready var _motion: BallMotion = $Motion


func _ready() -> void:
	# AnimatableBody2D の自動物理同期を使わず、自前の連続掃引で位置を更新する。
	sync_to_physics = false
	var circle := _collision_shape.shape as CircleShape2D
	assert(circle != null, "CollisionShape2D must use a CircleShape2D.")
	assert(circle.radius > 0.0, "CircleShape2D radius must be positive.")
	_radius = circle.radius
	_motion.bounced.connect(_on_motion_bounced)


## 指定座標と初速でボールを配置し、アクティブ化する。
func place(world_position: Vector2, initial_velocity: Vector2 = Vector2.ZERO) -> void:
	_is_active = true
	global_position = world_position
	force_update_transform()
	_motion.reset(initial_velocity)
	placed.emit(world_position)


## ボールを非アクティブ化し、速度をリセットする。
func despawn() -> void:
	if not _is_active:
		return

	_is_active = false
	_motion.reset()
	despawned.emit()


func is_active() -> bool:
	return _is_active


func get_radius() -> float:
	return _radius


func get_velocity() -> Vector2:
	return _motion.get_velocity()


## 1物理ステップ分の移動と反復連続掃引を実行する。
func step_physics(delta: float, flippers: Array[Flipper]) -> void:
	if not _is_active:
		return

	var previous_position := global_position
	global_position = _motion.step(self, _radius, delta, flippers)
	# Area2D の body_entered を同一物理ステップで検知できるよう Transform を同期する。
	force_update_transform()
	moved.emit(previous_position, global_position, delta)


func _on_motion_bounced(world_position: Vector2, time_ratio: float) -> void:
	bounced.emit(world_position, time_ratio)
