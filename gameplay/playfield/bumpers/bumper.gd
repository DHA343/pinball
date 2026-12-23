@tool
extends "res://gameplay/playfield/playfield_object.gd"

signal hit(point: Vector2)

const BumperFlash = preload("res://gameplay/playfield/bumpers/bumper_flash.gd")
const RADIUS_RANGE := Vector2(4, 120)

@export_group("Shape")
@export_range(RADIUS_RANGE.x, RADIUS_RANGE.y, DIMENSION_STEP, "suffix:px") var radius: float = 22.0:
	set(value):
		if (
			not is_finite(value)
			or value < RADIUS_RANGE.x
			or value > RADIUS_RANGE.y
			or radius == value
		):
			return
		radius = value
		if is_instance_valid(_circle):
			_circle.radius = radius
		queue_redraw()
		edited.emit()
@export_group("Physics")
@export_range(0, 3000, 10, "or_greater", "suffix:px/s") var min_rebound_speed: float = 1000.0:
	set(value):
		if not is_finite(value) or value < 0.0 or min_rebound_speed == value:
			return
		min_rebound_speed = value
		edited.emit()

var _circle: CircleShape2D
var _field: Playfield
var _flash: BumperFlash


func _enter_tree() -> void:
	_field = get_playfield()
	if _field:
		_field.register_bumper(self)


func _exit_tree() -> void:
	if _field:
		_field.unregister_bumper(self)
		_field = null


func _ready() -> void:
	super._ready()
	var collider: CollisionShape2D = $CollisionShape2D
	_circle = collider.shape.duplicate() as CircleShape2D
	_circle.radius = radius
	collider.shape = _circle
	collider.debug_color = Color.TRANSPARENT


func _draw() -> void:
	if Engine.is_editor_hint() and editor_outline:
		return
	draw_circle(Vector2.ZERO, radius, Color("#5eaf83"), true, -1, true)


func rebound_velocity(velocity: Vector2, normal: Vector2) -> Vector2:
	var incoming := -velocity.dot(normal)
	if incoming <= 0.0:
		return velocity
	var outgoing := maxf(incoming, min_rebound_speed)
	return velocity + normal * (incoming + outgoing)


func trigger_hit(point: Vector2) -> void:
	if not is_instance_valid(_flash):
		_flash = BumperFlash.new()
		_flash.name = "Flash"
		add_child(_flash)
	_flash.play(radius)
	hit.emit(point)
