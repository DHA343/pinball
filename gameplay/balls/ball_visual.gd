extends Node2D
## Ball の4シグナルを一括購読して折れ線補間を計算し、Trail・Sphere へ反映する Visual 子ノード。

const BallSphere = preload("res://gameplay/balls/ball_sphere.gd")
const BallTrail = preload("res://gameplay/balls/ball_trail.gd")

var _pending_positions: PackedVector2Array = PackedVector2Array()
var _pending_ratios: PackedFloat32Array = PackedFloat32Array()
var _segment_positions: PackedVector2Array = PackedVector2Array()
var _segment_ratios: PackedFloat32Array = PackedFloat32Array()

@onready var _ball: Ball = get_parent() as Ball
@onready var _sphere: BallSphere = $Sphere
@onready var _trail: BallTrail = $Trail


func _ready() -> void:
	assert(_ball != null, "Parent must be a Ball.")
	top_level = true
	_ball.bounced.connect(_on_ball_bounced)
	_ball.moved.connect(_on_ball_moved)
	_ball.placed.connect(_on_ball_placed)
	_ball.despawned.connect(_on_ball_despawned)
	visible = _ball.is_active()


func _process(_delta: float) -> void:
	if not visible or _segment_positions.is_empty():
		return

	var fraction := Engine.get_physics_interpolation_fraction()
	var interpolated_position := _sample_polyline(fraction)
	global_position = interpolated_position
	_trail.update_display(interpolated_position, fraction)


func _on_ball_bounced(world_position: Vector2, time_ratio: float) -> void:
	_pending_positions.append(world_position)
	_pending_ratios.append(clampf(time_ratio, 0.0, 1.0))


func _on_ball_moved(previous_position: Vector2, current_position: Vector2, delta: float) -> void:
	_segment_positions.clear()
	_segment_ratios.clear()
	_segment_positions.append(previous_position)
	_segment_ratios.append(0.0)
	for i in range(_pending_positions.size()):
		_segment_positions.append(_pending_positions[i])
		_segment_ratios.append(_pending_ratios[i])
	_segment_positions.append(current_position)
	_segment_ratios.append(1.0)

	_trail.record_step(
		previous_position, current_position, _pending_positions, _pending_ratios, delta
	)
	_sphere.roll(current_position - previous_position, delta)

	_pending_positions.clear()
	_pending_ratios.clear()


func _on_ball_placed(world_position: Vector2) -> void:
	_pending_positions.clear()
	_pending_ratios.clear()
	_segment_positions = PackedVector2Array([world_position, world_position])
	_segment_ratios = PackedFloat32Array([0.0, 1.0])
	global_position = world_position
	visible = true
	_trail.clear()
	_sphere.reset()


func _on_ball_despawned() -> void:
	_pending_positions.clear()
	_pending_ratios.clear()
	_segment_positions.clear()
	_segment_ratios.clear()
	visible = false
	_trail.clear()


func _sample_polyline(fraction: float) -> Vector2:
	var count := _segment_positions.size()
	for i in range(count - 1):
		var t0 := _segment_ratios[i]
		var t1 := _segment_ratios[i + 1]
		if fraction <= t1 or i == count - 2:
			var span := t1 - t0
			if is_zero_approx(span):
				return _segment_positions[i + 1]
			var local_t := clampf((fraction - t0) / span, 0.0, 1.0)
			return _segment_positions[i].lerp(_segment_positions[i + 1], local_t)
	return _segment_positions[count - 1]
