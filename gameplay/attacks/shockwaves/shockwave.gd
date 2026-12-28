class_name Shockwave
extends Node2D

@export_range(60.0, 480.0, 6.0, "suffix:px") var max_radius: float = 210.0
@export_range(0.05, 0.6, 0.01, "suffix:s") var duration: float = 0.2
@export_range(0.0, 100.0, 1.0) var damage: float = 15.0
@export_range(0.0, 2400.0, 30.0, "suffix:px/s") var knockback: float = 600.0
@export var fill_color: Color = Color(0.35, 0.8, 1.0, 0.18)
@export var outline_color: Color = Color(0.65, 0.95, 1.0, 0.9)

var is_active: bool = true

var _radius: float = 0.0
var _elapsed: float = 0.0
var _attempted: Dictionary[int, bool] = {}
var _shape: CircleShape2D

@onready var _hitbox: Hitbox = $Hitbox
@onready var _collision_shape: CollisionShape2D = $Hitbox/CollisionShape2D


func _ready() -> void:
	z_as_relative = false
	z_index = RenderLayers.LAYER_1_ATTACKS
	_shape = _collision_shape.shape as CircleShape2D
	assert(_shape != null, "CollisionShape2D must have a CircleShape2D.")
	_hitbox.monitoring = false
	_hitbox.hurtbox_detected.connect(_on_hurtbox_detected)


func _physics_process(delta: float) -> void:
	if not is_active or delta <= 0.0:
		return
	if duration <= 0.0:
		_finish()
		return
	_elapsed = minf(_elapsed + delta, duration)
	var remaining_ratio := 1.0 - _elapsed / duration
	_radius = max_radius * (1.0 - remaining_ratio * remaining_ratio)
	if _radius > 0.0:
		_shape.radius = _radius
		if not _hitbox.monitoring:
			_hitbox.monitoring = true
	queue_redraw()
	if _elapsed >= duration:
		_finish()


func _draw() -> void:
	if _radius <= 0.0:
		return
	var opacity := 1.0 - _elapsed / duration if duration > 0.0 else 0.0
	draw_circle(Vector2.ZERO, _radius, Color(fill_color, fill_color.a * opacity))
	draw_circle(
		Vector2.ZERO, _radius, Color(outline_color, outline_color.a * opacity), false, 6.0, true
	)


func _on_hurtbox_detected(hurtbox: Hurtbox) -> void:
	if not is_active or not is_instance_valid(hurtbox):
		return
	var id := hurtbox.get_instance_id()
	if _attempted.has(id):
		return
	_attempted[id] = true
	var target_pos := hurtbox.get_target_position()
	var direction := global_position.direction_to(target_pos)
	if direction.is_zero_approx():
		direction = Vector2.RIGHT
	(
		hurtbox
		. receive_hit(
			(
				HitData
				. new(
					self,
					damage,
					target_pos,
					HitData.Reaction.KNOCKBACK,
					direction * knockback,
				)
			)
		)
	)


func _finish() -> void:
	is_active = false
	_hitbox.set_deferred(&"monitoring", false)
	queue_free()
