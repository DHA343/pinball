@tool
extends "res://gameplay/playfield/playfield_object.gd"

enum Direction {
	COUNTERCLOCKWISE = -1,
	CLOCKWISE = 1,
}
enum InputSide {
	LEFT,
	RIGHT,
}

enum ShotMode {
	PHYSICS,
	CUSTOM,
}

const FlipperVisual = preload("res://gameplay/playfield/flippers/flipper_visual.gd")
const CONTACT_EPSILON := 0.0001
const TIME_EPSILON := 1.0e-12
const DEFAULTS := {
	"root_at_end": false,
	"root_diameter": 30.0,
	"tip_diameter": 16.0,
	"travel": 45.0,
	"raise_speed": 720.0,
	"return_speed": 420.0,
	"restitution": 0.5,
	"direction": Direction.COUNTERCLOCKWISE,
	"input_side": InputSide.LEFT,
}
const SHOT_DEFAULTS := {
	"shot_mode": ShotMode.PHYSICS,
	"root_speed": 1400.0,
	"tip_speed": 2600.0,
	"root_offset": -12.0,
	"tip_offset": 12.0,
}
const LENGTH_RANGE := Vector2(24, 320)
const ANGULAR_SPEED_RANGE := Vector2(90, 1440)
const SHOT_SPEED_RANGE := Vector2(0, INF)
const SHOT_OFFSET_RANGE := Vector2(-180, 180)
const LIMITS := {
	"root_speed": SHOT_SPEED_RANGE,
	"tip_speed": SHOT_SPEED_RANGE,
	"root_offset": SHOT_OFFSET_RANGE,
	"tip_offset": SHOT_OFFSET_RANGE,
	"root_diameter": Vector2(4, 80),
	"tip_diameter": Vector2(4, 64),
	"travel": Vector2(0, 110),
	"raise_speed": ANGULAR_SPEED_RANGE,
	"return_speed": ANGULAR_SPEED_RANGE,
	"restitution": Vector2(0, 1),
}

@export_group("Shape")
@export_range(LENGTH_RANGE.x, LENGTH_RANGE.y, DIMENSION_STEP, "suffix:px") var length: float = 96.0:
	set(value):
		if length == value or not _in_range(value, LENGTH_RANGE):
			return
		length = value
		_rebuild()
		edited.emit()
@export_range(LIMITS.root_diameter.x, LIMITS.root_diameter.y, DIMENSION_STEP, "suffix:px")
var root_diameter: float = DEFAULTS.root_diameter:
	set(value):
		if root_diameter == value or not _in_range(value, LIMITS.root_diameter):
			return
		root_diameter = value
		_rebuild()
		edited.emit()
@export_range(LIMITS.tip_diameter.x, LIMITS.tip_diameter.y, DIMENSION_STEP, "suffix:px")
var tip_diameter: float = DEFAULTS.tip_diameter:
	set(value):
		if tip_diameter == value or not _in_range(value, LIMITS.tip_diameter):
			return
		tip_diameter = value
		_rebuild()
		edited.emit()
@export var body_above_edge: bool = false:
	set(value):
		if body_above_edge == value:
			return
		body_above_edge = value
		_rebuild()
		edited.emit()

@export_group("Motion")
@export_range(LIMITS.travel.x, LIMITS.travel.y, 1, "suffix:°") var travel: float = DEFAULTS.travel:
	set(value):
		if travel == value or not _in_range(value, LIMITS.travel):
			return
		travel = value
		edited.emit()
@export_range(ANGULAR_SPEED_RANGE.x, ANGULAR_SPEED_RANGE.y, 10, "suffix:°/s")
var raise_speed: float = DEFAULTS.raise_speed:
	set(value):
		if raise_speed == value or not _in_range(value, LIMITS.raise_speed):
			return
		raise_speed = value
		edited.emit()
@export_range(ANGULAR_SPEED_RANGE.x, ANGULAR_SPEED_RANGE.y, 10, "suffix:°/s")
var return_speed: float = DEFAULTS.return_speed:
	set(value):
		if return_speed == value or not _in_range(value, LIMITS.return_speed):
			return
		return_speed = value
		edited.emit()
@export_enum("Counterclockwise:-1", "Clockwise:1") var direction: int = DEFAULTS.direction:
	set(value):
		if direction == value or value not in Direction.values():
			return
		direction = value
		edited.emit()
@export_enum("Left", "Right") var input_side: int = DEFAULTS.input_side:
	set(value):
		if input_side == value or value not in InputSide.values():
			return
		input_side = value
		edited.emit()
@export_group("Physics")
@export_range(LIMITS.restitution.x, LIMITS.restitution.y, 0.01)
var restitution: float = DEFAULTS.restitution:
	set(value):
		if restitution == value or not _in_range(value, LIMITS.restitution):
			return
		restitution = value
		edited.emit()

