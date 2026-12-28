extends Projectile
## 旋回時に減速し、接触中は外側へ旋回して離脱する誘導ミサイル。

enum Phase {
	START,
	PLAY,
	ESCAPE,
}

enum FollowMethod {
	VECTOR,
	ANGLE,
}

@export_group("Launch")
@export_range(1, 12, 1) var volley_size: int = 3
@export_range(0.0, 0.5, 0.01, "suffix:s") var shot_interval: float = 0.12
@export_range(0.0, 360.0, 1.0, "suffix:°") var spread_angle: float = 360.0
@export_range(0.0, 2400.0, 10.0, "suffix:px/s") var launch_speed_min: float = 420.0
@export_range(0.0, 2400.0, 10.0, "suffix:px/s") var launch_speed_max: float = 720.0
@export var straight_enabled: bool = true
@export_range(0.0, 1.0, 0.01, "suffix:s") var straight_duration: float = 0.3
@export_range(0.1, 2.5, 0.01) var straight_end_speed_scale: float = 0.36

@export_group("Homing")
## 追従方式。VECTOR は速度ベクトルを線形補間し、ANGLE は進行方向を角度補間する。
@export var follow_method: FollowMethod = FollowMethod.VECTOR
@export_range(0.5, 30.0, 0.5, "suffix:1/s") var follow_response: float = 7.0
@export var max_turn_enabled: bool = true
@export_range(30.0, 1800.0, 10.0, "suffix:°/s") var max_turn_rate: float = 1080.0

@export_group("TurnSpeed")
@export_range(100.0, 2400.0, 10.0, "suffix:px/s") var cruise_speed: float = 780.0
@export_range(1.0, 100.0, 1.0, "suffix:%") var min_speed_percent: float = 20.0
@export_range(0.25, 5.0, 0.05) var speed_curve_power: float = 2.0
@export_range(0.0, 1.0, 0.01, "suffix:s") var brake_time: float = 0.05
@export_range(0.0, 2.0, 0.01, "suffix:s") var recovery_time: float = 0.3

@export_group("Sway")
@export var sway_enabled: bool = false
@export_range(0.0, 60.0, 1.0, "suffix:°") var sway_angle: float = 22.0
@export_range(0.1, 6.0, 0.1, "suffix:Hz") var sway_frequency: float = 2.5
@export_range(0.0, 1.0, 0.01, "suffix:s") var sway_ramp_time: float = 0.15

@export_group("Escape")
@export_range(0.0, 1800.0, 10.0, "suffix:°/s") var escape_turn_min: float = 480.0
@export_range(0.0, 1800.0, 10.0, "suffix:°/s") var escape_turn_max: float = 960.0
@export_range(0.0, 0.3, 0.005, "suffix:s") var escape_ramp_time: float = 0.04
@export_range(0.0, 90.0, 1.0, "suffix:°") var escape_taper_angle: float = 30.0

var phase: Phase = Phase.PLAY

var _elapsed: float = 0.0
var _direction: Vector2 = Vector2.UP
var _entry: Vector2 = Vector2.ZERO
var _inward: Vector2 = Vector2.ZERO
var _tangent: Vector2 = Vector2.ZERO
var _escape_speed: float = 0.0
var _escape_turn_rate: float = 0.0
var _escape_started_at: float = 0.0
var _escape_rng: RandomNumberGenerator = RandomNumberGenerator.new()


func spawn(world_origin: Vector2, initial_velocity: Vector2, seed_value: float) -> void:
	super.spawn(world_origin, initial_velocity, seed_value)
	phase = Phase.START if straight_enabled and straight_duration > 0.0 else Phase.PLAY
	_direction = (
		initial_velocity.normalized() if not initial_velocity.is_zero_approx() else Vector2.UP
	)
	_entry = initial_velocity
	_elapsed = 0.0
	_escape_turn_rate = 0.0
	_escape_rng.seed = hash(seed_value) ^ 0x35CA9E


func _move(delta: float) -> void:
	if phase == Phase.ESCAPE and not _hitbox.has_overlapping_areas():
		phase = Phase.PLAY
	_elapsed += delta
	match phase:
		Phase.START:
			var t := smoothstep(0.0, straight_duration, _elapsed)
			_velocity = _entry * lerpf(1.0, straight_end_speed_scale, t)
			if _elapsed >= straight_duration:
				_resume()
		Phase.PLAY:
			_play(delta)
		Phase.ESCAPE:
			_escape(delta)
	global_position += _velocity * delta


