@tool
class_name Flipper
extends PlayfieldElement
## 回転軸原点・上面平行の座標設計を持ち、自前掃引判定と2区間角度補間を提供する可動打球要素。

signal shape_changed

enum InputSide {
	LEFT,
	RIGHT,
}

enum ShotMode {
	PHYSICS,
	CUSTOM,
}

const CONTACT_EPSILON: float = 0.0001
const TIME_EPSILON: float = 1.0e-12
const CIRCLE_SAMPLES: int = 32
const TOP_SAMPLE_INDEX: int = 24

@export_group("Shape")
@export_range(24.0, 320.0, 1.0, "suffix:px") var length: float = 96.0:
	set(value):
		if is_equal_approx(length, value):
			return
		length = value
		if Engine.is_editor_hint() and is_node_ready():
			_rebuild_hull(false)

@export_range(4.0, 80.0, 1.0, "suffix:px") var root_diameter: float = 36.0:
	set(value):
		if is_equal_approx(root_diameter, value):
			return
		root_diameter = value
		if Engine.is_editor_hint() and is_node_ready():
			_rebuild_hull(false)

@export_range(4.0, 64.0, 1.0, "suffix:px") var tip_diameter: float = 18.0:
	set(value):
		if is_equal_approx(tip_diameter, value):
			return
		tip_diameter = value
		if Engine.is_editor_hint() and is_node_ready():
			_rebuild_hull(false)

@export var mirrored: bool = false:
	set(value):
		if mirrored == value:
			return
		mirrored = value
		if Engine.is_editor_hint() and is_node_ready():
			_rebuild_hull(false)

@export_group("Motion")
@export var input_side: InputSide = InputSide.LEFT
@export_range(0.0, 110.0, 1.0, "suffix:°") var travel: float = 45.0
@export_range(90.0, 1440.0, 10.0, "suffix:°/s") var raise_speed: float = 720.0
@export_range(90.0, 1440.0, 10.0, "suffix:°/s") var return_speed: float = 420.0

@export_group("Physics")
@export_range(0.0, 1.0, 0.01) var restitution: float = 0.5

@export_group("Shot")
## CUSTOM では上昇打球時の速度と打ち出し角度を根元〜先端の比率で補間して上書きする。
@export var shot_mode: ShotMode = ShotMode.PHYSICS
@export_range(0.0, 4800.0, 10.0, "suffix:px/s") var root_speed: float = 1400.0
@export_range(0.0, 4800.0, 10.0, "suffix:px/s") var tip_speed: float = 2600.0
## 打面法線からの角度補正。正の値で先端側へ傾ける。
@export_range(-180.0, 180.0, 0.1, "suffix:°") var root_offset: float = -12.0
## 打面法線からの角度補正。正の値で先端側へ傾ける。
@export_range(-180.0, 180.0, 0.1, "suffix:°") var tip_offset: float = 12.0

var angular_velocity: float = 0.0

var _hull: PackedVector2Array
var _reach: float = 0.0
var _shape_owner_id: int = -1
var _hull_shape: ConvexPolygonShape2D
var _rest_rotation: float = 0.0
var _world_rest_transform: Transform2D = Transform2D.IDENTITY
var _has_runtime_rest: bool = false
var _current_offset: float = 0.0
var _planned_swing: Swing
var _frame_in_progress: bool = false
var _frame_elapsed: float = 0.0
var _frame_stop_time: float = 0.0
var _frame_had_motion: bool = false
var _interp_start_offset: float = 0.0
var _interp_end_offset: float = 0.0
var _interp_stop_ratio: float = 0.0


# gap = closing * t + acceleration * t^2 / 2 の正の解を桁落ちを避けて求める。
static func _safe_step(gap: float, closing: float, acceleration: float) -> float:
	if acceleration == 0.0:
		return gap / closing if closing > 0.0 else INF
	var root := sqrt(closing * closing + 2.0 * acceleration * gap)
	if closing < 0.0:
		return (root - closing) / acceleration
	return 2.0 * gap / (root + closing)


