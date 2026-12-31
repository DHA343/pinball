@tool
class_name Flipper
extends PlayfieldElement
## 回転軸原点・上面平行の座標設計を持ち、1ステップ回転連続掃引と2点間角度補間を提供する可動打球要素。

enum InputSide {
	LEFT,
	RIGHT,
}

const _SWEEP_TOLERANCE: float = 0.05
const _MAX_SPLIT_ITERATIONS: int = 128
const _CIRCLE_SAMPLES: int = 32
const _TOP_SAMPLE_INDEX: int = 24

@export var config: FlipperConfig:
	set(value):
		if config == value:
			return
		config = value
		_request_editor_rebuild(true)

@export var mirrored: bool = false:
	set(value):
		if mirrored == value:
			return
		mirrored = value
		_request_editor_rebuild()

@export var input_side: InputSide = InputSide.LEFT

var _hull: PackedVector2Array = PackedVector2Array()
var _root_radius: float = 0.0
var _tip_radius: float = 0.0
var _axis_length: float = 0.0
var _axis_local_angle: float = 0.0
var _sin_alpha: float = 0.0
var _cos_alpha: float = 1.0
var _reach: float = 0.0

var _previous_offset: float = 0.0
var _current_offset: float = 0.0
var _step_delta: float = 0.0
var _plan_start_offset: float = 0.0
var _plan_end_offset: float = 0.0
var _plan_angular_velocity: float = 0.0
var _plan_stop_ratio: float = 0.0

@onready var _body: AnimatableBody2D = $Body


func _ready() -> void:
	_body.sync_to_physics = false
	super._ready()


## 衝突形状と幾何キャッシュを確定し、実行時は姿勢と補間状態を初期化する。
func build() -> void:
	super.build()
	if not Engine.is_editor_hint() and is_valid():
		reset_pose()


## 相対回転角・計画状態・補間履歴を待機角（0.0）へリセットし、物理ボディを同期する。
func reset_pose() -> void:
	_previous_offset = 0.0
	_current_offset = 0.0
	_step_delta = 0.0
	_plan_start_offset = 0.0
	_plan_end_offset = 0.0
	_plan_angular_velocity = 0.0
	_plan_stop_ratio = 0.0
	_sync_physics_body()


## ローカル座標系の正規化済み凸包ポリゴンを返す。
func get_hull_polygon() -> PackedVector2Array:
	return _hull.duplicate()


## 現在の描画フレーム向けに補間済みの待機角からの相対回転角を返す。
func get_interpolated_offset() -> float:
	if Engine.is_editor_hint():
		return 0.0
	return lerpf(_previous_offset, _current_offset, Engine.get_physics_interpolation_fraction())


## 1物理ステップ分の回転計画を作成する。
func plan_step(pressed: bool, delta: float) -> void:
	assert(delta > 0.0, "delta must be positive.")
	_step_delta = delta
	_plan_start_offset = _current_offset

	var target_offset := (1.0 if mirrored else -1.0) * deg_to_rad(config.travel) if pressed else 0.0
	var max_angular_speed := deg_to_rad(config.angular_speed)
	var max_delta_angle := max_angular_speed * delta
	_plan_end_offset = move_toward(_plan_start_offset, target_offset, max_delta_angle)

	var angle_diff := _plan_end_offset - _plan_start_offset
	if is_zero_approx(angle_diff):
		_plan_angular_velocity = 0.0
		_plan_stop_ratio = 0.0
	else:
		_plan_angular_velocity = signf(angle_diff) * max_angular_speed
		_plan_stop_ratio = clampf(absf(angle_diff) / max_delta_angle, 0.0, 1.0)


