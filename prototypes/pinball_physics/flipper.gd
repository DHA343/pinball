## 一定角速度で回転するフリッパー。1ステップ回転連続掃引と2点間角度補間を持つ。
extends Node2D

enum FlipperSide {
	LEFT,
	RIGHT,
}

const BallVelocityScript = preload("ball_velocity.gd")

const _SWEEP_TOLERANCE: float = 0.05
const _MAX_SPLIT_ITERATIONS: int = 128
const _CAPSULE_ARC_STEPS: int = 8

@export var side: FlipperSide = FlipperSide.LEFT
@export_range(40.0, 500.0, 1.0, "suffix:px") var length: float = 250.0
@export_range(4.0, 80.0, 1.0, "suffix:px") var root_radius: float = 18.0
@export_range(4.0, 80.0, 1.0, "suffix:px") var tip_radius: float = 9.0
## 水平を 0 とし、下向きを正とする待機角。
@export_range(-60.0, 60.0, 1.0, "suffix:°") var rest_angle_deg: float = 25.0
## 水平を 0 とし、上向きを負とする振り上げ角。
@export_range(-60.0, 60.0, 1.0, "suffix:°") var active_angle_deg: float = -18.0
@export_range(60.0, 2000.0, 10.0, "suffix:°/s") var angular_speed_deg: float = 600.0
@export_range(0.0, 2.0, 0.01) var restitution: float = 0.6

var _capsule_outline: PackedVector2Array = PackedVector2Array()
var _previous_angle: float = 0.0
var _current_angle: float = 0.0
var _step_delta: float = 0.0
var _plan_start_angle: float = 0.0
var _plan_end_angle: float = 0.0
var _plan_angular_velocity: float = 0.0
var _plan_stop_ratio: float = 0.0

@onready var _physics_body: AnimatableBody2D = $PhysicsBody
@onready var _body_shape: CollisionShape2D = $PhysicsBody/CollisionShape2D


func _ready() -> void:
	assert(
		absf(root_radius - tip_radius) < length,
		"Flipper radii difference must be less than length.",
	)
	_physics_body.sync_to_physics = false
	_rebuild_body_shape()
	reset_pose()


## 現在の待機角へ姿勢と補間履歴をリセットする。
func reset_pose() -> void:
	var rest := _to_world_angle(deg_to_rad(rest_angle_deg))
	_previous_angle = rest
	_current_angle = rest
	_plan_start_angle = rest
	_plan_end_angle = rest
	_plan_angular_velocity = 0.0
	_plan_stop_ratio = 0.0
	_sync_physics_body()


## 1物理ステップ分の回転計画を作成する。
func plan_step(pressed: bool, delta: float) -> void:
	assert(delta > 0.0, "delta must be positive.")
	_step_delta = delta
	_plan_start_angle = _current_angle
	var target_local := deg_to_rad(active_angle_deg if pressed else rest_angle_deg)
	var target_angle := _to_world_angle(target_local)
	var max_angular_speed := deg_to_rad(angular_speed_deg)
	var max_delta_angle := max_angular_speed * delta
	_plan_end_angle = move_toward(_plan_start_angle, target_angle, max_delta_angle)

	var angle_diff := _plan_end_angle - _plan_start_angle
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
		"sweep_step requires a positive interval after plan_step.",
	)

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
func handle_contact(contact: Contact, velocity: BallVelocityScript) -> void:
	_apply_hit_response(contact, velocity)


## 計画した終了角を確定し、物理ボディ同期と2点間補間用の履歴を更新する。
func commit_step() -> void:
	_previous_angle = _plan_start_angle
	_current_angle = _plan_end_angle
	_sync_physics_body()


## 現在の描画フレーム向けに補間済みのワールド角度を返す。
func get_interpolated_angle() -> float:
	return lerpf(_previous_angle, _current_angle, Engine.get_physics_interpolation_fraction())


## 物理判定と同一のテーパーカプセル輪郭をローカル座標で返す。
func get_capsule_outline() -> PackedVector2Array:
	if _capsule_outline.is_empty():
		_capsule_outline = _build_capsule_outline()
	return _capsule_outline


## 打球応答の境界。将来の位置補正や方向変換はこの境界内で拡張する。
func _apply_hit_response(contact: Contact, velocity: BallVelocityScript) -> void:
	velocity.bounce(contact.normal, restitution, contact.surface_velocity)


