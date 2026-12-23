@tool
class_name Ball
extends CharacterBody2D

signal bounced(point: Vector2, normal: Vector2)
signal traveled(start: Vector2, end: Vector2, start_time: float, end_time: float)
signal repositioned

const Flipper = preload("res://gameplay/playfield/flippers/flipper.gd")
const BallVisual = preload("res://gameplay/balls/ball_visual.gd")
const BallOutline = preload("res://gameplay/balls/ball_outline.gd")
const BallTrail = preload("res://gameplay/balls/ball_trail.gd")
const MAX_CONTACTS: int = BallMotion.MAX_CONTACTS
const CONTACT_MARGIN: float = BallMotion.CONTACT_MARGIN
const SWEEP_SEPARATION: float = BallMotion.SEPARATION_MARGIN

@export_range(6.0, 36.0, 1.5, "suffix:px") var radius: float = 15.0:
	set(value):
		if is_node_ready() and not Engine.is_editor_hint():
			global_position += global_transform.basis_xform(Vector2.DOWN * (value - radius))
		radius = value
		_refresh_shape()
@export var color: Color = Color(0.94, 0.95, 0.96):
	set(value):
		color = value
		queue_redraw()
@export_range(0.0, 4200.0, 30.0, "suffix:px/s²") var gravity: float = 2100.0
@export_range(300.0, 3600.0, 30.0, "suffix:px/s") var max_speed: float = 1950.0

@export_range(1, 8, 1, "or_greater") var substeps: int = 1:
	set(value):
		if value > 0:
			substeps = value

@export_group("Enemy Hit")
@export_range(0, 2, 0.01, "suffix:s") var flip_knockback_duration: float = 0.38
@export_range(0.0, 100.0, 1.0) var damage: float = 20.0
## 座標の3倍化で衝突速度も3倍になるため、速度あたりのダメージは1/3にする。
@export_range(0.0, 0.033333, 0.000333) var damage_per_speed: float = 0.005 / 3.0
@export_range(0.0, 3000.0, 30.0, "suffix:px/s") var knockback: float = 300.0
@export_range(0.0, 2.0, 0.05) var knockback_per_speed: float = 0.2
@export var hit_sound: SoundCue

@export_group("Appearance")
## 輪郭色。軌跡にグラデーションを使う場合、輪郭にもその先頭色を使う。
@export var aura_color: Color = Color.TRANSPARENT:
	set(value):
		aura_color = value
		if _aura_outline != null:
			_aura_outline.tint = value

## ワールド座標上の円の中心。ルート原点は接地点に置く。
var center_position: Vector2:
	get:
		return to_global(Vector2.UP * radius)
	set(value):
		global_position = value + global_transform.basis_xform(Vector2.DOWN * radius)

var active: bool = true
var last_contact: Vector2 = Vector2.ZERO
var last_normal: Vector2 = Vector2.ZERO
var _sweep := CircleSweep.new()
var _motion := BallMotion.new(self)
var _physics_time: float = 0.0
var _knockback_expires_at: float = -INF
var _drained_visuals: Array[CanvasItem]

@onready var _collision: CollisionShape2D = $CollisionShape2D
@onready var _shadow: DropShadow = get_node_or_null("DropShadow") as DropShadow
@onready var _sphere: BallVisual = get_node_or_null("Sphere") as BallVisual
@onready var _aura_outline: BallOutline = get_node_or_null("Outline") as BallOutline
@onready var _trail: BallTrail = get_node_or_null("Trail") as BallTrail


static func reflected_velocity(
	incoming: Vector2,
	normal: Vector2,
	restitution: float,
	surface_velocity: Vector2,
) -> Vector2:
	return BallMotion.reflected_velocity(incoming, normal, restitution, surface_velocity)


func _ready() -> void:
	_motion.contact_recorded = _record_contact
	_motion.trajectory_changed = _on_trajectory_changed
	_refresh_shape()
	if _aura_outline != null:
		_aura_outline.tint = aura_color
	if _sphere != null and not Engine.is_editor_hint():
		traveled.connect(_sphere.record_travel)
		repositioned.connect(_sphere.reset_roll)
	if _trail != null and not Engine.is_editor_hint():
		_trail.delay_provider = get_interpolation_delay
		traveled.connect(_trail.record_travel)
		repositioned.connect(_trail.clear)
		_trail.head_color_changed.connect(_on_trail_head_color_changed)
		_trail.sync_head_color()


func _draw() -> void:
	if active and _sphere == null:
		draw_circle(Vector2.UP * radius, radius, color)


func drain() -> void:
	active = false
	if _sphere != null:
		_sphere.set_knockback_active(false)
	# ワールド座標系の演出は、ボールがプレイ領域を離れた後も寿命まで再生できる。
	for child in get_children():
		var visual := child as CanvasItem
		if visual != null and not visual.top_level and visual.visible:
			visual.hide()
			_drained_visuals.append(visual)
	queue_redraw()


