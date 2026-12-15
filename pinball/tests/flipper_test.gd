extends SceneTree

const MAIN: PackedScene = preload("res://main/main.tscn")
const STEP: float = 1.0 / 120.0
const Flipper = preload("res://experiments/playfield/flippers/flipper.gd")
const Wall = preload("res://experiments/playfield/walls/wall.gd")

var _main: Main
var _flippers: Array[Flipper]
var _checks: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_main = MAIN.instantiate() as Main
	(_main.get_node("EnemySpawner") as EnemySpawner).enabled = false
	root.add_child(_main)
	_main.set_physics_process(false)
	_main.get_node("ShotGuide").set_physics_process(false)
	_flippers = _main.field.get_flippers()
	await physics_frame
	await physics_frame

	_test_whole_update()
	for item in _flippers:
		_test_shot(item)
		_test_exceptions(item)
	_test_substeps()
	_test_custom_shots()
	await _test_suppression()
	await _test_native_then_sweep()
	for failure in _failures:
		printerr("FAIL: " + failure)
	print("Flipper checks: %d; failures: %d" % [_checks, _failures.size()])
	_main.queue_free()
	await process_frame
	quit(0 if _failures.is_empty() else 1)


func _test_whole_update() -> void:
	var ball := _main.ball
	ball.radius = 6.0
	_main.place_ball(Vector2(960, 650))
	Input.action_press(&"pinball_left")
	for delta: float in [1.0 / 60.0, 1.0 / 30.0]:
		var start := ball.center_position
		var outgoing := ball.velocity + Vector2.DOWN * ball.gravity * delta
		_main.advance(delta)
		_check(ball.velocity.is_equal_approx(outgoing)
			and ball.center_position.is_equal_approx(start + outgoing * delta),
			"Main must integrate one whole update at the caller's delta")
	Input.action_release(&"pinball_left")
	ball.radius = 24.0
	_main.reset_ball()


func _test_shot(item: Flipper) -> void:
	var ball := _main.ball
	ball.gravity = 0.0
	for other in _flippers:
		other.advance(1.0, false)
	var normal := item.global_transform.y * (1.0 if item.body_above_edge else -1.0)
	var edge := item.to_global(Vector2(item.length * 0.7, 0))
	_main.place_ball(edge + normal * (ball.radius + 2.0), -normal * 1000)
	_main.advance(STEP)
	_check(absf(ball.velocity.dot(normal) - 100.0) < 1.0, "Static flipper restitution")
	_check(not ball.can_apply_flip_knockback(), "No static strike")
	_main.place_ball(edge + normal * (ball.radius + 5.0), -normal * 350)
	var before := ball.center_position
	var predicted := _main.predict_shot()
	_check(predicted != Vector2.ZERO and ball.center_position == before, "Non-mutating prediction")
	Input.action_press(&"pinball_left")
	Input.action_press(&"pinball_right")
	_main.advance(STEP)
	Input.action_release(&"pinball_left")
	Input.action_release(&"pinball_right")
	_check(ball.velocity.distance_to(predicted) < 0.1, "Predicted and actual shots agree")
	_check(ball.can_apply_flip_knockback(), "Rising surface activates knockback")
	item.advance(1.0, true)
	_check(_main.predict_shot() == Vector2.ZERO, "Raised flipper has no strike")
	var swing := item.plan_motion(false)
	var pose := item.global_transform * item.shape_owner_get_transform(item.get_shape_owners()[0])
	var raised_normal := pose.y * (1.0 if item.body_above_edge else -1.0)
	var raised_edge := pose * Vector2(item.length * 0.7, 0)
	_main.place_ball(raised_edge + raised_normal * 26, -raised_normal * 3500)
	item.apply_motion(STEP, swing)
	ball.advance(STEP, [swing])
	_check(ball.last_normal != Vector2.ZERO and not ball.can_apply_flip_knockback(),
		"Descending contact responds without a strike")
	item.apply_motion(1.0, swing)
	var hit := item.sweep_motion(swing, edge + normal * 30, -normal * 1000, ball.radius, swing.stop, STEP)
	_check(not hit.is_empty() and absf(hit.time - 0.006) < 0.00001
		and hit.surface_velocity == Vector2.ZERO, "Interval after stop uses local time")
	_main.place_ball(edge + normal * (ball.radius - 2), normal * 300)
	ball.advance(STEP, [item.plan_motion(true)])
	_check(ball.center_position.distance_to(edge) > ball.radius, "Initial overlap separates")