func _on_hit(hurtbox: Hurtbox) -> void:
	state = State.STRAIGHT
	_target = null
	if not is_instance_valid(hurtbox) or not hurtbox.is_active():
		return
	# 密集地帯では最初の旋回方向を保つ。
	if phase == Phase.ESCAPE:
		return
	if phase == Phase.START:
		_resume()
	phase = Phase.ESCAPE
	_escape_started_at = _age
	_escape_speed = _velocity.length()
	var low := minf(escape_turn_min, escape_turn_max)
	var high := maxf(escape_turn_min, escape_turn_max)
	_escape_turn_rate = deg_to_rad(_escape_rng.randf_range(low, high))
	var to_target := global_position.direction_to(hurtbox.get_target_position())
	_inward = to_target if not to_target.is_zero_approx() else _direction
	var heading := _velocity.normalized() if not _velocity.is_zero_approx() else _direction
	var cross := _inward.cross(heading)
	var side := signf(cross)
	if is_zero_approx(cross):
		side = -1.0 if _visual_seed < PI else 1.0
	_tangent = _inward.rotated(side * PI / 2.0)


func _resume() -> void:
	phase = Phase.PLAY
	_elapsed = 0.0
	_entry = _velocity
	if not _velocity.is_zero_approx():
		_direction = _velocity.normalized()


func _play(delta: float) -> void:
	var alignment := 1.0
	if get_target() == null:
		_target = _find_target(INF)
	if get_target() != null:
		state = State.HOMING
		var desired := global_position.direction_to(_get_target_position())
		if not desired.is_zero_approx():
			alignment = clampf(_direction.dot(desired), -1.0, 1.0)
			_blend(desired, delta)
	else:
		state = State.STRAIGHT
	var speed := _turn_speed(_velocity.length(), alignment, delta)
	_velocity = _direction.rotated(_sway()) * speed


func _turn_speed(current: float, alignment: float, delta: float) -> float:
	var minimum := cruise_speed * min_speed_percent / 100.0
	var ratio := clampf((alignment + 1.0) * 0.5, 0.0, 1.0)
	var weight := pow(ratio, speed_curve_power)
	var target := lerpf(minimum, cruise_speed, weight)
	var seconds := brake_time if current > target else recovery_time
	if seconds <= 0.0 or minimum >= cruise_speed:
		return target
	return move_toward(current, target, (cruise_speed - minimum) * delta / seconds)


func _blend(desired: Vector2, delta: float) -> void:
	var amount := 1.0 - exp(-follow_response * delta)
	if follow_method == FollowMethod.ANGLE:
		var next := _direction.slerp(desired, amount)
		_rotate_direction(_direction.angle_to(next), delta)
	else:
		_blend_velocity(desired * cruise_speed, amount, delta)


func _blend_velocity(target_velocity: Vector2, amount: float, delta: float) -> void:
	# 反対向きのベクトルを正規化し続けると向きが変わらないため、補間中の長さを保つ。
	_entry = _entry.lerp(target_velocity, amount)
	if not _entry.is_zero_approx():
		_rotate_direction(_direction.angle_to(_entry), delta)


func _rotate_direction(turn: float, delta: float) -> void:
	if max_turn_enabled:
		var limit := deg_to_rad(max_turn_rate) * delta
		turn = clampf(turn, -limit, limit)
	_direction = _direction.rotated(turn)


func _escape(delta: float) -> void:
	var elapsed := _age - _escape_started_at + delta * 0.5
	var ramp := 1.0 if escape_ramp_time <= 0.0 else smoothstep(0.0, escape_ramp_time, elapsed)
	var sway := _sway()
	var heading := _direction.rotated(sway)
	if heading.dot(_inward) > 0.0:
		var turn := heading.angle_to(_tangent)
		var taper := (
			1.0
			if escape_taper_angle <= 0.0
			else smoothstep(0.0, deg_to_rad(escape_taper_angle), absf(turn))
		)
		var step := _escape_turn_rate * delta * ramp * taper
		_direction = _direction.rotated(clampf(turn, -step, step))
	_entry = _direction * _escape_speed
	_velocity = _entry.rotated(sway)


func _sway() -> float:
	if not sway_enabled or sway_angle <= 0.0:
		return 0.0
	var ramp := 1.0 if sway_ramp_time <= 0.0 else smoothstep(0.0, sway_ramp_time, _elapsed)
	var amplitude := deg_to_rad(sway_angle) * ramp
	return amplitude * sin(_elapsed * TAU * sway_frequency + _visual_seed)
