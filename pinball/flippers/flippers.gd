@tool
class_name PinballFlippers
extends Node2D

@export_group("Shape")
## 丸い根元の直径。壁側のソケットは根元の上側の接線上に残る。
@export_range(12.0, 72.0, 1.5, "suffix:px") var root_width: float = 36.0:
	set(value):
		root_width = value
		_refresh_shape()
## 丸い先端の直径。上限は Root Width。丸みは Tip Socket より先まで伸びる。
@export_range(6.0, 48.0, 1.5, "suffix:px") var tip_width: float = 18.0:
	set(value):
		tip_width = value
		_refresh_shape()

@export_group("Flipper Motion")
@export_range(5.0, 80.0, 1.0, "suffix:deg") var swing_angle: float = 45.0
@export_range(90.0, 1440.0, 10.0, "suffix:deg/s") var raise_speed: float = 720.0
@export_range(90.0, 1440.0, 10.0, "suffix:deg/s") var return_speed: float = 420.0

@export_group("Shot Direction")
## 左フリッパーではワールド座標系の上方向を基準に測る。右フリッパーでは角度を左右反転する。
@export_range(-70.0, 70.0, 1.0, "suffix:deg") var root_angle: float = -20.0
@export_range(-70.0, 70.0, 1.0, "suffix:deg") var tip_angle: float = 40.0

@export_group("Shot Power")
## 打球に使う実効レバーアームを先端側へ寄せる。0 は接触点、1 は先端を使う。
@export_range(0.0, 1.0, 0.01) var power_equalization: float = 0.5

@export_group("Shot Effect")
## 根元で打球したときのノックバック有効時間。
@export_range(0.0, 1.0, 0.01, "suffix:s") var root_knockback_window: float = 0.25
## 先端で打球したときのノックバック有効時間。
@export_range(0.0, 1.0, 0.01, "suffix:s") var tip_knockback_window: float = 0.25

@export_group("Restitution")
@export_range(0.0, 1.0, 0.01) var restitution: float = 0.1

@export_group("Shot Recovery")
@export var pass_until_descending: bool = false

var _passing_targets: Dictionary[int, bool] = {}

@onready var items: Array[PinballFlipper] = [$LeftFlipper, $RightFlipper]


func _ready() -> void:
	_refresh_shape()


func advance(delta: float, left_pressed: bool, right_pressed: bool) -> void:
	var inputs: Array[bool] = [left_pressed, right_pressed]
	for side: int in 2:
		if items[side].is_collision_enabled():
			items[side].advance(delta, inputs[side], swing_angle, raise_speed, return_speed)


func plan_motion(left_pressed: bool, right_pressed: bool) -> Array[PinballFlipper.Swing]:
	var swings: Array[PinballFlipper.Swing] = []
	var pressed: Array[bool] = [left_pressed, right_pressed]
	for flipper: PinballFlipper in items:
		if not flipper.is_collision_enabled():
			continue
		var held := pressed[flipper.side]
		var swing := flipper.plan_motion(held, swing_angle, raise_speed if held else return_speed)
		if swing != null:
			swings.append(swing)
	return swings


func contact_swings(
	body: CharacterBody2D, swings: Array[PinballFlipper.Swing],
) -> Array[PinballFlipper.Swing]:
	var contacts: Array[PinballFlipper.Swing] = []
	if is_target_disabled(body.get_instance_id()):
		return contacts
	var exceptions := body.get_collision_exceptions()
	for swing: PinballFlipper.Swing in swings:
		var item := swing.flipper
		if (item.is_collision_enabled() and (body.collision_mask & item.collision_layer) != 0
			and item not in exceptions and body not in item.get_collision_exceptions()):
			contacts.append(swing)
	return contacts


func first_contact(
	swings: Array[PinballFlipper.Swing], center: Vector2, velocity: Vector2,
	radius: float, elapsed: float, duration: float,
) -> Dictionary:
	var first := {}
	var first_swing: PinballFlipper.Swing
	for swing: PinballFlipper.Swing in swings:
		var hit := swing.sweep(center, velocity, radius, elapsed, duration, power_equalization)
		if not hit.is_empty() and (first.is_empty() or hit.time < first.time):
			first = hit
			first_swing = swing
	if first_swing != null:
		first.swing = first_swing
	return first


func reset_input() -> void:
	_passing_targets.clear()
	for flipper: PinballFlipper in items:
		flipper.reset_motion()


func refresh_target(target: CharacterBody2D, next_velocity_y: float) -> void:
	if next_velocity_y > 1.0:
		release_target(target.get_instance_id())


func disable_target(target: CharacterBody2D) -> bool:
	if not pass_until_descending:
		return false
	var id := target.get_instance_id()
	_passing_targets[id] = true
	var cleanup := release_target.bind(id)
	if not target.tree_exiting.is_connected(cleanup):
		target.tree_exiting.connect(cleanup, CONNECT_ONE_SHOT)
	return true


func release_target(id: int) -> void:
	_passing_targets.erase(id)


func is_target_disabled(id: int) -> bool:
	return pass_until_descending and _passing_targets.has(id)


func motion_step_limit(ball_radius: float, left_pressed: bool, right_pressed: bool) -> float:
	var limit := INF
	var inputs: Array[bool] = [left_pressed, right_pressed]
	for side: int in 2:
		if not items[side].is_collision_enabled():
			continue
		var speed := raise_speed if inputs[side] else return_speed
		limit = minf(limit, items[side].step_limit(ball_radius, inputs[side], swing_angle, speed))
	return limit


func direct_shot(
	physical_velocity: Vector2, contact_ratio: float, side: int, normal: Vector2,
) -> Vector2:
	var direction := _outward_direction(contact_ratio, side, normal)
	return direction * physical_velocity.length() if direction != Vector2.ZERO else physical_velocity


## ゼロベクトルの場合は、駆動中のフリッパーの表面速度を使って物理反射を計算する。
func outward_shot_direction(hit: Dictionary) -> Vector2:
	var flipper: PinballFlipper = hit.flipper
	return _outward_direction(hit.ratio, flipper.side, hit.normal)


func shot_velocity(incoming: Vector2, hit: Dictionary, direction: Vector2) -> Vector2:
	var reflected := Motion.reflected_velocity(
		incoming, hit.normal, restitution, hit.strike_surface_velocity)
	return direction * reflected.length() if direction != Vector2.ZERO else reflected


func shot_direction(contact_ratio: float, side: int) -> Vector2:
	var angle := lerpf(root_angle, tip_angle, clampf(contact_ratio, 0.0, 1.0))
	return Vector2.UP.rotated(deg_to_rad(angle * (1.0 if side == 0 else -1.0)))


func knockback_window_for(contact_ratio: float) -> float:
	return lerpf(root_knockback_window, tip_knockback_window, clampf(contact_ratio, 0.0, 1.0))


func _outward_direction(contact_ratio: float, side: int, normal: Vector2) -> Vector2:
	var direction := shot_direction(contact_ratio, side)
	return direction if direction.dot(normal) > 0.0 else Vector2.ZERO


func _refresh_shape() -> void:
	if not is_node_ready():
		return
	for flipper: PinballFlipper in items:
		flipper.set_widths(root_width, tip_width)