## 計画済み回転とボールの直線移動に対し、区間 [start_ratio, end_ratio] 内の先着接触を検出する。
func sweep_step(
	ball_start: Vector2,
	ball_radius: float,
	ball_motion: Vector2,
	start_ratio: float,
	end_ratio: float,
) -> Contact:
	var interval_span := end_ratio - start_ratio
	assert(
		interval_span > 0.0 and _step_delta > 0.0,
		"Interval and step delta must be positive.",
	)

	var near := (
		ball_start
		if ball_motion.is_zero_approx()
		else Geometry2D.get_closest_point_to_segment(
			global_position, ball_start, ball_start + ball_motion
		)
	)
	var span := _reach + ball_radius + _SWEEP_TOLERANCE
	if near.distance_squared_to(global_position) > span * span:
		return null

	var ball_velocity := ball_motion / (_step_delta * interval_span)

	# 回転停止が区間途中で起きる場合、一定角速度区間と静止区間の最大2区間に分けて掃引する。
	if _plan_stop_ratio > start_ratio and _plan_stop_ratio < end_ratio:
		var split_t := (_plan_stop_ratio - start_ratio) / interval_span
		var first_motion := ball_motion * split_t
		var first_hit := _sweep_constant_segment(
			ball_start,
			ball_radius,
			first_motion,
			ball_velocity,
			start_ratio,
			_plan_stop_ratio,
			_plan_angular_velocity,
		)
		if first_hit != null:
			first_hit.fraction *= split_t
			return first_hit

		var second_hit := _sweep_constant_segment(
			ball_start + first_motion,
			ball_radius,
			ball_motion - first_motion,
			ball_velocity,
			_plan_stop_ratio,
			end_ratio,
			0.0,
		)
		if second_hit != null:
			second_hit.fraction = split_t + (1.0 - split_t) * second_hit.fraction
			return second_hit
		return null

	var omega := _plan_angular_velocity if start_ratio < _plan_stop_ratio else 0.0
	return _sweep_constant_segment(
		ball_start,
		ball_radius,
		ball_motion,
		ball_velocity,
		start_ratio,
		end_ratio,
		omega,
	)


## 検出済みの接触に対し打球応答を適用する。
func handle_contact(contact: Contact, velocity: BallVelocity) -> void:
	_apply_hit_response(contact, velocity)


## 計画した終了角を確定し、物理ボディ同期と2点間補間用の履歴を更新する。
func commit_step() -> void:
	_previous_offset = _plan_start_offset
	_current_offset = _plan_end_offset
	_sync_physics_body()


func _build_element() -> String:
	if config == null:
		return "Config is required."
	if not config.is_valid():
		return "Config has invalid values."

	_root_radius = config.root_diameter * 0.5
	_tip_radius = config.tip_diameter * 0.5
	var dir_x := -1.0 if mirrored else 1.0
	var tip_center := Vector2(dir_x * config.length, _tip_radius - _root_radius)
	_axis_length = tip_center.length()
	_axis_local_angle = tip_center.angle()
	_sin_alpha = (_root_radius - _tip_radius) / _axis_length
	_cos_alpha = config.length / _axis_length
	_reach = maxf(_root_radius, _axis_length + _tip_radius)

	var hull := _compute_hull()
	if hull.size() < 3:
		return "Config has invalid values."

	_hull = hull
	var owner_id := _body.create_shape_owner(_body)
	var shape := ConvexPolygonShape2D.new()
	shape.points = _hull
	_body.shape_owner_add_shape(owner_id, shape)
	return ""


func _clear_generated() -> void:
	for owner_id in _body.get_shape_owners():
		_body.remove_shape_owner(owner_id)
	_hull = PackedVector2Array()
	_root_radius = 0.0
	_tip_radius = 0.0
	_axis_length = 0.0
	_axis_local_angle = 0.0
	_sin_alpha = 0.0
	_cos_alpha = 1.0
	_reach = 0.0


func _get_watched_resources() -> Array[Resource]:
	return [config]


# 打球応答の境界。将来の位置補正や方向変換はこの境界内で拡張する。
func _apply_hit_response(contact: Contact, velocity: BallVelocity) -> void:
	velocity.bounce(contact.normal, config.restitution, contact.surface_velocity)