func _ready() -> void:
	if Engine.is_editor_hint():
		set_notify_transform(true)
		_rebuild_hull(false)


func _exit_tree() -> void:
	_clear_collision()


func _notification(what: int) -> void:
	if (
		Engine.is_editor_hint()
		and is_node_ready()
		and is_inside_tree()
		and what == NOTIFICATION_TRANSFORM_CHANGED
	):
		update_configuration_warnings()


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if is_inside_tree() and not PlayfieldGeometry.has_rigid_transform(global_transform):
		warnings.append("Scale or skew is not allowed.")
	if not is_finite(length) or length <= 0.0:
		warnings.append("Length must be positive.")
	if not is_finite(root_diameter) or root_diameter <= 0.0:
		warnings.append("Root diameter must be positive.")
	if not is_finite(tip_diameter) or tip_diameter <= 0.0:
		warnings.append("Tip diameter must be positive.")
	return warnings


## 衝突形状と静止基準姿勢を確定し、補間状態を初期化する。
func build() -> void:
	_rebuild_hull(not Engine.is_editor_hint())
	if not Engine.is_editor_hint() and is_valid():
		reset_pose()


## パラメータ・凸包・剛体変換が有効であるかを返す。
func is_valid() -> bool:
	if (
		not is_finite(length)
		or length <= 0.0
		or not is_finite(root_diameter)
		or root_diameter <= 0.0
		or not is_finite(tip_diameter)
		or tip_diameter <= 0.0
	):
		return false
	if _hull.size() < 3:
		return false
	return not is_inside_tree() or PlayfieldGeometry.has_rigid_transform(global_transform)


## 再配置後などに現在の姿勢を静止基準角として取り込み、補間履歴を現在角へリセットする。
func reset_pose() -> void:
	_rest_rotation = rotation
	_current_offset = 0.0
	angular_velocity = 0.0
	_planned_swing = null
	_frame_in_progress = false
	_capture_world_rest_transform()
	reset_interpolation()


## 自前補間用の3値（開始角・終了角・停止時刻比率）を現在の角度へリセットする。
func reset_interpolation() -> void:
	_interp_start_offset = _current_offset
	_interp_end_offset = _current_offset
	_interp_stop_ratio = 0.0
	_frame_in_progress = false
	_frame_elapsed = 0.0
	_frame_stop_time = 0.0
	_frame_had_motion = false


## ローカル座標系の正規化済み凸包ポリゴンを返す。
func get_hull_polygon() -> PackedVector2Array:
	return _hull.duplicate()


## 静止時のローカル回転角を返す。
func get_rest_rotation() -> float:
	return rotation if Engine.is_editor_hint() or not _has_runtime_rest else _rest_rotation


## 現在進行中の移動計画が上昇方向へ回転中であるかを返す。
func is_raising() -> bool:
	return _planned_swing != null and _planned_swing.raising and _planned_swing.omega != 0.0


## Engine.get_physics_interpolation_fraction() に基づく2区間補間後のローカル回転角を返す。
func get_interpolated_rotation() -> float:
	if Engine.is_editor_hint() or not _has_runtime_rest:
		return rotation
	var fraction := clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
	if _interp_stop_ratio <= 0.0 or fraction >= _interp_stop_ratio:
		return _rest_rotation + _interp_end_offset
	var ratio := fraction / _interp_stop_ratio
	return _rest_rotation + lerpf(_interp_start_offset, _interp_end_offset, ratio)


## 指定したワールド座標の円が静止姿勢〜最大振り上げ角の全可動域と重なるかを返す。
func overlaps_motion_range(center: Vector2, ball_radius: float) -> bool:
	var full_swing := _make_swing(0.0, true, 0.0)
	return not (
		sweep_swing(
			full_swing,
			center,
			Vector2.ZERO,
			ball_radius,
			0.0,
			full_swing.stop,
		)
		. is_empty()
	)


