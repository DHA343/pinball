extends SceneTree

const TEST_STEP: float = 1.0 / 240.0

const Boundary = preload("res://experiments/playfield/boundary/boundary.gd")
const Bumper = preload("res://experiments/playfield/bumpers/bumper.gd")
const MAIN: PackedScene = preload("res://main/main.tscn")

var _main: Main
var _boundary: Boundary
var _ball: Ball
var _checks: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_main = MAIN.instantiate() as Main
	(_main.get_node("EnemySpawner") as EnemySpawner).enabled = false
	_main.get_node("WorldSoundOutput").free()
	root.add_child(_main)
	_main.set_physics_process(false)
	_boundary = _main.field.get_boundary() as Boundary
	_ball = _main.ball
	await physics_frame
	await physics_frame
	_check(_boundary.problem.is_empty() and _boundary.mirror_readable(), "Valid mirrored boundary")
	_check(_main.field.get_flippers().size() == 2, "Both flippers registered")
	_test_sides_and_top()
	await physics_frame
	_test_rounded_corners()
	_ball.gravity = 0.0
	_test_lower_contacts()
	for child in _main.field.get_children():
		if child is Bumper:
			_test_bumper_shockwave(child)
	_test_exits()
	_ball.gravity = 1500.0
	_test_layout()
	await _test_gap()
	for failure in _failures:
		printerr("FAIL: " + failure)
	print("Physics checks: %d; failures: %d" % [_checks, _failures.size()])
	_main.queue_free()
	await process_frame
	quit(0 if _failures.is_empty() else 1)


func _test_sides_and_top() -> void:
	_ball.gravity = 0.0
	var original_restitution := _boundary.restitution
	for bounce: float in [0.0, 0.25, 1.0]:
		_boundary.restitution = bounce
		for rate: float in [30.0, 60.0, 120.0]:
			for side: float in [-1.0, 1.0]:
				var wall := _boundary.to_global(Vector2(side * 478.5, 360.0))
				_main.place_ball(wall - Vector2(side * (_ball.radius + 6.0), 0.0), Vector2(side * 1950.0, 0.0))
				_ball.advance(1.0 / rate)
				_check(absf(_ball.velocity.x + side * 1950.0 * bounce) < 0.1,
					"Wall restitution %.2f controls side reflection at %d Hz" % [bounce, rate])
			var top := _boundary.to_global(Vector2.ZERO)
			_main.place_ball(top + Vector2.DOWN * (_ball.radius + 6.0), Vector2.UP * 1950.0)
			_ball.advance(1.0 / rate)
			_check(absf(_ball.velocity.y - 1950.0 * bounce) < 0.1,
				"Wall restitution %.2f controls ceiling reflection at %d Hz" % [bounce, rate])
			_check(_ball.center_position.y >= top.y + _ball.radius - 0.1, "Ceiling contains the ball")
	_boundary.restitution = original_restitution
	_ball.gravity = 2100.0

func _test_rounded_corners() -> void:
	var corners := PackedVector2Array([
		Vector2(-478.5, 0.0), Vector2(478.5, 0.0),
		_boundary.outline.points[2], _boundary.outline.points[5],
	])
	var inward := PackedVector2Array([
		Vector2(1.0, 1.0), Vector2(-1.0, 1.0),
		Vector2(1.0, -1.0), Vector2(-1.0, -1.0),
	])
	_ball.gravity = 0.0
	for index in corners.size():
		var direction := inward[index].normalized()
		var point := _boundary.to_global(corners[index])
		var query := PhysicsRayQueryParameters2D.create(
			point + direction * 120.0, point - direction * 15.0, (1 << 0))
		var hit := _ball.get_world_2d().direct_space_state.intersect_ray(query)
		_check(not hit.is_empty(), "Rounded corner has collision")
		if hit.is_empty():
			continue
		var contact: Vector2 = hit["position"]
		var normal: Vector2 = hit["normal"]
		_check(contact.distance_to(point) > 1.0, "Corner no longer reaches the sharp vertex")
		_check(absf(normal.x) > 0.1 and absf(normal.y) > 0.1, "Corner has an intermediate surface normal")
		_main.place_ball(contact + normal * (_ball.radius + 6.0), -normal * 600.0)
		for _step in 12:
			_ball.advance(TEST_STEP)
		_check(_ball.velocity.dot(normal) > 1.0, "Ball reflects from the rounded corner")
	_ball.gravity = 2100.0


