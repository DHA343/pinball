class_name ShotPrediction
extends RefCounted
## ステップ確定後の Flipper 姿勢と Ball 状態から、無反射軌道で成立するフリッパー打球の初速を予測する。

var _query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
var _excluded: Array[RID] = []


## これからフリッパーを振り上げたときに成立する打球の初速ベクトルを返す。不成立時はゼロベクトルを返す。
func predict(ball: Ball, flippers: Array[Flipper], substeps: int = 2) -> Vector2:
	if ball == null or not ball.is_active:
		return Vector2.ZERO
	var shape := ball.get_collision_shape()
	if shape == null:
		return Vector2.ZERO

	var swings: Array[Flipper.Swing] = []
	var horizon := 0.0
	var ignored := ball.get_ignored_flippers()
	var excluded: Array[RID] = [ball.get_rid()]
	for exception_body in ball.get_collision_exceptions():
		excluded.append(exception_body.get_rid())

	for item in flippers:
		if not is_instance_valid(item):
			continue
		excluded.append(item.get_rid())
		if not ball.can_collide_with_flipper(item):
			continue
		var swing := item.plan_swing(true)
		if swing.stop > 0.0 or item in ignored:
			swings.append(swing)
			horizon = maxf(horizon, swing.stop)

	if horizon <= 0.0:
		return Vector2.ZERO

	_query.shape = shape
	_query.collision_mask = ball.collision_mask
	if excluded != _excluded:
		_excluded = excluded
		_query.exclude = excluded

	var position := ball.global_position
	var space := ball.get_world_2d().direct_space_state
	_query.transform = Transform2D(0.0, position)
	_query.motion = Vector2.ZERO
	if not space.intersect_shape(_query, 1).is_empty():
		return Vector2.ZERO

	var velocity := ball.velocity
	var elapsed := 0.0
	var tick := ball.get_physics_process_delta_time() / float(maxi(substeps, 1))
	if tick <= 0.0:
		return Vector2.ZERO

	while elapsed < horizon:
		for i in range(ignored.size() - 1, -1, -1):
			if (
				not is_instance_valid(ignored[i])
				or not ignored[i].overlaps_motion_range(position, ball.radius)
			):
				ignored.remove_at(i)

		var step := minf(tick, horizon - elapsed)
		velocity = BallMotion.step_velocity(velocity, step, ball.gravity, ball.max_speed)
		_query.transform = Transform2D(0.0, position)
		_query.motion = velocity * step
		var travel := space.cast_motion(_query)
		var collision_time := step * travel[0]
		var hit := (
			BallMotion
			. first_swing_contact(
				swings,
				position,
				velocity,
				ball.radius,
				elapsed,
				collision_time,
				ignored,
			)
		)
		if not hit.is_empty() and (travel[0] >= 1.0 or float(hit.time) < collision_time):
			var hit_flipper := hit.flipper as Flipper
			if hit_flipper != null and hit_flipper.is_flip_strike(hit, velocity):
				return hit_flipper.compute_rebound_velocity(velocity, hit).limit_length(
					ball.max_speed
				)
			return Vector2.ZERO
		if travel[0] < 1.0:
			return Vector2.ZERO
		position += _query.motion
		elapsed += step

	return Vector2.ZERO