func _sweep_constant_segment(
	ball_start: Vector2,
	ball_radius: float,
	ball_motion: Vector2,
	ball_velocity: Vector2,
	u0: float,
	u1: float,
	omega: float,
) -> Contact:
	var angle0 := _angle_at_ratio(u0)
	var angle1 := _angle_at_ratio(u1)
	var delta_angle := angle1 - angle0
	var lipschitz_k := ball_motion.length() + length * absf(delta_angle)

	var f0 := _evaluate_distance(ball_start, ball_radius, angle0)
	if f0 <= _SWEEP_TOLERANCE:
		var start_contact := _build_contact_if_approaching(
			ball_start,
			ball_velocity,
			angle0,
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

	var f1 := _evaluate_distance(ball_start + ball_motion, ball_radius, angle1)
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
				var hit_angle := lerpf(angle0, angle1, hit_t)
				var contact := _build_contact_if_approaching(
					hit_pos,
					ball_velocity,
					hit_angle,
					omega,
					hit_t,
					maxf(-fa, 0.0),
				)
				if contact != null:
					return contact
			continue

		var mid := 0.5 * (a + b)
		var mid_pos := ball_start + ball_motion * mid
		var mid_angle := lerpf(angle0, angle1, mid)
		var fm := _evaluate_distance(mid_pos, ball_radius, mid_angle)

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
	world_angle: float,
) -> float:
	var pivot := global_position
	var axis_u := Vector2.from_angle(world_angle)
	var axis_v := Vector2(-axis_u.y, axis_u.x)
	var rel := ball_center - pivot
	var local_x := rel.dot(axis_u)
	var abs_y := absf(rel.dot(axis_v))

	var dr := root_radius - tip_radius
	var sin_alpha := dr / length
	var cos_alpha := sqrt(maxf(1.0 - sin_alpha * sin_alpha, 0.0))
	var tangent_proj := local_x * cos_alpha - abs_y * sin_alpha
	var tangent_len := length * cos_alpha

	var surface_distance: float
	if tangent_proj <= 0.0:
		surface_distance = rel.length() - root_radius
	elif tangent_proj >= tangent_len:
		var tip_center := pivot + axis_u * length
		surface_distance = (ball_center - tip_center).length() - tip_radius
	else:
		surface_distance = local_x * sin_alpha + abs_y * cos_alpha - root_radius

	return surface_distance - ball_radius


func _build_contact_if_approaching(
	ball_center: Vector2,
	ball_velocity: Vector2,
	world_angle: float,
	omega: float,
	fraction: float,
	penetration: float,
) -> Contact:
	var pivot := global_position
	var axis_u := Vector2.from_angle(world_angle)
	var axis_v := Vector2(-axis_u.y, axis_u.x)
	var rel := ball_center - pivot
	var local_x := rel.dot(axis_u)
	var local_y := rel.dot(axis_v)

	var dr := root_radius - tip_radius
	var sin_alpha := dr / length
	var cos_alpha := sqrt(maxf(1.0 - sin_alpha * sin_alpha, 0.0))

	var side_sign: float
	if not is_zero_approx(local_y):
		side_sign = 1.0 if local_y > 0.0 else -1.0
	elif not is_zero_approx(omega):
		side_sign = 1.0 if omega > 0.0 else -1.0
	else:
		side_sign = -1.0 if side == FlipperSide.LEFT else 1.0

	var abs_y := absf(local_y)
	var tangent_proj := local_x * cos_alpha - abs_y * sin_alpha
	var tangent_len := length * cos_alpha

	var normal: Vector2
	var contact_point: Vector2
	if tangent_proj <= 0.0:
		var dist_root := rel.length()
		normal = rel / dist_root if not is_zero_approx(dist_root) else axis_v * side_sign
		contact_point = pivot + normal * root_radius
	elif tangent_proj >= tangent_len:
		var tip_center := pivot + axis_u * length
		var rel_tip := ball_center - tip_center
		var dist_tip := rel_tip.length()
		normal = rel_tip / dist_tip if not is_zero_approx(dist_tip) else axis_u
		contact_point = tip_center + normal * tip_radius
	else:
		normal = axis_u * sin_alpha + axis_v * (side_sign * cos_alpha)
		var surface_distance := local_x * sin_alpha + abs_y * cos_alpha - root_radius
		contact_point = ball_center - normal * surface_distance

	var surface_velocity := _surface_velocity_at(contact_point, omega)
	var rel_normal_speed := (ball_velocity - surface_velocity).dot(normal)
	if rel_normal_speed >= 0.0 or is_zero_approx(rel_normal_speed):
		return null

	return Contact.new(fraction, contact_point, normal, surface_velocity, penetration)


func _surface_velocity_at(world_point: Vector2, omega: float) -> Vector2:
	var offset := world_point - global_position
	return Vector2(-omega * offset.y, omega * offset.x)


func _angle_at_ratio(time_ratio: float) -> float:
	if _plan_stop_ratio <= 0.0:
		return _plan_end_angle
	var clamped := minf(time_ratio, _plan_stop_ratio)
	return _plan_start_angle + _plan_angular_velocity * (_step_delta * clamped)


func _to_world_angle(local_angle: float) -> float:
	if side == FlipperSide.LEFT:
		return local_angle
	return PI - local_angle


func _sync_physics_body() -> void:
	_physics_body.rotation = _current_angle
	_physics_body.force_update_transform()


func _rebuild_body_shape() -> void:
	var polygon := ConvexPolygonShape2D.new()
	polygon.points = get_capsule_outline()
	_body_shape.shape = polygon


func _build_capsule_outline() -> PackedVector2Array:
	var dr := root_radius - tip_radius
	var sin_alpha := dr / length
	var alpha := asin(clampf(sin_alpha, -1.0, 1.0))
	var points := PackedVector2Array()

	# 先端側の円弧
	var tip_start := -PI * 0.5 + alpha
	var tip_end := PI * 0.5 - alpha
	for i in range(_CAPSULE_ARC_STEPS + 1):
		var a := lerpf(tip_start, tip_end, float(i) / float(_CAPSULE_ARC_STEPS))
		points.append(Vector2(length, 0.0) + Vector2.from_angle(a) * tip_radius)

	# 根元側の円弧
	var root_start := PI * 0.5 - alpha
	var root_end := 1.5 * PI + alpha
	for i in range(_CAPSULE_ARC_STEPS + 1):
		var a := lerpf(root_start, root_end, float(i) / float(_CAPSULE_ARC_STEPS))
		points.append(Vector2.from_angle(a) * root_radius)

	return points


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
