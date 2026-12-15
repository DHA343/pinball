extends SceneTree

const TEST_STEP: float = 1.0 / 240.0

const Bumper = preload("res://experiments/playfield/bumpers/bumper.gd")
const MAIN: PackedScene = preload("res://main/main.tscn")
const ENEMY: PackedScene = preload("res://enemies/enemy.tscn")

var _lab: Main
var _checks: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	seed(17)
	_lab = MAIN.instantiate() as Main
	_lab.get_node("EnemySpawner").enabled = false
	var layout := Node2D.new()
	layout.name = "Layout"
	var obstacles := Node2D.new()
	obstacles.name = "Obstacles"
	_lab.get_node("Playfield").add_child(layout)
	layout.add_child(obstacles)
	for child: Node in _lab.get_node("Playfield").find_children("*", "", true, false):
		if child is Bumper:
			child.owner = null
			child.reparent(obstacles, false)
			child.name = "Obstacle" + str(obstacles.get_child_count())
	_lab.get_node("WorldSoundOutput").free()
	root.add_child(_lab)
	_lab.set_physics_process(false)
	_lab.ball.gravity = 0.0
	_lab.place_ball(Vector2(550.0, 600.0))
	await _sync()
	await _test_spawning()
	await _test_routes()
	await _test_crowd_exit()
	await _test_walls_and_crowd()
	await _test_flippers()
	await _test_combat()
	await _test_piercing()
	await _test_spawn_clock()
	for failure: String in _failures:
		printerr("FAIL: " + failure)
	print("Enemy checks: %d; failures: %d" % [_checks, _failures.size()])
	_lab.queue_free()
	await process_frame
	quit(0 if _failures.is_empty() else 1)


func _test_spawning() -> void:
	var spawner := _lab.spawner
	var area := spawner.spawn_area
	var area_position := area.global_position
	var area_size := area.size
	_lab.field.position.x += 3.0
	_lab.routes.refresh()
	await _sync()
	_check(area.global_position == area_position and area.size == area_size,
		"Spawn rectangle is independent of Boundary geometry")
	_lab.field.position.x -= 3.0
	_lab.routes.refresh()
	await _sync()
	spawner.interval = 0.5
	spawner.enabled = true
	_lab.advance(0.49)
	_check(_lab.enemies.is_empty(), "First spawn waits for the configured interval")
	_lab.advance(0.011)
	_check(_lab.enemies.size() == 1, "One enemy spawns at each scheduled time")
	if not _lab.enemies.is_empty():
		var enemy := _lab.enemies[0]
		_check(is_equal_approx(enemy.radius, 30.0), "Default enemy radius is 30 units")
		var shape := (enemy.get_node("CollisionShape2D") as CollisionShape2D).shape as CircleShape2D
		_check(is_equal_approx(shape.radius, enemy.radius), "Body and hit detection use the same circle")
		_check(is_equal_approx(enemy.current_health, 100.0), "Default HP is 100")
		enemy.finish(Enemy.ExitReason.ESCAPED)
	_lab.advance(0.2)
	_check(_lab.enemies.is_empty(), "Escape does not trigger replacement")
	_lab.advance(0.3)
	_check(_lab.enemies.size() == 1, "The independent periodic schedule continues")
	await _clear()
	area.position = Vector2(1800.0, 120.0)
	_lab.advance(1.5)
	_check(_lab.enemies.is_empty(), "Invalid spawn area skips scheduled attempts")
	area.global_position = area_position
	_lab.advance(0.49)
	_check(_lab.enemies.is_empty(), "Skipped spawns do not accumulate")
	_lab.advance(0.01)
	_check(_lab.enemies.size() == 1, "Only one enemy appears at the next valid scheduled time")
	spawner.enabled = false
	await _clear()