func _sweep_constant_segment(
	ball_start: Vector2,
	ball_radius: float,
	ball_motion: Vector2,
	ball_velocity: Vector2,
	u0: float,
	u1: float,
	omega: float,
) -> Contact:
	var offset0 := _offset_at_ratio(u0)
	var offset1 := _offset_at_ratio(u1)
	var delta_angle := offset1 - offset0
	var lipschitz_k := ball_motion.length() + _axis_length * absf(delta_angle)

	var f0 := _evaluate_distance(ball_start, ball_radius, offset0)
	if f0 <= _SWEEP_TOLERANCE:
		var start_contact := _build_contact_if_approaching(
			ball_start,
			ball_velocity,
			offset0,
			omega,
			0.0,
			maxf(-f0, 0.0),
		)
		if start_contact != null:
			return start_contact
		if is_zero_approx(omega):
			# 静止中の凸形状から離反または平行移動しているため再衝突しない。
			return null

	if is_zero_approx(lipschitz_k):
		return null

	var f1 := _evaluate_distance(ball_start + ball_motion, ball_radius, offset1)
	if f0 > 0.0 and f1 > 0.0 and f0 + f1 > lipschitz_k:
		return null

	# リプシッツ下界による枝刈り付き区間分割で最初の衝突時刻を左優先探索する。
	var stack_a: PackedFloat32Array = PackedFloat32Array([0.0])
	var stack_b: PackedFloat32Array = PackedFloat32Array([1.0])
	var stack_fa: PackedFloat32Array = PackedFloat32Array([f0])
	var stack_fb: PackedFloat32Array = PackedFloat32Array([f1])

	var iterations := 0
	while not stack_a.is_empty() and iterations < _MAX_SPLIT_ITERATIONS:
		iterations += 1
		var idx := stack_a.size() - 1
		var a := stack_a[idx]
		var b := stack_b[idx]
		var fa := stack_fa[idx]
		var fb := stack_fb[idx]
		stack_a.resize(idx)
		stack_b.resize(idx)
		stack_fa.resize(idx)
		stack_fb.resize(idx)

		var span := b - a
		if fa > 0.0 and fb > 0.0 and fa + fb > lipschitz_k * span:
			continue

		if lipschitz_k * span <= _SWEEP_TOLERANCE:
			if fb <= 0.0:
				var hit_t := a
				var hit_pos := ball_start + ball_motion * hit_t
				var hit_offset := lerpf(offset0, offset1, hit_t)
				var contact := _build_contact_if_approaching(
					hit_pos,
					ball_velocity,
					hit_offset,
					omega,
					hit_t,
					maxf(-fa, 0.0),
				)
				if contact != null:
					return contact
			continue

		var mid := 0.5 * (a + b)
		var mid_pos := ball_start + ball_motion * mid
		var mid_offset := lerpf(offset0, offset1, mid)
		var fm := _evaluate_distance(mid_pos, ball_radius, mid_offset)

		# 左区間を先に処理するため、右区間を先に積む。
		stack_a.append(mid)
		stack_b.append(b)
		stack_fa.append(fm)
		stack_fb.append(fb)

		stack_a.append(a)
		stack_b.append(mid)
		stack_fa.append(fa)
		stack_fb.append(fm)

	return null


func _evaluate_distance(
	ball_center: Vector2,
	ball_radius: float,
	offset: float,
) -> float:
	var pivot := global_position
	var world_axis_angle := global_rotation + offset + _axis_local_angle
	var axis_u := Vector2.from_angle(world_axis_angle)
	var axis_v := Vector2(-axis_u.y, axis_u.x)
	var rel := ball_center - pivot
	var local_x := rel.dot(axis_u)
	var abs_y := absf(rel.dot(axis_v))

	var tangent_proj := local_x * _cos_alpha - abs_y * _sin_alpha
	var tangent_len := _axis_length * _cos_alpha

	var surface_distance: float
	if tangent_proj <= 0.0:
		surface_distance = rel.length() - _root_radius
	elif tangent_proj >= tangent_len:
		var tip_center := pivot + axis_u * _axis_length
		surface_distance = (ball_center - tip_center).length() - _tip_radius
	else:
		surface_distance = local_x * _sin_alpha + abs_y * _cos_alpha - _root_radius

	return surface_distance - ball_radius