func reset_at(point: Vector2, initial_velocity: Vector2 = Vector2.ZERO) -> void:
	_motion.reset()
	center_position = point
	velocity = initial_velocity.limit_length(max_speed)
	active = true
	visible = true
	for visual in _drained_visuals:
		visual.show()
	_drained_visuals.clear()
	queue_redraw()
	last_normal = Vector2.ZERO
	_sweep.clear()
	_physics_time = 0.0
	_knockback_expires_at = -INF
	_sync_motion()
	force_update_transform()
	reset_physics_interpolation()
	repositioned.emit()


## 最新の物理状態と表示中の状態の時間差（秒）。
func get_interpolation_delay() -> float:
	if not is_physics_interpolated_and_enabled():
		return 0.0
	return get_physics_process_delta_time() * (1.0 - Engine.get_physics_interpolation_fraction())


func get_ignored_flippers() -> Array[Flipper]:
	return _motion.ignored_flippers()


func get_collision_shape() -> Shape2D:
	return _collision.shape


func bounce(normal: Vector2, restitution: float, surface_velocity: Vector2 = Vector2.ZERO) -> void:
	velocity = (
		BallMotion
		. reflected_velocity(velocity, normal, restitution, surface_velocity)
		. limit_length(max_speed)
	)


func rebound(normal: Vector2, min_speed: float) -> void:
	var incoming := -velocity.dot(normal)
	if incoming <= 0.0:
		return
	var outgoing := maxf(incoming, min_speed)
	velocity = (velocity + normal * (incoming + outgoing)).limit_length(max_speed)


func apply_impulse(impulse: Vector2) -> void:
	velocity = (velocity + impulse).limit_length(max_speed)


func scale_velocity(factor: float) -> void:
	velocity = (velocity * factor).limit_length(max_speed)


func advance(
	delta: float,
	swings: Array[Flipper.Swing] = [],
	hurtboxes: Array[Hurtbox] = [],
) -> void:
	if active:
		_advance_motion(delta, swings, hurtboxes)
	_advance_visuals(delta)


func can_apply_flip_knockback(hit_time: float = 0.0) -> bool:
	return active and _physics_time + hit_time < _knockback_expires_at


func _on_segment_traveled(
	start: Vector2,
	end: Vector2,
	start_time: float,
	end_time: float,
	hurtboxes: Array[Hurtbox],
) -> void:
	var impact_speed := velocity.length()
	for contact: CircleSweep.Contact in _sweep.detect(start, end, radius, hurtboxes):
		if not is_instance_valid(contact.hurtbox):
			continue
		var hit_time := lerpf(start_time, end_time, contact.fraction)
		var reaction := (
			HitData.Reaction.KNOCKBACK
			if can_apply_flip_knockback(hit_time)
			else HitData.Reaction.STAGGER
		)
		var direction := (
			-contact.normal if contact.normal != Vector2.ZERO else velocity.normalized()
		)
		var impulse := direction * (knockback + impact_speed * knockback_per_speed)
		var hit := HitData.new(
			self, damage + impact_speed * damage_per_speed, contact.point, reaction, impulse
		)
		if contact.hurtbox.receive_hit(hit) and hit_sound != null:
			Sound.request(SoundRequest.new(hit_sound, contact.point, self))
	if not (end - start).is_zero_approx():
		traveled.emit(start, end, start_time, end_time)


func _on_trajectory_changed(is_flip: bool, time_in_step: float) -> void:
	_knockback_expires_at = (
		_physics_time + time_in_step + flip_knockback_duration if is_flip else -INF
	)


func _on_trail_head_color_changed(head_color: Color) -> void:
	aura_color = head_color


func _advance_motion(
	delta: float,
	swings: Array[Flipper.Swing],
	hurtboxes: Array[Hurtbox],
) -> void:
	_sync_motion()
	_motion.segment_traveled = _on_segment_traveled.bind(hurtboxes)
	_motion.advance(delta, swings, substeps)
	_motion.segment_traveled = Callable()
	_physics_time += delta


func _advance_visuals(delta: float) -> void:
	if active and _sphere != null:
		_sphere.finish_step(delta)
		_sphere.set_knockback_active(can_apply_flip_knockback())
	if _trail != null:
		# top_level の軌跡がボール本体に重ならないよう、一段奥に描く。
		_trail.z_index = z_index - 1
		_trail.advance(delta)


func _record_contact(point: Vector2, normal: Vector2) -> void:
	last_contact = point
	last_normal = normal
	bounced.emit(point, normal)


func _refresh_shape() -> void:
	queue_redraw()
	if not is_node_ready():
		return
	var shape := CircleShape2D.new()
	shape.radius = radius
	_collision.shape = shape
	var local_center := Vector2.UP * radius
	_collision.position = local_center
	if _shadow != null:
		_shadow.size = Vector2(1.5, 0.6) * radius
	if _sphere != null:
		_sphere.radius = radius
		_sphere.position = local_center
	if _aura_outline != null:
		_aura_outline.radius = radius
		_aura_outline.position = local_center
	if _trail != null and not Engine.is_editor_hint():
		_trail.radius = radius


func _sync_motion() -> void:
	_motion.radius = radius
	_motion.center_offset = Vector2.UP * radius
	_motion.gravity = gravity
	_motion.max_speed = max_speed
