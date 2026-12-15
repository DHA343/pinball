extends SceneTree

const Wall = preload("res://experiments/playfield/walls/wall.gd")
const MAIN := preload("res://main/main.tscn")
const ENEMY := preload("res://enemies/enemy.tscn")
const VISUALS := preload("res://missiles/visuals.tscn")

var _lab: Main
var _checks: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_lab = MAIN.instantiate() as Main
	_lab.get_node("EnemySpawner").enabled = false
	root.add_child(_lab)
	_lab.set_physics_process(false)
	_lab.ball.gravity = 0.0
	await _test_hurtbox_and_spawn()
	await _test_ball_contact()
	await _test_ball_rebound()
	await _test_position_recovery()
	await _test_recovery_contact_time()
	await _test_missiles()
	await _test_missile_tracking()
	await _test_center_bumper_shockwave()
	await _test_hit_feedback()
	_test_damage_number_pool()
	await _test_presentation_requests()
	for failure: String in _failures:
		printerr("FAIL: " + failure)
	print("Combat checks: %d; failures: %d" % [_checks, _failures.size()])
	_lab.queue_free()
	await process_frame
	quit(0 if _failures.is_empty() else 1)


func _test_hurtbox_and_spawn() -> void:
	var point := Vector2(960, 120)
	for frame: int in 32:
		if _lab._can_spawn_enemy(point, 30.0):
			break
		await physics_frame
	_check(_lab._can_spawn_enemy(point, 30.0), "Spawn fixture starts in a clear navigable area")
	_lab.place_ball(point)
	_check(not _lab._can_spawn_enemy(point, 30.0), "An active ball reserves its spawn space")
	_lab.ball.drain()
	_check(_lab._can_spawn_enemy(point, 30.0), "A drained ball does not reserve its spawn space")
	var enemy := _enemy(point, false)
	enemy.radius = 18.0
	var body_shape := (enemy.get_node("CollisionShape2D") as CollisionShape2D).shape as CircleShape2D
	var hurt_shape := enemy.hurtbox.collision.shape as CircleShape2D
	_check(body_shape.radius == 18.0 and hurt_shape == body_shape, "Body and Hurtbox share the radius")
	_check(not _lab._can_spawn_enemy(point, 30.0), "A growing enemy reserves its spawn space")
	_check(not enemy.can_be_tracked(), "A growing enemy cannot be tracked")
	var probe := CircleShape2D.new()
	probe.radius = 2.0
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = probe
	query.transform = Transform2D(0.0, point + Vector2.RIGHT * 15.0)
	query.collision_mask = (1 << 1)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	await physics_frame
	var hits := _lab.ball.get_world_2d().direct_space_state.intersect_shape(query)
	_check(hits.size() == 1 and hits[0].collider == enemy.hurtbox,
		"A growing Hurtbox is queryable at its full radius")
	enemy.prepare(enemy.grow_duration)
	_check(enemy.can_be_tracked(), "A grown enemy can be tracked")
	enemy.finish(Enemy.ExitReason.ESCAPED)
	_check(not enemy.hurtbox.receive_hit(HitData.new(_lab, 1.0, point)),
		"An exited target rejects hits before it is freed")
	await process_frame