@export_group("Shot")
## Custom Speed and Angle では、物理反発の結果を root_speed〜tip_speed・root_offset〜tip_offset で上書きする。
@export_enum("Physics", "Custom Speed and Angle") var shot_mode: int = SHOT_DEFAULTS.shot_mode:
	set(value):
		if shot_mode == value or value not in ShotMode.values():
			return
		shot_mode = value
		edited.emit()
@export_range(SHOT_SPEED_RANGE.x, 3600, 10, "or_greater", "suffix:px/s")
var root_speed: float = SHOT_DEFAULTS.root_speed:
	set(value):
		if root_speed == value or not _in_range(value, LIMITS.root_speed):
			return
		root_speed = value
		edited.emit()
@export_range(SHOT_SPEED_RANGE.x, 3600, 10, "or_greater", "suffix:px/s")
var tip_speed: float = SHOT_DEFAULTS.tip_speed:
	set(value):
		if tip_speed == value or not _in_range(value, LIMITS.tip_speed):
			return
		tip_speed = value
		edited.emit()
## Custom Speed and Angle 時の根元側での物理反発方向からの角度補正。正の値で先端側へ傾ける。
@export_range(SHOT_OFFSET_RANGE.x, SHOT_OFFSET_RANGE.y, 0.1, "suffix:°")
var root_offset: float = SHOT_DEFAULTS.root_offset:
	set(value):
		if root_offset == value or not _in_range(value, LIMITS.root_offset):
			return
		root_offset = value
		edited.emit()
## Custom Speed and Angle 時の先端側での物理反発方向からの角度補正。正の値で先端側へ傾ける。
@export_range(SHOT_OFFSET_RANGE.x, SHOT_OFFSET_RANGE.y, 0.1, "suffix:°")
var tip_offset: float = SHOT_DEFAULTS.tip_offset:
	set(value):
		if tip_offset == value or not _in_range(value, LIMITS.tip_offset):
			return
		tip_offset = value
		edited.emit()

var polygon: PackedVector2Array
var angular_velocity: float = 0.0
var _offset: float = 0.0
var _field: Playfield
var _collider: CollisionShape2D
var _visual: FlipperVisual
var _reach: float
var _configuring: bool = false
var _dirty: bool = false


static func opposite_input(side: int) -> int:
	return InputSide.RIGHT if side == InputSide.LEFT else InputSide.LEFT


static func defaults(above: bool) -> Dictionary:
	var settings := DEFAULTS.merged(SHOT_DEFAULTS)
	if above:
		settings.direction = Direction.CLOCKWISE
	return settings


static func _in_range(value: float, limits: Vector2) -> bool:
	return is_finite(value) and value >= limits.x and value <= limits.y


static func valid_settings(data: Variant) -> bool:
	if not data is Dictionary or not data.get("root_at_end") is bool:
		return false
	if not data.get("direction") is int or data.direction not in Direction.values():
		return false
	if not data.get("input_side") is int or data.input_side not in InputSide.values():
		return false
	var mode: Variant = data.get("shot_mode", SHOT_DEFAULTS.shot_mode)
	if not mode is int or mode not in ShotMode.values():
		return false
	for key: String in LIMITS:
		var value: Variant = data.get(key, SHOT_DEFAULTS.get(key))
		var limits: Vector2 = LIMITS[key]
		if typeof(value) not in [TYPE_FLOAT, TYPE_INT] or not _in_range(value, limits):
			return false
	return true


# gap = closing * t + acceleration * t² / 2 の正の解。桁落ちを避ける。
static func _safe_step(gap: float, closing: float, acceleration: float) -> float:
	if acceleration == 0.0:
		return gap / closing if closing > 0.0 else INF
	var root := sqrt(closing * closing + 2.0 * acceleration * gap)
	if closing < 0.0:
		return (root - closing) / acceleration
	return 2.0 * gap / (root + closing)


func _enter_tree() -> void:
	_field = get_playfield()
	if _field:
		_field.register_flipper(self)


func _exit_tree() -> void:
	if _field:
		_field.unregister_flipper(self)
		_field = null


func _ready() -> void:
	super._ready()
	if is_instance_valid(_collider):
		return
	_collider = CollisionShape2D.new()
	_collider.visible = not Engine.is_editor_hint()
	_collider.debug_color = Color("#71ddf568")
	_collider.shape = ConvexPolygonShape2D.new()
	add_child(_collider, false, Node.INTERNAL_MODE_BACK)
	_visual = FlipperVisual.new()
	_visual.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	add_child(_visual, false, Node.INTERNAL_MODE_BACK)
	_editor_outline_changed()
	_rebuild()