func _test_exceptions(item: Flipper) -> void:
	var ball := _main.ball
	item.advance(1.0, false)
	var center := item.to_global(Vector2(item.length * 0.6, -25 if not item.body_above_edge else 25))
	_main.place_ball(center)
	ball.add_collision_exception_with(item)
	_check(_main.predict_shot() == Vector2.ZERO, "Prediction respects exception")
	ball.advance(STEP, [item.plan_motion(true)])
	_check(item in ball.get_collision_exceptions() and ball.velocity == Vector2.ZERO, "Exception retained")
	ball.remove_collision_exception_with(item)
	item.add_collision_exception_with(ball)
	_check(_main.predict_shot() == Vector2.ZERO, "Reverse exception")
	item.remove_collision_exception_with(ball)
	var mask := ball.collision_mask
	ball.collision_mask = 0
	_check(_main.predict_shot() == Vector2.ZERO, "Prediction respects mask")
	ball.collision_mask = mask


func _test_substeps() -> void:
	var ball := _main.ball
	ball.substeps = 0
	_check(ball.substeps == 1, "Reject zero substeps")
	var times: Array[float] = []
	var record := func(_a: Vector2, _b: Vector2, _start: float, end: float): times.append(end)
	ball.traveled.connect(record)
	for count in [1, 2, 4]:
		ball.substeps = count
		ball.gravity = 1200.0
		_main.place_ball(Vector2(960, 680))
		times.clear()
		_main.advance(STEP)
		var dy: float = 1200.0 * STEP * STEP * (count + 1) / (2.0 * count)
		_check(absf(ball.center_position.y - 680.0 - dy) < 0.001, "Substep gravity")
		_check(times.size() == count and is_equal_approx(times.back(), STEP), "Tick-relative travel")
		for i in times.size():
			_check(is_equal_approx(times[i], STEP * (i + 1) / count), "Monotonic travel times")
	ball.traveled.disconnect(record)
	ball.gravity = 0.0
	var item := _flippers[0]
	item.advance(1.0, false)
	item.advance(item.travel / item.raise_speed - STEP * 0.4, true)
	var swing := item.plan_motion(true)
	var end_pose := item.global_transform * item._pose(swing.target)
	var normal := -end_pose.y
	var end_edge := end_pose * Vector2(item.length * 0.65, 0)
	_main.place_ball(end_edge + normal * (ball.radius + 6.0), -normal * 1000.0)
	item.apply_motion(STEP, swing)
	ball.advance(STEP, [swing])
	_check(is_zero_approx(swing.velocity_at(STEP * 0.5)) and swing.velocity_at(STEP * 0.25) != 0,
		"Swing stops during the second substep")
	_check(absf(ball.velocity.dot(normal) - 100.0) < 0.1 and not ball.can_apply_flip_knockback(),
		"After stop the surface is stationary")
	item.advance(1.0, false)
	ball.substeps = 1