func _test_ball_contact() -> void:
	var point := Vector2(780, 700)
	var enemy := _enemy(point, false)
	var attempts := [0]
	var sounds := [0]
	var receiver := enemy.hurtbox.receiver
	enemy.hurtbox.receiver = func(hit: HitData) -> bool:
		attempts[0] += 1
		return receiver.call(hit)
	var sound := root.get_node("Sound")
	var ball_id := _lab.ball.get_instance_id()
	var count_sound := func(request: SoundRequest) -> void:
		if request.source_id == ball_id:
			sounds[0] += 1
	sound.requested.connect(count_sound)
	_lab.place_ball(point)
	_lab.ball.advance(0.01, [], _lab.enemies)
	_check(attempts[0] == 1 and enemy.current_health == 100.0 and sounds[0] == 0,
		"A stationary spawn overlap tries once without a rejection sound")
	enemy.prepare(enemy.grow_duration)
	_lab.ball.advance(0.01, [], _lab.enemies)
	_check(attempts[0] == 1, "A rejected contact remains recorded while overlapping")
	_lab.ball.velocity = Vector2.LEFT * 600.0
	_lab.ball.advance(0.12, [], _lab.enemies)
	_lab.ball.velocity = Vector2.RIGHT * 600.0
	_lab.ball.advance(0.12, [], _lab.enemies)
	_check(attempts[0] == 2 and enemy.current_health < 100.0 and sounds[0] == 1,
		"A separated contact can hit and request audio")
	sound.requested.disconnect(count_sound)
	enemy.current_health = 100.0
	_lab.place_ball(point + Vector2.LEFT * 85.0)
	_lab.place_ball(point + Vector2.RIGHT * 85.0)
	_lab.ball.advance(0.01, [], _lab.enemies)
	_check(enemy.current_health == 100.0, "Teleporting past a target leaves it untouched")
	var touch := _lab.ball.radius + enemy.radius
	_lab.place_ball(point + Vector2(-75.0, touch), Vector2.RIGHT * 500.0)
	_lab.ball.advance(0.3, [], _lab.enemies)
	_check(enemy.current_health < 100.0, "A tangent sweep hits")
	enemy.current_health = 100.0
	_lab.place_ball(point + Vector2.LEFT * (touch + 0.5), Vector2.RIGHT * 10.0)
	_lab.ball.advance(0.1, [], _lab.enemies)
	_check(enemy.current_health < 100.0, "A ball below the old speed limit can hit")
	await _clear_enemies()
	var far := _enemy(Vector2(900, 700))
	var near := _enemy(Vector2(780, 700))
	var order: Array[Enemy] = []
	for target: Enemy in [far, near]:
		target.damaged.connect(
			func(_damage: float, _point: Vector2, _impulse: Vector2) -> void: order.append(target))
	_lab.place_ball(Vector2(675, 700), Vector2.RIGHT * 900.0)
	_lab.ball.advance(0.3, [], _lab.enemies)
	_check(order == [near, far], "A ball orders contacts by entry time regardless of registration")
	await _clear_enemies()


func _test_ball_rebound() -> void:
	var wall := Wall.new()
	wall.position = Vector2(1050, 700)
	wall.restitution = 1.0
	wall.outline = Wall.Outline.new()
	wall.outline.points = PackedVector2Array([Vector2.UP * 70, Vector2.DOWN * 70])
	wall.outline.radii = PackedFloat32Array([0, 0])
	wall.outline.bulges = PackedFloat32Array([0, 0])
	_lab.add_child(wall)
	var enemy := _enemy(Vector2(900, 700))
	var damage_events: Array[Vector2] = []
	enemy.damaged.connect(func(_damage: float, _point: Vector2, impulse: Vector2) -> void:
		damage_events.append(impulse))
	var previous_damage := _lab.ball.damage
	_lab.ball.damage = 1.0
	_lab.place_ball(Vector2(750, 700), Vector2.RIGHT * 1200.0)
	_lab.ball._on_trajectory_changed(true, 0.0)
	await physics_frame
	_lab.ball.advance(0.45, [], _lab.enemies)
	_check(damage_events.size() == 2, "Leaving and reentering after a rebound counts in one update")
	if damage_events.size() == 2:
		_check(damage_events[0].x > 0.0 and damage_events[1] == Vector2.ZERO,
			"The board reflection ends flip knockback between the two hits")
	_lab.ball.damage = previous_damage
	wall.free()
	await _clear_enemies()


func _test_position_recovery() -> void:
	var shape := RectangleShape2D.new()
	shape.size = Vector2(120, 260)
	var wall := _make_obstacle(Vector2(1050, 700), shape)
	var start := Vector2(1060, 700)
	var previous_radius := _lab.ball.radius
	_lab.ball.radius = 6.0
	_lab.place_ball(start)
	await physics_frame
	_lab.ball.advance(0.01)
	var end := _lab.ball.center_position
	_check(start.distance_to(end) > 24.0, "Recovery crosses a gap wider than the attack diameter")
	var enemy := _enemy(start.lerp(end, 0.5))
	enemy.radius = 6.0
	_lab.place_ball(start)
	_lab.ball.advance(0.01, [], _lab.enemies)
	_check(enemy.current_health == 100.0, "Recovery does not sweep the space between its endpoints")
	_lab.ball.radius = previous_radius
	wall.free()
	await _clear_enemies()