func _editor_outline_changed() -> void:
	if is_instance_valid(_visual):
		_visual.visible = not (Engine.is_editor_hint() and editor_outline)


func pivot() -> Vector2:
	return Vector2(0.0, root_diameter * (-0.5 if body_above_edge else 0.5))


func on_ball_contact(
	ball: Ball,
	normal: Vector2,
	_point: Vector2,
	_incoming_speed: float,
	_shape_index: int,
) -> void:
	ball.bounce(normal, restitution)


func configure(start: Vector2, end: Vector2, above: bool, settings: Dictionary) -> void:
	var chord := end - start
	var rest := Transform2D(chord.angle(), start)
	if transform != rest:
		transform = rest
	_configuring = true
	length = chord.length()
	body_above_edge = above
	for key: String in LIMITS:
		set(key, settings.get(key, SHOT_DEFAULTS.get(key)))
	direction = settings.direction
	input_side = settings.input_side
	shot_mode = settings.get("shot_mode", SHOT_DEFAULTS.shot_mode)
	_configuring = false
	if _dirty:
		_rebuild()


func _rebuild() -> void:
	if not _collider or _configuring:
		_dirty = true
		return
	_dirty = false
	polygon = contour()
	(_collider.shape as ConvexPolygonShape2D).points = polygon
	if is_instance_valid(_visual):
		_visual.polygon = polygon
	var axis := pivot()
	_reach = 0.0
	for point in polygon:
		_reach = maxf(_reach, point.distance_to(axis))
	_update_pose()


func contour() -> PackedVector2Array:
	var root_radius := root_diameter * 0.5
	var tip_radius := tip_diameter * 0.5
	var root_center := pivot()
	var tip_center := Vector2(length, tip_radius * signf(root_center.y))
	# 上辺の端点を厳密に y = 0 に置き、円周の近似点と合わせて凸包を取る。
	var samples := PackedVector2Array([Vector2.ZERO, Vector2(length, 0.0)])
	for index in 32:
		if index == (8 if body_above_edge else 24):
			continue
		var normal := Vector2.from_angle(TAU * index / 32.0)
		samples.append(root_center + root_radius * normal)
		samples.append(tip_center + tip_radius * normal)
	var hull := Geometry2D.convex_hull(samples)
	hull.resize(hull.size() - 1)
	return hull


func _target(pressed: bool) -> float:
	return direction * deg_to_rad(travel) if pressed else 0.0


func _pose(angle: float) -> Transform2D:
	var axis := pivot()
	return Transform2D(angle, axis - axis.rotated(angle))


func _update_pose() -> void:
	var pose := _pose(_offset)
	_collider.transform = pose
	if is_instance_valid(_visual):
		_visual.transform = pose


func plan_motion(pressed: bool) -> Swing:
	return _swing_from(_offset, pressed)


func _swing_from(angle: float, pressed: bool) -> Swing:
	var swing := Swing.new()
	swing.flipper = self
	swing.start = angle
	swing.target = _target(pressed)
	swing.raising = pressed
	var speed := deg_to_rad(raise_speed if pressed else return_speed)
	swing.omega = signf(swing.target - angle) * speed
	swing.stop = absf(swing.target - angle) / speed
	return swing


func advance(delta: float, pressed: bool) -> void:
	apply_motion(delta, plan_motion(pressed))


func apply_motion(delta: float, swing: Swing) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	angular_velocity = swing.velocity_at(delta)
	if swing.omega != 0.0:
		_offset = swing.angle_at(delta)
		_update_pose()


func adjusted_shot(physical: Vector2, ratio: float) -> Vector2:
	var speed := lerpf(root_speed, tip_speed, ratio)
	var angle := deg_to_rad(lerpf(root_offset, tip_offset, ratio))
	# 静止時の打球面から先端（ローカル +X）へ向かう回転を正とする。
	var sign_to_tip := -1.0 if body_above_edge else 1.0
	return physical.normalized().rotated(angle * sign_to_tip) * speed


func motion_bounds() -> Rect2:
	var axis := to_global(pivot())
	var bounds := Rect2(axis, Vector2.ZERO)
	var travel_angle := _target(true)
	for point in polygon:
		var arm := to_global(point) - axis
		bounds = bounds.expand(axis + arm).expand(axis + arm.rotated(travel_angle))
		for unit in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			var angle := arm.angle_to(unit)
			if angle * travel_angle >= 0.0 and absf(angle) <= absf(travel_angle):
				bounds = bounds.expand(axis + unit * arm.length())
	return bounds