func _test_custom_shots() -> void:
	var ball := _main.ball
	var hits: Array[Vector2] = []
	var record := func(_point: Vector2, normal: Vector2): hits.append(normal)
	ball.bounced.connect(record)
	for count in [1, 2, 4]:
		ball.substeps = count
		var left := Vector2.ZERO
		for item in _flippers:
			item.advance(1.0, false)
			item.shot_mode = Flipper.ShotMode.CUSTOM
			item.root_speed = 300.0
			item.tip_speed = 600.0
			item.root_offset = -6.0
			item.tip_offset = 14.0
			var side := -1.0 if item.body_above_edge else 1.0
			var normal := -item.global_transform.y * side
			var edge := item.to_global(Vector2(item.length * 0.65, 0))
			_main.place_ball(edge + normal * (ball.radius + 12.0), -normal * 350.0)
			var hit := item.sweep(ball.center_position, ball.velocity, ball.radius, STEP, true)
			var physical := Motion.reflected_velocity(
				ball.velocity, hit.normal, item.restitution, hit.surface_velocity
			)
			var angle := deg_to_rad(-6.0 + 20.0 * hit.ratio) * side
			var expected := physical.normalized().rotated(angle) * (300.0 + 300.0 * float(hit.ratio))
			var predicted := _main.predict_shot()
			_check(predicted.distance_to(expected) < 0.1, "Specified speed and tip-relative angle")
			hits.clear()
			var swing := item.plan_motion(true)
			item.apply_motion(STEP, swing)
			ball.advance(STEP, [swing])
			_check(hits.size() == 1 and ball.velocity.distance_to(predicted) < 0.1, "One predicted strike")
			if side > 0.0:
				left = ball.velocity
			else:
				_check(ball.velocity.distance_to(Vector2(-left.x, left.y)) < 0.1, "Mirrored shots")
			_check(item in ball._motion.ignored_flippers(), "Ignore only the striker")
			_check(_main.predict_shot() == Vector2.ZERO, "Prediction ignores striker")
			ball.velocity = Vector2.ZERO
			for pressed in [true, true, false, false]:
				swing = item.plan_motion(pressed)
				item.apply_motion(0.05, swing)
				ball.advance(0.05, [swing])
				_check(item in ball._motion.ignored_flippers() and hits.size() == 1,
					"Suppression survives raising, holding and returning")
			ball.add_collision_exception_with(item)
			ball.velocity = normal * 2000.0
			ball.advance(0.09)
			_check(ball._motion.ignored_flippers().is_empty(), "Leave the full range")
			_check(item in ball.get_collision_exceptions(), "External exception retained")
			ball.remove_collision_exception_with(item)
			ball.velocity = -normal * 2000.0
			ball.advance(0.11)
			_check(ball.velocity.dot(normal) > 0.0 and hits.size() == 2, "Static collision resumes")
			item.shot_mode = Flipper.ShotMode.PHYSICS
	ball.bounced.disconnect(record)
	var item := _flippers[0]
	item.shot_mode = Flipper.ShotMode.CUSTOM
	item.root_speed = 5000.0
	item.tip_speed = 5000.0
	ball.gravity = 1500.0
	_main.place_ball(item.to_global(Vector2(165, -36)))
	var capped := _main.predict_shot()
	var swing := item.plan_motion(true)
	item.apply_motion(STEP, swing)
	ball.advance(STEP, [swing])
	_check(absf(capped.length() - ball.max_speed) < 0.01 and ball.velocity.distance_to(capped) < 0.1,
		"Last substep strike matches capped prediction with gravity")
	item.advance(1.0, false)
	item.shot_mode = Flipper.ShotMode.PHYSICS
	ball.gravity = 0.0
	ball.substeps = 1