## 当該サブステップの移動計画を算出して内部保持する（ステップ 2a）。
func plan_substep(pressed: bool, sub_delta: float) -> void:
	if not _frame_in_progress:
		_interp_start_offset = _current_offset
		_frame_elapsed = 0.0
		_frame_stop_time = 0.0
		_frame_had_motion = false
		_frame_in_progress = true
	_planned_swing = _make_swing(_current_offset, pressed, sub_delta)
	if _planned_swing.omega != 0.0 and sub_delta > 0.0:
		_frame_had_motion = true
		_frame_stop_time = _frame_elapsed + minf(_planned_swing.stop, sub_delta)


## plan_substep() で保持した当該サブステップ計画に対してボールの連続掃引判定を行う（ステップ 2b）。
func sweep_planned(
	center: Vector2,
	velocity: Vector2,
	ball_radius: float,
	elapsed: float,
	duration: float,
) -> Dictionary:
	var swing := (
		_planned_swing if _planned_swing != null else _make_swing(_current_offset, false, duration)
	)
	return sweep_swing(swing, center, velocity, ball_radius, elapsed, duration)


## 指定した Swing に対するボールの連続掃引衝突判定を行う。接触なしの場合は空辞書を返す。
func sweep_swing(
	swing: Swing,
	center: Vector2,
	velocity: Vector2,
	ball_radius: float,
	elapsed: float,
	duration: float,
) -> Dictionary:
	if _hull.is_empty() or not center.is_finite() or not velocity.is_finite():
		return {}
	if not is_finite(duration) or duration < 0.0 or not is_finite(ball_radius) or ball_radius < 0.0:
		return {}

	var rest := _get_world_rest_transform()
	var origin := rest.origin
	var end := center + velocity * duration
	if not end.is_finite():
		return {}

	var near := (
		center if end == center else Geometry2D.get_closest_point_to_segment(origin, center, end)
	)
	var span := _reach + ball_radius + CONTACT_EPSILON
	if near.distance_squared_to(origin) > span * span:
		return {}

	var stop := maxf(swing.stop - elapsed, 0.0)
	var omega := swing.velocity_at(elapsed)
	var time := 0.0
	var linear_speed := velocity.length()
	var turning_end := center + velocity * minf(stop, duration)
	var max_distance := maxf(origin.distance_to(center), origin.distance_to(turning_end))
	var acceleration := omega * omega * max_distance + 2.0 * absf(omega) * linear_speed

	while true:
		omega = swing.velocity_at(elapsed + time)
		if omega == 0.0:
			acceleration = 0.0
		var pose := rest * Transform2D(swing.angle_at(elapsed + time), Vector2.ZERO)
		var position_at_time := center + velocity * time
		var nearest := _nearest_on_hull(position_at_time, pose)
		var gap: float = nearest.distance - ball_radius
		var normal: Vector2 = nearest.normal
		if gap <= CONTACT_EPSILON:
			return _build_contact(nearest, pose, origin, ball_radius, omega, swing.raising, time)
		if time >= duration:
			break
		var relative := velocity - (origin - position_at_time).orthogonal() * omega
		var closing := -relative.dot(normal)
		var step := _safe_step(gap, closing, acceleration)
		if time + step <= time:
			break
		if omega == 0.0:
			if closing <= 0.0 or gap - closing * (duration - time) > CONTACT_EPSILON:
				break
			time = minf(time + step, duration)
		else:
			time = minf(time + step, minf(stop, duration))
	return {}


## 接触辞書と入射速度から、ボールへ適用する ContactResponse を生成して返す。
func create_contact_response(incoming_velocity: Vector2, contact: Dictionary) -> ContactResponse:
	var response := ContactResponse.new()
	if shot_mode == ShotMode.CUSTOM and _is_flip_strike(contact, incoming_velocity):
		var ratio: float = contact.ratio
		var speed := lerpf(root_speed, tip_speed, ratio)
		var offset_rad := deg_to_rad(lerpf(root_offset, tip_offset, ratio))
		var sign_to_tip := -1.0 if mirrored else 1.0
		var dir := (contact.normal as Vector2).rotated(offset_rad * sign_to_tip)
		response.mode = ContactResponse.Mode.LAUNCH
		response.launch_velocity = dir * speed
		response.ignore_after_contact = true
		return response

	response.mode = ContactResponse.Mode.BOUNCE
	response.restitution = restitution
	response.surface_velocity = contact.surface_velocity
	response.ignore_after_contact = false
	return response