func overlaps_motion(center: Vector2, radius: float) -> bool:
	var swing := _swing_from(0.0, true)
	return not sweep_motion(swing, center, Vector2.ZERO, radius, 0.0, swing.stop).is_empty()


func contact_at(center: Vector2, radius: float) -> Dictionary:
	if polygon.is_empty() or not center.is_finite() or not is_finite(radius) or radius < 0.0:
		return {}
	var pose := global_transform * _pose(_offset)
	var nearest := _nearest(center, pose)
	return _contact(nearest, pose, radius, angular_velocity, false, 0.0)


## 現在の姿勢から一定入力・等速直線運動を仮定する。時刻は秒、位置と速度はワールド座標。
func sweep(
	center: Vector2, velocity: Vector2, radius: float, duration: float, pressed: bool
) -> Dictionary:
	if duration == 0.0 and velocity.is_finite():
		var contact := contact_at(center, radius)
		if contact:
			contact.raising = pressed
		return contact
	return sweep_motion(plan_motion(pressed), center, velocity, radius, 0.0, duration)


func sweep_motion(
	swing: Swing, center: Vector2, velocity: Vector2, radius: float, elapsed: float, duration: float
) -> Dictionary:
	if polygon.is_empty() or not center.is_finite() or not velocity.is_finite():
		return {}
	if not is_finite(duration) or duration < 0.0 or not is_finite(radius) or radius < 0.0:
		return {}
	var origin := to_global(pivot())
	var end := center + velocity * duration
	if not end.is_finite():
		return {}
	var near := center
	if end != center:
		near = Geometry2D.get_closest_point_to_segment(origin, center, end)
	var span := _reach + radius + CONTACT_EPSILON
	if near.distance_squared_to(origin) > span * span:
		return {}

	var stop := maxf(swing.stop - elapsed, 0.0)
	var omega := swing.velocity_at(elapsed)
	var time := 0.0
	var linear_speed := velocity.length()
	var turning_end := center + velocity * minf(stop, duration)
	var max_distance := maxf(origin.distance_to(center), origin.distance_to(turning_end))
	var acceleration := omega * omega * max_distance + 2.0 * absf(omega) * linear_speed
	var rest := global_transform
	while true:
		omega = swing.velocity_at(elapsed + time)
		if omega == 0.0:
			acceleration = 0.0
		var pose := rest * _pose(swing.angle_at(elapsed + time))
		var position_at_time := center + velocity * time
		var nearest := _nearest(position_at_time, pose)
		var gap: float = nearest.distance - radius
		var normal: Vector2 = nearest.normal
		if gap <= CONTACT_EPSILON:
			return _contact(nearest, pose, radius, omega, swing.raising, time)
		if time >= duration:
			break
		# 回転座標系で円の中心が最近接辺の支持線まで進む最短時間を求める。
		# 回転停止をまたぐと速度が変わるため、停止位置でも必ず判定する。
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


func _nearest(center: Vector2, pose: Transform2D) -> Dictionary:
	var local := pose.basis_xform_inv(center - pose.origin)
	var point := Vector2.ZERO
	var normal := Vector2.ZERO
	var distance_squared := INF
	var inside := true
	for i in polygon.size():
		var a := polygon[i - 1]
		var b := polygon[i]
		var edge := b - a
		if edge.cross(local - a) < 0.0:
			inside = false
		var candidate := Geometry2D.get_closest_point_to_segment(local, a, b)
		var squared := local.distance_squared_to(candidate)
		if squared < distance_squared:
			distance_squared = squared
			point = candidate
			normal = edge.orthogonal()

	if not inside and local != point:
		normal = local - point
	normal = pose.basis_xform(normal.normalized())
	var distance := sqrt(distance_squared)
	return {"point": point, "normal": normal, "distance": -distance if inside else distance}


func _contact(
	nearest: Dictionary, pose: Transform2D, radius: float, omega: float, raising: bool, time: float
) -> Dictionary:
	var gap: float = nearest.distance - radius
	if gap > CONTACT_EPSILON:
		return {}
	var point: Vector2 = nearest.point
	var world_point := pose * point
	return {
		"flipper": self,
		"raising": raising,
		"point": world_point,
		"normal": nearest.normal,
		"pose": pose,
		"time": time,
		"depth": maxf(-gap, 0.0),
		"ratio": clampf(point.x / length, 0, 1),
		"surface_velocity": (to_global(pivot()) - world_point).orthogonal() * omega,
	}


class Swing:
	var flipper: StaticBody2D
	var start: float
	var target: float
	var omega: float
	var stop: float
	var raising: bool

	func angle_at(time: float) -> float:
		return target if time + TIME_EPSILON >= stop else start + omega * time

	func velocity_at(time: float) -> float:
		return 0.0 if time + TIME_EPSILON >= stop else omega