func _test_suppression() -> void:
	var ball := _main.ball
	var item := Flipper.new()
	item.position = _main.field.to_local(Vector2(850, 750))
	item.length = 200.0
	item.shot_mode = Flipper.ShotMode.CUSTOM
	item.root_speed = 500.0
	item.tip_speed = 500.0
	item.root_offset = 0.0
	item.tip_offset = 0.0
	_main.field.add_child(item)
	var wall := Wall.new()
	wall.position = item.position + Vector2.UP * 68
	wall.outline.points = PackedVector2Array([Vector2(60, 0), Vector2(200, 0)])
	wall.outline.radii = PackedFloat32Array([0, 0])
	wall.outline.bulges = PackedFloat32Array([0, 0])
	wall.restitution = 1.0
	_main.field.add_child(wall)
	await physics_frame
	var start := item.global_position + Vector2(130, -29)
	_check(item.overlaps_motion(start, ball.radius), "Inside sweep")
	_check(not item.overlaps_motion(item.motion_bounds().position, 2.0), "Bounds are not the swept shape")
	for i in 2:
		item.advance(1.0, false)
		_main.place_ball(start)
		_check(ball._motion.ignored_flippers().is_empty(), "Reset clears ignored contacts")
		var swing := item.plan_motion(true)
		item.apply_motion(STEP, swing)
		ball.advance(STEP, [swing])
		_check(item in ball._motion.ignored_flippers(), "Slow strike suppresses contact")
		ball.advance(0.045)
		_check(ball.velocity.y > 0 and item in ball._motion.ignored_flippers(),
			"Wall reflection does not release the striker")
	# めり込みからの指定打球。分離を妨げる壁にも残り時間で衝突する。
	wall.position = item.position + Vector2.UP * 47.5
	await physics_frame
	for count in [1, 2, 4]:
		ball.substeps = count
		item.advance(1.0, false)
		var origin := item.global_position + Vector2(130, -22)
		_main.place_ball(origin)
		var swing := item.plan_motion(true)
		item.apply_motion(STEP, swing)
		ball.advance(STEP, [swing])
		_check(ball.velocity.distance_to(Vector2.DOWN * 500.0) < 1.0,
			"Wall reflects the specified shot without pinning")
		var expected := origin.y + STEP * 500.0 - 3.0
		_check(absf(ball.center_position.y - expected) < 0.15, "No separation from ignored flipper")
	ball.substeps = 1
	item.free()
	wall.free()
	_check(ball._motion.ignored_flippers().is_empty(), "Deleted flipper released")


func _test_native_then_sweep() -> void:
	var item := _flippers[0]
	var ball := _main.ball
	var edge := item.to_global(Vector2(item.length * 0.65, 0))
	var normal := -item.global_transform.y
	var wall := Wall.new()
	wall.transform = Transform2D(item.rotation, edge + normal * 64.0)
	wall.outline = Wall.Outline.new()
	wall.outline.points = PackedVector2Array([Vector2.LEFT * 80, Vector2.RIGHT * 80])
	wall.outline.radii = PackedFloat32Array([0, 0])
	wall.outline.bulges = PackedFloat32Array([0, 0])
	wall.restitution = 1.0
	_main.add_child(wall)
	await physics_frame
	_main.place_ball(edge + normal * 35.0, normal * 3600)
	_check(_main.predict_shot() == Vector2.ZERO, "Earlier wall blocks prediction")
	var normals: Array[Vector2] = []
	var record := func(_point: Vector2, n: Vector2) -> void: normals.append(n)
	ball.bounced.connect(record)
	Input.action_press(&"pinball_left")
	_main.advance(STEP)
	Input.action_release(&"pinball_left")
	ball.bounced.disconnect(record)
	_check(normals.size() >= 2 and normals[0].dot(normal) < -0.99
		and normals[1].dot(normal) > 0.99, "Wall then moving flipper in the same tick")
	_check(ball.velocity.length() <= ball.max_speed + 0.01, "Impact speed limit")
	_check(item not in ball.get_collision_exceptions(), "Temporary exception released")
	# 壁との隙間が直径まで狭まっても、分離と位置回復だけで反復上限に達しない。
	var tangent := item.global_transform.x
	for width in [52.0, 48.0, 46.0]:
		item.advance(1.0, false)
		wall.position = edge + normal * width
		await physics_frame
		_main.place_ball(edge + normal * 22.0, normal * 2500.0 + tangent * 300.0)
		var swing := item.plan_motion(true)
		item.apply_motion(STEP, swing)
		ball.advance(STEP, [swing])
		var offset := ball.center_position - edge
		_check(offset.dot(tangent) > 0.5, "Pinned ball advances along the wall")
		_check(offset.dot(normal) <= width - ball.radius + 0.1, "Separation respects the wall")
	wall.free()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
