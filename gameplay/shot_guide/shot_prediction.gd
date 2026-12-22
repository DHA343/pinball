class_name ShotPrediction
extends RefCounted

const Flipper = preload("res://gameplay/playfield/flippers/flipper.gd")

var _query := PhysicsShapeQueryParameters2D.new()
var _excluded: Array[RID] = []


func predict(ball: Ball, flippers: Array[Flipper]) -> Vector2:
	if not ball.active:
		return Vector2.ZERO
	var swings: Array[Flipper.Swing] = []
	var horizon := 0.0
	var ignored := ball._motion.ignored_flippers()
	var excluded: Array[RID] = [ball.get_rid()]
	for body in ball.get_collision_exceptions():
		excluded.append(body.get_rid())
	for item in flippers:
		if not BallMotion.can_collide(ball, item):
			excluded.append(item.get_rid())
			continue
		var swing := item.plan_motion(true)
		if swing.stop > 0.0 or item in ignored:
			swings.append(swing)
			horizon = maxf(horizon, swing.stop)
			excluded.append(item.get_rid())
	if horizon == 0.0:
		return Vector2.ZERO
	_query.shape = (ball.get_node("CollisionShape2D") as CollisionShape2D).shape
	_query.collision_mask = ball.collision_mask
	if excluded != _excluded:
		_excluded = excluded
		_query.exclude = excluded
	var position := ball.center_position
	var space := ball.get_world_2d().direct_space_state
	_query.transform = Transform2D(0.0, position)
	_query.motion = Vector2.ZERO
	# キャストは、クエリ形状と開始時点ですでに重なっているコライダーを検出対象から外す。
	if not space.intersect_shape(_query, 1).is_empty():
		return Vector2.ZERO

	var velocity := ball.velocity
	var elapsed := 0.0
	var tick := ball.get_physics_process_delta_time() / ball.substeps
	while elapsed < horizon:
		for i in range(ignored.size() - 1, -1, -1):
			if not ignored[i].overlaps_motion(position, ball.radius):
				ignored.remove_at(i)
		var step := minf(tick, horizon - elapsed)
		velocity = BallMotion.step_velocity(velocity, tick, ball.gravity, ball.max_speed)
		_query.transform = Transform2D(0.0, position)
		_query.motion = velocity * step
		var travel := space.cast_motion(_query)
		var collision_time := step * travel[0]
		var hit := BallMotion.first_contact(
			swings, position, velocity, ball.radius, elapsed, collision_time, ignored
		)
		if not hit.is_empty() and (travel[0] >= 1.0 or hit.time < collision_time):
			var approach_speed := BallMotion.flipper_approach_speed(velocity, hit)
			if BallMotion.is_flip_shot(hit, approach_speed):
				return BallMotion.flipper_velocity(velocity, hit, true).limit_length(ball.max_speed)
			return Vector2.ZERO
		if travel[0] < 1.0:
			return Vector2.ZERO
		position += _query.motion
		elapsed += step
	return Vector2.ZERO
