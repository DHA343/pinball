class_name BallHitbox
extends Node
## 親 Ball の移動経路を CapsuleShape2D の物理クエリで貫通検出し、Hurtbox 接触を通知する。

signal hurtbox_detected(attacker: Node, hurtbox: Hurtbox, point: Vector2, impact_speed: float)

const _HURTBOX_COLLISION_MASK: int = 4
const _MAX_INTERSECT_RESULTS: int = 64

var _overlapping_ids: Dictionary[int, bool] = {}
var _capsule_shape: CapsuleShape2D = CapsuleShape2D.new()
var _end_circle_shape: CircleShape2D = CircleShape2D.new()
var _query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()

@onready var _ball: Ball = get_parent() as Ball


func _ready() -> void:
	assert(_ball != null, "Parent must be a Ball.")
	_query.collide_with_areas = true
	_query.collide_with_bodies = false
	_query.collision_mask = _HURTBOX_COLLISION_MASK
	_ball.placed.connect(_on_ball_placed)
	_ball.despawned.connect(_on_ball_despawned)
	_ball.moved.connect(_on_ball_moved)


## 接触追跡履歴を初期化する。
func reset() -> void:
	_overlapping_ids.clear()


func _on_ball_placed(_world_position: Vector2) -> void:
	reset()


func _on_ball_despawned() -> void:
	reset()


func _on_ball_moved(previous_position: Vector2, current_position: Vector2, _delta: float) -> void:
	_resolve_step(
		previous_position,
		current_position,
		_ball.get_radius(),
		_ball.get_velocity().length(),
	)


func _resolve_step(
	previous_position: Vector2,
	current_position: Vector2,
	radius: float,
	speed: float,
) -> void:
	var space_state := _ball.get_world_2d().direct_space_state
	var segment := current_position - previous_position
	var distance := segment.length()
	var angle := segment.angle() + PI * 0.5 if not is_zero_approx(distance) else 0.0

	_capsule_shape.radius = radius
	_capsule_shape.height = maxf(distance + radius * 2.0, radius * 2.0)
	_query.shape = _capsule_shape
	_query.transform = Transform2D(angle, (previous_position + current_position) * 0.5)

	var path_hits := space_state.intersect_shape(_query, _MAX_INTERSECT_RESULTS)
	if path_hits.size() >= _MAX_INTERSECT_RESULTS:
		push_error("Intersect shape result limit reached.")

	var emitted_ids: Dictionary[int, bool] = {}
	for hit in path_hits:
		var hurtbox := hit["collider"] as Hurtbox
		if hurtbox == null or not hurtbox.is_active():
			continue
		var hurtbox_id := hurtbox.get_instance_id()
		if _overlapping_ids.has(hurtbox_id) or emitted_ids.has(hurtbox_id):
			continue
		emitted_ids[hurtbox_id] = true
		var contact_point := (
			current_position
			if is_zero_approx(distance)
			else Geometry2D.get_closest_point_to_segment(
				hurtbox.global_position, previous_position, current_position
			)
		)
		hurtbox_detected.emit(_ball, hurtbox, contact_point, speed)

	_end_circle_shape.radius = radius
	_query.shape = _end_circle_shape
	_query.transform = Transform2D(0.0, current_position)

	var end_hits := space_state.intersect_shape(_query, _MAX_INTERSECT_RESULTS)
	if end_hits.size() >= _MAX_INTERSECT_RESULTS:
		push_error("Intersect shape result limit reached.")

	_overlapping_ids.clear()
	for hit in end_hits:
		var hurtbox := hit["collider"] as Hurtbox
		if hurtbox == null or not hurtbox.is_active():
			continue
		_overlapping_ids[hurtbox.get_instance_id()] = true