func _test_recovery_contact_time() -> void:
	var circle := CircleShape2D.new()
	circle.radius = 30.0
	var recovery := _make_obstacle(Vector2(1000, 700), circle)
	var edge := SegmentShape2D.new()
	edge.a = Vector2.UP * 100.0
	edge.b = Vector2.DOWN * 100.0
	var wall := _make_obstacle(Vector2(1100, 700), edge)
	var ball := _lab.ball
	var previous_radius := ball.radius
	ball.radius = 6.0
	var velocity := Vector2.RIGHT * 1200.0
	var delta := 0.1
	var requested := velocity * delta
	var leading_start := Vector2(1035.95, 700)
	var starts: Array[Vector2] = [leading_start, Vector2(999.0, 735.95)]
	var corrected_start := Vector2.ZERO
	await physics_frame
	for index: int in starts.size():
		var start := starts[index]
		_lab.place_ball(start, velocity)
		var raw := KinematicCollision2D.new()
		var stopped := ball.test_move(ball.global_transform, requested, raw,
			Motion.CONTACT_MARGIN, true)
		var travel := requested - raw.get_remainder()
		var recovery_offset := raw.get_travel() - travel
		_check(stopped and raw.get_collider() == wall and travel.x > 0.0
			and (recovery_offset.x > 0.0 if index == 0 else recovery_offset.x < 0.0),
			"Fixture recovers and travels to the wall with the specified recovery direction")
		if index == 0:
			corrected_start = start + recovery_offset
		var wall_times: Array[float] = []
		var first_segment: Array[float] = []
		var motion := Motion.new(ball)
		motion.center_offset = Vector2.UP * ball.radius
		motion.gravity = 0.0
		motion.trajectory_changed = func(_flip: bool, time: float) -> void:
			wall_times.append(time)
		motion.segment_traveled = func(from: Vector2, to: Vector2, _start: float, end: float) -> void:
			if from != to and first_segment.is_empty():
				first_segment.assign([from.x, from.y, end])
		motion.advance(delta)
		var wall_time := travel.x / velocity.x
		_check(not wall_times.is_empty() and absf(wall_times[0] - wall_time) < 0.0000002,
			"Native response uses only time spent traveling toward the wall")
		_check(not first_segment.is_empty()
			and Vector2(first_segment[0], first_segment[1]).distance_to(start + recovery_offset) < 0.001
			and absf(first_segment[2] - wall_time) < 0.0000002,
			"The reported attack segment starts after recovery and ends at the same wall time")

	var enemy := _enemy(Vector2(1050, 700))
	enemy.radius = 6.0
	var hit_x := enemy.center_position.x - (enemy.radius + ball.radius)
	var hit_time := (hit_x - corrected_start.x) / velocity.x
	var previous_damage := ball.damage
	ball.damage = 1.0
	var impulses: Array[Vector2] = []
	enemy.damaged.connect(func(_damage: float, _point: Vector2, impulse: Vector2) -> void:
		impulses.append(impulse))
	for offset: float in [-0.00002, 0.00002]:
		_lab.place_ball(leading_start, velocity)
		ball.flip_knockback_duration = hit_time + offset
		ball._on_trajectory_changed(true, 0.0)
		ball.flip_knockback_duration = 0.38
		ball.advance(delta, [], _lab.enemies)
	_check(impulses.size() == 2 and impulses[0] == Vector2.ZERO and impulses[1].x > 0.0,
		"Contact just before expiry knocks back and contact just after expiry staggers")
	ball.damage = previous_damage
	ball.radius = previous_radius
	recovery.free()
	wall.free()
	await _clear_enemies()


func _make_obstacle(point: Vector2, shape: Shape2D) -> StaticBody2D:
	var obstacle := StaticBody2D.new()
	obstacle.collision_layer = (1 << 0)
	obstacle.collision_mask = 0
	obstacle.position = point
	var collision := CollisionShape2D.new()
	collision.shape = shape
	obstacle.add_child(collision)
	_lab.ball.get_parent().add_child(obstacle)
	return obstacle