func _test_routes() -> void:
	var start := Vector2(960.0, 120.0)
	var path := _lab.routes.path_from(start, 30.0)
	_check(path.size() >= 3, "Path bends around the central bumper")
	_check(not path.is_empty() and path[path.size() - 1].distance_to(_lab.routes.exit_target) < 1.0,
		"Path reaches past the opening")
	var enemy := _add(start)
	var escaped := [0]
	var on_removed := func(_enemy: Enemy, reason: Enemy.ExitReason) -> void:
		if reason == Enemy.ExitReason.ESCAPED:
			escaped[0] += 1
	enemy.removed.connect(on_removed)
	var distance := 0.0
	for i in range(1, path.size()):
		distance += path[i - 1].distance_to(path[i])
	for _frame in ceili((distance / enemy.move_speed + 3.0) * 60.0):
		_lab.advance(1.0 / 60.0)
		if escaped[0] > 0:
			break
		for child: Node in _lab.get_node("Playfield").find_children("*", "", true, false):
			if child is Bumper:
				_check(enemy.center_position.distance_to(child.global_position) >= enemy.radius + child.radius - 0.15,
					"Enemy does not penetrate a bumper while following its path")
	_check(escaped[0] == 1 and _lab.enemies.is_empty(), "Enemy follows the route and disappears through the hole")
	_check(_lab.routes.path_from(start, 41.0).is_empty(), "A body too wide for the hole has no exit path")
	await _clear()


func _test_crowd_exit() -> void:
	for rate: float in [30.0, 60.0, 120.0]:
		_add(Vector2(981.0, 1026.0))
		for row in 4:
			for x: float in [924.0, 996.0]:
				_add(Vector2(x, 720.0 + row * 72.0))
		for _frame in int(rate * 30.0):
			_lab.advance(1.0 / rate)
			if _lab.enemies.is_empty():
				break
		print("Crowd exit at %d Hz remaining: %d" % [rate, _lab.enemies.size()])
		_check(_lab.enemies.is_empty(), "Crowded enemies recover paths and exit at %d Hz" % rate)
		await _clear()


func _test_walls_and_crowd() -> void:
	var boundary := _lab.field.get_boundary()
	var left := boundary.to_global(Vector2(-478.5, 600.0))
	var enemy := _add(left + Vector2(30.6, 0.0))
	enemy.move_speed = 0.0
	enemy.prepare(0.2)
	enemy.hurtbox.receive_hit(HitData.new(_lab, 0.0, enemy.center_position,
		HitData.Reaction.KNOCKBACK, Vector2.LEFT * 3600.0))
	for _step in 100:
		_lab.advance(TEST_STEP)
		_check(enemy.center_position.x >= left.x + enemy.radius - 0.15,
			"Knockback is constrained by the side wall")
	await _clear()
	var a := _add(left + Vector2(30.6, 0.0))
	var b := _add(left + Vector2(57.0, 0.0))
	a.move_speed = 0.0
	b.move_speed = 0.0
	_lab.advance(0.5)
	_check(a.center_position.x >= left.x + a.radius - 0.15, "Crowd correction cannot push an enemy through a wall")
	_check(a.center_position.distance_to(b.center_position) > 57.0, "Overlapping enemies separate")
	await _clear()


func _test_flippers() -> void:
	for raised: bool in [false, true]:
		for flipper in _lab.field.get_flippers():
			flipper.advance(0.5, raised)
			await physics_frame
			var pose := flipper.global_transform * flipper.shape_owner_get_transform(flipper.get_shape_owners()[0])
			var normal := pose.y * (1.0 if flipper.body_above_edge else -1.0)
			var middle := pose * Vector2(flipper.length * 0.5, 0)
			var enemy := _add(middle + normal * 36.0)
			enemy.move_speed = 0.0
			enemy.prepare(0.2)
			enemy.hurtbox.receive_hit(HitData.new(_lab, 0.0, middle,
				HitData.Reaction.KNOCKBACK, -normal * 600.0))
			# この姿勢を固定し、実際の衝突面を検証する。
			for _step in 40:
				enemy.prepare(TEST_STEP)
				enemy.advance(TEST_STEP)
			_check((enemy.center_position - middle).dot(normal) >= enemy.radius - 0.15,
				"Resting and raised flippers block enemies")
			await _clear()
	for flipper in _lab.field.get_flippers():
		flipper.advance(0.5, false)