func _test_lower_contacts() -> void:
	var points := _boundary.outline.points
	for i in [1, 5]:
		var middle := _boundary.to_global(points[i].lerp(points[i + 1], 0.5))
		var normal := (points[i + 1] - points[i]).orthogonal().normalized()
		_main.place_ball(middle - normal * 28.0, normal * 2000.0)
		_main.advance(1.0 / 120.0)
		_check(absf(_ball.velocity.dot(normal) + 200.0) < 1.0, "Lower wall uses section coefficient")


func _test_exits() -> void:
	var center := Vector2(960, 1050)
	_main.place_ball(center + Vector2.UP * 2.0, Vector2.DOWN * 600)
	_main.advance(0.02)
	_check(not _ball.active, "Exit when the center crosses the passage")
	_main.place_ball(center + Vector2.DOWN * 2.0, Vector2.UP * 600)
	_main.advance(0.02)
	_check(_ball.active, "Repositioning and inward travel are not exits")
	_ball.velocity = Vector2.DOWN * 600
	_main.advance(0.02)
	_check(not _ball.active, "Outward crossing after returning")
	_main.advance(_main.respawn_delay + 0.05)
	_check(_ball.active and _ball.center_position == Vector2(780, 540), "Respawn")
	_main.place_ball(center + Vector2.UP * 5.0, Vector2.DOWN * 3600)
	_main.advance(1.0 / 120.0)
	_check(not _ball.active, "High speed passage")
	_main.place_ball(center + Vector2(150, 50))
	_main.advance(TEST_STEP)
	_check(_ball.active, "Outside the flipper is not an exit")
	_main.place_ball(Vector2(361, 300))
	_main.advance(TEST_STEP)
	_check(not _ball.active, "Out of bounds")


func _test_bumper_shockwave(bumper: Bumper) -> void:
	var waves := _main.get_node("Shockwaves")
	var camera_shake := root.get_node("CameraShake")
	var shakes: Array[float] = []
	var record_shake := func(strength: float) -> void: shakes.append(strength)
	camera_shake.requested.connect(record_shake)
	var point := bumper.global_position + Vector2(0.0, -bumper.radius)
	var approach := point + Vector2.UP * (_ball.radius + 10.0)
	_main.place_ball(approach, Vector2.DOWN * 700.0)
	_main.advance(1.0 / 60.0)
	_check(absf(_ball.velocity.y + 1000.0) < 0.1, "Minimum rebound speed")
	_check(waves.get_child_count() == 1, "%s starts one shockwave on a ball hit" % bumper.name)
	_check(shakes.size() == 1 and is_equal_approx(shakes[0], 0.35),
		"%s requests one camera shake at its configured strength on a ball hit" % bumper.name)
	camera_shake.requested.disconnect(record_shake)
	for child: Node in waves.get_children():
		var wave := child as Shockwave
		_check(wave != null and wave.global_position.is_equal_approx(bumper.global_position),
			"The shockwave starts at the bumper center")
		child.free()


func _test_gap() -> void:
	var outline := _boundary.outline.copy() as Boundary.Outline
	outline.sections[-1] = {"kind": Boundary.Outline.Kind.GAP}
	_boundary.apply_shape(outline, null)
	await physics_frame
	_ball.gravity = 0.0
	_main.place_ball(Vector2(960, 1045), Vector2.DOWN * 3600)
	_main.advance(0.015)
	_check(_ball.active and _ball.center_position.y > 1074, "Crossing a gap is not an exit")
	_check(_main.routes.path_from(Vector2(960, 120), 30).is_empty(), "Gap has no exit route")


func _test_layout() -> void:
	for rate: float in [30.0, 60.0, 120.0]:
		_main.reset_ball()
		var contacts := 0
		for frame in int(rate * 10.0):
			if frame % int(rate * 0.4) == 0:
				Input.action_press(&"pinball_left")
				Input.action_press(&"pinball_right")
			elif frame % int(rate * 0.4) == 2:
				Input.action_release(&"pinball_left")
				Input.action_release(&"pinball_right")
			var previous := _ball.last_contact
			_main.advance(1.0 / rate)
			if _ball.last_contact != previous:
				contacts += 1
			if _ball.active:
				_check(_ball.velocity.length() <= _ball.max_speed + 0.1, "Speed cap")
				_check(absf(_boundary.to_local(_ball.center_position).x) < 478.5 + 0.1,
					"Ball stays between side boundaries")
		Input.action_release(&"pinball_left")
		Input.action_release(&"pinball_right")
		_check(contacts >= 3, "Layout produces repeated contacts at %d Hz" % rate)
		print("Layout %d Hz contacts: %d" % [rate, contacts])


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