func _test_missiles() -> void:
	var far := _enemy(Vector2(970, 700))
	var near := _enemy(Vector2(860, 700))
	var growing := _enemy(Vector2(760, 700), false)
	var order: Array[Enemy] = []
	near.damaged.connect(func(_damage: float, _point: Vector2, _impulse: Vector2) -> void:
		order.append(near))
	far.damaged.connect(func(_damage: float, _point: Vector2, _impulse: Vector2) -> void:
		order.append(far))
	var start := Vector2(675, 700)
	var missile := _missile(start, 1)
	var impacts: Array[Vector2] = []
	missile.impacted.connect(func(point: Vector2, _tint: Color) -> void: impacts.append(point))
	var stop := near.center_position - Vector2.RIGHT * (near.radius + missile.hit_radius)
	missile.advance(0.4, _lab.enemies)
	_check(not missile.active and missile._hit_count == 1 and order == [near],
		"A one-hit missile ignores a rejected hit and stops at the nearer accepted target")
	_check(missile.global_position.is_equal_approx(stop) and impacts.size() == 1
		and impacts[0].is_equal_approx(near.center_position - Vector2.RIGHT * near.radius),
		"Missile center stops at contact and the impact appears on the Hurtbox surface")
	_check(growing.current_health == 100.0, "Rejected missile contacts inflict no damage")
	order.clear()
	missile = _missile(start, 2)
	missile.advance(0.4, _lab.enemies)
	_check(not missile.active and missile._hit_count == 2 and order == [near, far],
		"A two-hit missile processes contacts in time order")
	order.clear()
	missile = _missile(start, 0)
	missile.advance(0.4, _lab.enemies)
	_check(missile.active and missile._hit_count == 2 and order == [near, far],
		"An unlimited missile completes its movement after both hits")
	missile._velocity = Vector2.LEFT * 1000.0
	missile.advance(0.3, _lab.enemies)
	_check(missile._hit_count == 4 and order == [near, far, far, near],
		"Accepted hits on reentry also count")
	missile.free()
	await _clear_enemies()


func _test_missile_tracking() -> void:
	var growing := _enemy(Vector2(800, 700), false)
	var grown := _enemy(Vector2(900, 700))
	var homing := preload("res://missiles/homing_2.tscn").instantiate() as Projectile
	_lab.ball.get_parent().add_child(homing)
	homing.spawn(Vector2(700, 700), Vector2.ZERO, 0.0)
	homing.advance(0.01, _lab.enemies)
	_check(homing.get_target() == grown and not growing.can_be_tracked(),
		"A homing missile chooses a grown target over a nearer growing enemy")
	homing.free()
	for path: String in ["res://missiles/archive/missile.tscn", "res://missiles/missile.tscn"]:
		var scene := load(path) as PackedScene
		var archived := scene.instantiate() as Missile
		_lab.ball.get_parent().add_child(archived)
		archived.launch(Vector2(700, 700), Vector2.RIGHT, grown, 0.0, 600.0)
		archived.start_homing(grown)
		archived.advance(0.01, _lab.enemies)
		_check(archived.active and archived.max_hits == 0 and archived.get_target() == grown,
			"Archived missile scenes load and still use their homing launch")
		archived.free()
	await _clear_enemies()


func _test_center_bumper_shockwave() -> void:
	var bumper := _lab.get_node("Playfield/Bumper3") as StaticBody2D
	var wave_parent := _lab.get_node("Shockwaves")
	var center := bumper.global_position
	var target := _enemy(center + Vector2.DOWN * 140.0)
	var out_of_range := _enemy(center + Vector2.DOWN * 270.0)
	var sound := root.get_node("Sound")
	var bumper_sounds: Array[SoundRequest] = []
	var record_sound := func(request: SoundRequest) -> void: bumper_sounds.append(request)
	sound.requested.connect(record_sound)
	_lab.place_ball(center + Vector2.UP * 86.0, Vector2.DOWN * 500.0)
	_lab.ball.advance(0.01)
	sound.requested.disconnect(record_sound)
	var matches_hit := func(request: SoundRequest) -> bool:
		return (request.source_id == bumper.get_instance_id() and request.cue == Main.HIT_SOUND
			and request.world_position.distance_to(center + Vector2.UP * 60.0) < 1.0)
	_check(bumper_sounds.size() == 1 and bumper_sounds.all(matches_hit),
		"A ball bumper hit requests the configured sound at the contact point")
	var camera := _lab.get_node("Camera2D") as ImpactCamera
	camera._process(0.01)
	camera._process(0.01)
	var shake := camera.offset.abs()
	_check(shake.length_squared() > 0.0 and shake.x <= camera.shake_amplitude.x
		and shake.y <= camera.shake_amplitude.y,
		"A ball hitting the bumper shakes within the current playfield limits")
	var field := _lab.get_node("Playfield") as Node2D
	_check(field.get_canvas() == _lab.ball.get_canvas()
		and not root.canvas_transform.origin.is_zero_approx(),
		"The playfield and the ball share the camera's canvas")
	camera._process(camera.shake_duration)
	camera._process(0.01)
	_check(camera.offset.is_zero_approx() and root.canvas_transform.origin.is_zero_approx(),
		"The fixed camera returns to its original position after the shake")
	_check(wave_parent.get_child_count() == 1, "The center bumper starts one shockwave")
	var wave := wave_parent.get_child(0) as Shockwave
	_check(wave.global_position.is_equal_approx(center), "The shockwave starts at the bumper center")
	var hurtboxes := Enemy.hurtboxes(_lab.enemies)
	wave.advance(0.025, hurtboxes)
	_check(target.current_health == 100.0, "The wave has not reached the target yet")
	wave.advance(0.1, hurtboxes)
	_check(target.current_health == 85.0 and target.knockback_velocity().y > 0.0,
		"The expanding wave damages and pushes the target outward")
	wave.advance(0.1, hurtboxes)
	_check(target.current_health == 85.0 and out_of_range.current_health == 100.0,
		"The wave hits each target once and stops at its configured radius")
	await _clear_enemies()