## plan_substep() で算出した移動計画に従い、当該サブステップ後の回転姿勢を更新する（ステップ 2c）。
func apply_substep() -> void:
	if _planned_swing == null or Engine.is_editor_hint():
		return
	var dt := _planned_swing.duration
	if not is_finite(dt) or dt <= 0.0:
		return
	angular_velocity = _planned_swing.velocity_at(dt)
	if _planned_swing.omega != 0.0:
		_current_offset = _planned_swing.angle_at(dt)
		rotation = _rest_rotation + _current_offset
	_frame_elapsed += dt


## 全サブステップ完了後に補間3値を確定し、物理空間への姿勢同期を1回だけ行う（ステップ 3）。
func commit_step() -> void:
	if Engine.is_editor_hint():
		return
	if _frame_in_progress:
		_interp_end_offset = _current_offset
		if _frame_had_motion and _frame_elapsed > 0.0:
			_interp_stop_ratio = clampf(_frame_stop_time / _frame_elapsed, 0.0, 1.0)
		else:
			_interp_stop_ratio = 0.0
		_frame_in_progress = false
	var body := _get_body()
	if is_instance_valid(body):
		body.force_update_transform()


func _get_body() -> AnimatableBody2D:
	return get_node_or_null("Body") as AnimatableBody2D


func _is_flip_strike(contact: Dictionary, incoming_velocity: Vector2) -> bool:
	var surface_velocity: Vector2 = contact.surface_velocity
	var normal: Vector2 = contact.normal
	var approach_speed := -(incoming_velocity - surface_velocity).dot(normal)
	return bool(contact.raising) and approach_speed > 0.0 and surface_velocity.dot(normal) > 0.0


func _target_offset(pressed: bool) -> float:
	if not pressed:
		return 0.0
	var swing_sign := 1.0 if mirrored else -1.0
	return swing_sign * deg_to_rad(travel)


func _make_swing(start_offset: float, pressed: bool, duration: float) -> Swing:
	var swing := Swing.new()
	swing.flipper = self
	swing.start = start_offset
	swing.target = _target_offset(pressed)
	swing.raising = pressed
	swing.duration = duration
	var speed := deg_to_rad(raise_speed if pressed else return_speed)
	var diff := swing.target - start_offset
	if is_zero_approx(diff) or speed <= 0.0:
		swing.omega = 0.0
		swing.stop = 0.0
	else:
		swing.omega = signf(diff) * speed
		swing.stop = absf(diff) / speed
	return swing


func _capture_world_rest_transform() -> void:
	_world_rest_transform = global_transform * Transform2D(-_current_offset, Vector2.ZERO)
	_has_runtime_rest = true


func _get_world_rest_transform() -> Transform2D:
	if Engine.is_editor_hint() or not _has_runtime_rest:
		return global_transform
	return _world_rest_transform


func _clear_collision() -> void:
	var body := _get_body()
	if is_instance_valid(body) and _shape_owner_id != -1:
		if _shape_owner_id in body.get_shape_owners():
			body.remove_shape_owner(_shape_owner_id)
	_shape_owner_id = -1
	_hull_shape = null