func _test_combat() -> void:
	var base_damage := _lab.ball.damage
	_lab.ball.damage = 10.0
	var enemy := _add(Vector2(960.0, 720.0))
	enemy.move_speed = 0.0
	enemy.prepare(0.2)
	var hits := [0]
	enemy.damaged.connect(func(_damage: float, _point: Vector2, _knockback: Vector2) -> void: hits[0] += 1)
	_lab.ball.max_speed = 3600.0
	_lab.place_ball(enemy.center_position + Vector2.UP * (_lab.ball.radius + enemy.radius + 6.0), Vector2.DOWN * 1200.0)
	_lab.ball.advance(0.02, [], _lab.enemies)
	_check(_lab.ball.velocity.is_equal_approx(Vector2.DOWN * 1200.0),
		"Ball passes the enemy at the incoming velocity")
	_check(absf(enemy.current_health - 88.0) < 0.01, "Damage includes base and ball-speed terms")
	_check(enemy.knockback_velocity() == Vector2.ZERO, "An ordinary ball hit applies no impulse")
	_check(is_equal_approx(enemy._stagger_remaining, enemy.stagger_duration),
		"An ordinary ball hit starts stagger")
	for _step in 12:
		_lab.ball.advance(TEST_STEP, [], _lab.enemies)
	_check(hits[0] == 1, "A continuous contact does not damage repeatedly")
	var sound_count := [0]
	enemy.death_cue = load("res://enemies/death.tres") as SoundCue
	var sound := root.get_node("Sound")
	var enemy_id := enemy.get_instance_id()
	var count_sound := func(request: SoundRequest) -> void:
		if request.source_id == enemy_id:
			sound_count[0] += 1
	sound.requested.connect(count_sound)
	enemy.hurtbox.receive_hit(HitData.new(_lab, 1000.0, enemy.center_position))
	_check(not enemy.active and _lab.enemies.is_empty(), "Death removes the enemy once")
	_check(sound_count[0] == 1, "Lethal hit requests the archived death sound")
	enemy.finish(Enemy.ExitReason.ESCAPED)
	_check(sound_count[0] == 1, "Repeated finish cannot repeat death events")
	sound.requested.disconnect(count_sound)
	await _clear()
	var lethal := _add(Vector2(960.0, 720.0))
	lethal.move_speed = 0.0
	lethal.prepare(0.2)
	_lab.ball.damage = 1000.0
	_lab.place_ball(lethal.center_position + Vector2.UP * (_lab.ball.radius + lethal.radius + 6.0),
		Vector2.DOWN * 1200.0)
	_lab.ball.advance(0.02, [], _lab.enemies)
	_check(not lethal.active and _lab.ball.velocity.is_equal_approx(Vector2.DOWN * 1200.0),
		"A lethal contact leaves the ball moving through the enemy")
	_lab.ball.damage = base_damage
	await _clear()
	_lab.place_ball(Vector2(550.0, 600.0))


func _test_piercing() -> void:
	var first := _add(Vector2(780.0, 700.0))
	var second := _add(Vector2(900.0, 700.0))
	for enemy: Enemy in [first, second]:
		enemy.move_speed = 0.0
		enemy.prepare(0.2)
	_lab.place_ball(Vector2(675.0, 700.0), Vector2.RIGHT * 900.0)
	_lab.advance(0.3)
	_check(_lab.ball.velocity.is_equal_approx(Vector2.RIGHT * 900.0), "Piercing preserves ball velocity")
	for enemy: Enemy in [first, second]:
		_check(is_equal_approx(enemy.current_health, 78.5), "Piercing hits each enemy once")
		_check(is_equal_approx(enemy._stagger_remaining, enemy.stagger_duration),
			"An ordinary piercing hit applies stagger")
	await _clear()
	_lab.place_ball(Vector2(550.0, 600.0))


func _test_spawn_clock() -> void:
	_lab.spawner.interval = 0.5
	_lab.spawner.enabled = true
	_lab._physics_process(0.25)
	_check(_lab.enemies.is_empty(), "Spawning waits for the full interval")
	_lab._physics_process(0.25)
	_check(_lab.enemies.size() == 1, "Spawning follows simulation time")
	_lab.spawner.enabled = false
	await _clear()


func _add(point: Vector2) -> Enemy:
	var enemy := ENEMY.instantiate() as Enemy
	enemy.death_cue = null
	enemy.position = point + Vector2.DOWN * enemy.radius
	_lab.spawner.spawn_parent.add_child(enemy)
	_lab.spawner.enemy_spawned.emit(enemy)
	return enemy


func _clear() -> void:
	for enemy: Enemy in _lab.enemies.duplicate():
		enemy.finish(Enemy.ExitReason.ESCAPED)
	await process_frame


func _sync() -> void:
	await process_frame
	await process_frame
	for _frame in 8:
		await physics_frame


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
