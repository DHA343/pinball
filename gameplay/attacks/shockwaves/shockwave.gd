class_name Shockwave
extends Node2D

@export_range(60.0, 480.0, 6.0, "suffix:px") var max_radius: float = 210.0
@export_range(0.05, 0.6, 0.01, "suffix:s") var duration: float = 0.2
@export_range(0.0, 100.0, 1.0) var damage: float = 15.0
@export_range(0.0, 2400.0, 30.0, "suffix:px/s") var knockback: float = 600.0
@export var fill_color: Color = Color(0.35, 0.8, 1.0, 0.18)
@export var outline_color: Color = Color(0.65, 0.95, 1.0, 0.9)

var _radius: float = 0.0
var _elapsed: float = 0.0
var _contacts: CircleSweep = CircleSweep.new()
var _attempted: Dictionary[int, bool] = {}


func _draw() -> void:
	if _radius <= 0.0:
		return
	var opacity := 1.0 - _elapsed / duration if duration > 0.0 else 0.0
	draw_circle(Vector2.ZERO, _radius, Color(fill_color, fill_color.a * opacity))
	draw_circle(
		Vector2.ZERO, _radius, Color(outline_color, outline_color.a * opacity), false, 6.0, true
	)


func advance(delta: float, hurtboxes: Array[Hurtbox]) -> void:
	if delta <= 0.0:
		return
	if duration <= 0.0:
		queue_free()
		return
	_elapsed = minf(_elapsed + delta, duration)
	var remaining_ratio := 1.0 - _elapsed / duration
	_radius = max_radius * (1.0 - remaining_ratio * remaining_ratio)
	var position_in_world := global_position
	for contact: CircleSweep.Contact in _contacts.detect(
		position_in_world, position_in_world, _radius, hurtboxes
	):
		if _attempted.has(contact.id) or not is_instance_valid(contact.hurtbox):
			continue
		_attempted[contact.id] = true
		var direction := -contact.normal if contact.normal != Vector2.ZERO else Vector2.RIGHT
		(
			contact
			. hurtbox
			. receive_hit(
				(
					HitData
					. new(
						self,
						damage,
						contact.point,
						HitData.Reaction.KNOCKBACK,
						direction * knockback,
					)
				)
			)
		)
	queue_redraw()
	if _elapsed >= duration:
		queue_free()