func _rebuild_hull(log_runtime_issues: bool) -> void:
	_clear_collision()
	_hull = PackedVector2Array()
	_reach = 0.0

	var params_valid := (
		is_finite(length)
		and length > 0.0
		and is_finite(root_diameter)
		and root_diameter > 0.0
		and is_finite(tip_diameter)
		and tip_diameter > 0.0
	)
	var rigid_ok := not is_inside_tree() or PlayfieldGeometry.has_rigid_transform(global_transform)

	if params_valid:
		_hull = _compute_hull()
		for point in _hull:
			_reach = maxf(_reach, point.length())

	if log_runtime_issues:
		if not rigid_ok:
			push_error("Scale or skew is not allowed on Flipper.")
		if not params_valid or _hull.size() < 3:
			push_error("Flipper shape parameters are invalid.")

	var body := _get_body()
	if params_valid and rigid_ok and _hull.size() >= 3 and is_instance_valid(body):
		_shape_owner_id = body.create_shape_owner(body)
		_hull_shape = ConvexPolygonShape2D.new()
		_hull_shape.points = _hull
		body.shape_owner_add_shape(_shape_owner_id, _hull_shape)

	if Engine.is_editor_hint():
		update_configuration_warnings()
	shape_changed.emit()


func _compute_hull() -> PackedVector2Array:
	var root_radius := root_diameter * 0.5
	var tip_radius := tip_diameter * 0.5
	var dir_x := -1.0 if mirrored else 1.0
	var tip_x := dir_x * length
	var tip_center := Vector2(tip_x, tip_radius - root_radius)

	# 静止時上面の2端点を厳密に y = -root_radius に置き、両端円のサンプル点と凸包を取る。
	var samples := PackedVector2Array(
		[
			Vector2(0.0, -root_radius),
			Vector2(tip_x, -root_radius),
		]
	)
	for index in CIRCLE_SAMPLES:
		if index == TOP_SAMPLE_INDEX:
			continue
		var unit := Vector2.from_angle(TAU * float(index) / float(CIRCLE_SAMPLES))
		samples.append(unit * root_radius)
		samples.append(tip_center + unit * tip_radius)

	var hull := Geometry2D.convex_hull(samples)
	if hull.size() > 1 and hull[0].is_equal_approx(hull[-1]):
		hull.resize(hull.size() - 1)
	return PlayfieldGeometry.normalize_clockwise(hull)


func _nearest_on_hull(center: Vector2, pose: Transform2D) -> Dictionary:
	var local := pose.basis_xform_inv(center - pose.origin)
	var nearest_point := Vector2.ZERO
	var normal := Vector2.ZERO
	var best_squared := INF
	var inside := true

	for i in _hull.size():
		var a := _hull[i - 1]
		var b := _hull[i]
		var edge := b - a
		if edge.cross(local - a) < 0.0:
			inside = false
		var candidate := Geometry2D.get_closest_point_to_segment(local, a, b)
		var squared := local.distance_squared_to(candidate)
		if squared < best_squared:
			best_squared = squared
			nearest_point = candidate
			normal = edge.orthogonal()

	if not inside and local != nearest_point:
		normal = local - nearest_point
	normal = pose.basis_xform(normal.normalized())
	var distance := sqrt(best_squared)
	return {
		"point": nearest_point,
		"normal": normal,
		"distance": -distance if inside else distance,
	}


func _build_contact(
	nearest: Dictionary,
	pose: Transform2D,
	origin: Vector2,
	ball_radius: float,
	omega: float,
	raising: bool,
	time: float,
) -> Dictionary:
	var gap: float = nearest.distance - ball_radius
	if gap > CONTACT_EPSILON:
		return {}
	var local_point: Vector2 = nearest.point
	var world_point := pose * local_point
	var along := -local_point.x if mirrored else local_point.x
	return {
		"flipper": self,
		"raising": raising,
		"point": world_point,
		"normal": nearest.normal,
		"pose": pose,
		"time": time,
		"depth": maxf(-gap, 0.0),
		"ratio": clampf(along / length, 0.0, 1.0),
		"surface_velocity": (origin - world_point).orthogonal() * omega,
	}


class Swing:
	var flipper: Flipper
	var start: float
	var target: float
	var omega: float
	var stop: float
	var duration: float
	var raising: bool

	func angle_at(time: float) -> float:
		return target if time + TIME_EPSILON >= stop else start + omega * time

	func velocity_at(time: float) -> float:
		return 0.0 if time + TIME_EPSILON >= stop else omega