func _test_hit_feedback() -> void:
	var step := 1.0 / 120.0
	var enemy := _enemy(Vector2(780.0, 700.0))
	enemy.current_health = 12.4
	var numbers := _lab.get_node("DamageNumbers/Spawner") as DamageNumberSpawner
	var previous := _visible_damage_numbers(numbers)
	_lab.place_ball(Vector2(729.0, 700.0), Vector2.RIGHT * 2400.0)
	_lab._physics_process(step)
	var added := _visible_damage_numbers(numbers).filter(
		func(number: DamageNumber) -> bool: return not previous.has(number)
	)
	_check(not enemy.active and added.size() == 1, "A lethal ball hit shows a damage number")
	if not added.is_empty():
		var number: DamageNumber = added[0]
		var label := number.get_node("Label") as Label
		_check(label.text == "24", "A killing blow displays the full damage as an integer")
		_check(number.global_position.is_equal_approx(Vector2(750.0, 700.0)),
			"A normal hit spawns its number at the hurtbox contact point")
		_check(not number.is_physics_interpolated_and_enabled(),
			"Damage numbers animate in process time without physics interpolation")
	var camera := _lab.get_node("Camera2D") as ImpactCamera
	_check(camera._shakes.is_empty(), "A fast ball hitting an enemy does not request a camera shake")
	var ball_position := _lab.ball.center_position
	var left_flipper := _lab.field.get_flippers()[0]
	var flipper_tip := left_flipper.plan_motion(true).start
	Input.action_press(&"pinball_left")
	_lab._physics_process(step)
	Input.action_release(&"pinball_left")
	_check(not _lab.ball.center_position.is_equal_approx(ball_position),
		"The ball continues moving on the first step after an enemy hit")
	_check(left_flipper.plan_motion(true).start != flipper_tip,
		"Flipper input is processed on the first step after an enemy hit")
	await _clear_enemies()