func _build_contact_if_approaching(
	ball_center: Vector2,
	ball_velocity: Vector2,
	offset: float,
	omega: float,
	fraction: float,
	penetration: float,
) -> Contact:
	var pivot := global_position
	var world_axis_angle := global_rotation + offset + _axis_local_angle
	var axis_u := Vector2.from_angle(world_axis_angle)
	var axis_v := Vector2(-axis_u.y, axis_u.x)
	var rel := ball_center - pivot
	var local_x := rel.dot(axis_u)
	var local_y := rel.dot(axis_v)

	var side_sign: float
	if not is_zero_approx(local_y):
		side_sign = 1.0 if local_y > 0.0 else -1.0
	elif not is_zero_approx(omega):
		side_sign = 1.0 if omega > 0.0 else -1.0
	else:
		side_sign = 1.0 if mirrored else -1.0

	var abs_y := absf(local_y)
	var tangent_proj := local_x * _cos_alpha - abs_y * _sin_alpha
	var tangent_len := _axis_length * _cos_alpha

	var normal: Vector2
	var contact_point: Vector2
	if tangent_proj <= 0.0:
		var dist_root := rel.length()
		normal = rel / dist_root if not is_zero_approx(dist_root) else axis_v * side_sign
		contact_point = pivot + normal * _root_radius
	elif tangent_proj >= tangent_len:
		var tip_center := pivot + axis_u * _axis_length
		var rel_tip := ball_center - tip_center
		var dist_tip := rel_tip.length()
		normal = rel_tip / dist_tip if not is_zero_approx(dist_tip) else axis_u
		contact_point = tip_center + normal * _tip_radius
	else:
		normal = axis_u * _sin_alpha + axis_v * (side_sign * _cos_alpha)
		var surface_distance := local_x * _sin_alpha + abs_y * _cos_alpha - _root_radius
		contact_point = ball_center - normal * surface_distance

	var surface_velocity := _surface_velocity_at(contact_point, omega)
	var rel_normal_speed := (ball_velocity - surface_velocity).dot(normal)
	if rel_normal_speed >= 0.0 or is_zero_approx(rel_normal_speed):
		return null

	return Contact.new(fraction, contact_point, normal, surface_velocity, penetration)


func _surface_velocity_at(world_point: Vector2, omega: float) -> Vector2:
	var offset := world_point - global_position
	return Vector2(-omega * offset.y, omega * offset.x)


func _offset_at_ratio(time_ratio: float) -> float:
	if _plan_stop_ratio <= 0.0:
		return _plan_end_offset
	var clamped := minf(time_ratio, _plan_stop_ratio)
	return _plan_start_offset + _plan_angular_velocity * (_step_delta * clamped)


func _sync_physics_body() -> void:
	_body.rotation = _current_offset
	_body.force_update_transform()


func _compute_hull() -> PackedVector2Array:
	var dir_x := -1.0 if mirrored else 1.0
	var tip_x := dir_x * config.length
	var tip_center := Vector2(tip_x, _tip_radius - _root_radius)

	# 静止時上面の2端点を厳密に y = -_root_radius に置き、両端円のサンプル点と凸包を取る。
	var samples := PackedVector2Array(
		[
			Vector2(0.0, -_root_radius),
			Vector2(tip_x, -_root_radius),
		]
	)
	for index in _CIRCLE_SAMPLES:
		if index == _TOP_SAMPLE_INDEX:
			continue
		var unit := Vector2.from_angle(TAU * float(index) / float(_CIRCLE_SAMPLES))
		samples.append(unit * _root_radius)
		samples.append(tip_center + unit * _tip_radius)

	var hull := Geometry2D.convex_hull(samples)
	if hull.size() > 1 and hull[0].is_equal_approx(hull[-1]):
		hull.resize(hull.size() - 1)
	return PlayfieldGeometry.normalize_clockwise(hull)


## 回転連続掃引で検出された接触情報。
class Contact:
	extends RefCounted
	var fraction: float
	var point: Vector2
	var normal: Vector2
	var surface_velocity: Vector2
	var penetration: float

	func _init(
		p_fraction: float,
		p_point: Vector2,
		p_normal: Vector2,
		p_surface_velocity: Vector2,
		p_penetration: float,
	) -> void:
		fraction = p_fraction
		point = p_point
		normal = p_normal
		surface_velocity = p_surface_velocity
		penetration = p_penetration