func _test_presentation_requests() -> void:
	var camera_shake := root.get_node("CameraShake")
	var sound := root.get_node("Sound")
	var cue := _lab.ball.hit_sound.duplicate() as SoundCue
	cue.playback_mode = SoundCue.PlaybackMode.AGGREGATE_FRAME
	var request := SoundRequest.new(cue, Vector2.ZERO, self)

	current_scene = _lab
	var reload_result := reload_current_scene()
	_check(reload_result == OK, "The playfield can reload")
	if reload_result != OK:
		return
	_check(camera_shake.requested.get_connections().is_empty()
		and sound.requested.get_connections().is_empty(),
		"The outgoing scene unsubscribes before the replacement scene enters")
	camera_shake.request(1.0)
	sound.request(request)
	await scene_changed

	_lab = current_scene as Main
	_lab.set_physics_process(false)
	_check(camera_shake.requested.get_connections().size() == 1
		and sound.requested.get_connections().size() == 1,
		"The reloaded playfield has one receiver for each request")
	var camera := _lab.get_node("Camera2D") as ImpactCamera
	var output := _lab.get_node("WorldSoundOutput") as WorldSoundOutput
	_check(camera._shakes.is_empty() and output.get_pending_aggregation_count() == 0,
		"Requests made without receivers are discarded")

	camera_shake.request(-1.0)
	camera_shake.request(0.0)
	camera_shake.request(NAN)
	sound.request(null)
	_check(camera._shakes.is_empty() and output.get_active_voice_count() == 0,
		"Invalid shake strengths and null sound requests have no effect")
	camera_shake.request(0.25)
	camera_shake.request(2.0)
	_check(camera._shakes.size() == 2 and camera._shakes[0].strength == 0.25
		and camera._shakes[1].strength == 1.0, "Concurrent shakes use clamped strengths")
	sound.request(request)
	sound.request(request)
	_check(output.get_pending_aggregation_count() == 1,
		"Simultaneous sound requests for the same cue and source are aggregated")
	await process_frame
	output._process(0.0)
	_check(output.get_pending_aggregation_count() == 0 and output.get_active_voice_count() == 1,
		"An aggregated sound starts a single voice")
	await create_timer(cue.stream.get_length()).timeout
	_check(output.get_active_voice_count() == 0, "The finished voice returns to the pool")


func _test_damage_number_pool() -> void:
	var source := _lab.get_node("DamageNumbers/Spawner") as DamageNumberSpawner
	var spawner := DamageNumberSpawner.new()
	spawner.damage_number_scene = source.damage_number_scene
	root.add_child(spawner)
	var pool := spawner.get_children()
	_check(pool.size() == 100 and _visible_damage_numbers(spawner).is_empty(),
		"The damage number pool starts with 100 hidden slots")

	for value: int in range(1, 101):
		spawner.spawn(float(value), Vector2(value, 0), Vector2.ZERO)
	var active := _visible_damage_numbers(spawner)
	_check(active.size() == 100, "Every preallocated slot can display a hit")
	if active.size() == 100:
		active.sort_custom(
			func(left: DamageNumber, right: DamageNumber) -> bool:
				return left.global_position.x < right.global_position.x
		)
		var oldest: DamageNumber = active[0]
		var second_oldest: DamageNumber = active[1]
		var newest: DamageNumber = active[-1]
		newest._process(1.0)
		_check(not newest.visible and not newest.is_processing(),
			"An expired display hides and stops processing")
		spawner.spawn(101.0, Vector2(101, 0), Vector2.ZERO)
		_check(newest.visible and newest.is_processing()
			and newest.global_position == Vector2(101, 0),
			"An expired display returns to the pool and is reused first")

		spawner.spawn(102.0, Vector2(102, 0), Vector2.ZERO)
		spawner.spawn(103.0, Vector2(103, 0), Vector2.ZERO)
		_check(oldest.global_position == Vector2(102, 0)
			and second_oldest.global_position == Vector2(103, 0),
			"A full pool replaces displays in their launch order")
		_check(spawner.get_children() == pool and _visible_damage_numbers(spawner).size() == 100,
			"Overflow preserves the original 100 scene nodes")
	spawner.free()


func _visible_damage_numbers(spawner: DamageNumberSpawner) -> Array[DamageNumber]:
	var active: Array[DamageNumber] = []
	for number: DamageNumber in spawner.get_children():
		if number.visible:
			active.append(number)
	return active


func _enemy(point: Vector2, ready_to_hit: bool = true) -> Enemy:
	var enemy := ENEMY.instantiate() as Enemy
	enemy.position = point + Vector2.DOWN * enemy.radius
	enemy.move_speed = 0.0
	_lab.spawner.spawn_parent.add_child(enemy)
	_lab.spawner.enemy_spawned.emit(enemy)
	if ready_to_hit:
		enemy.prepare(enemy.grow_duration)
	return enemy


func _missile(point: Vector2, limit: int) -> Projectile:
	var missile := Projectile.new()
	var visuals := VISUALS.instantiate()
	visuals.name = "Visuals"
	missile.add_child(visuals)
	_lab.ball.get_parent().add_child(missile)
	missile.max_hits = limit
	missile.damage = 1.0
	missile.spawn(point, Vector2.RIGHT * 1000.0, 0.0)
	return missile


func _clear_enemies() -> void:
	for enemy: Enemy in _lab.enemies.duplicate():
		enemy.finish(Enemy.ExitReason.ESCAPED)
	await process_frame


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
