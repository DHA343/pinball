extends SceneTree

const Flipper = preload("res://experiments/playfield/flippers/flipper.gd")
const Wall = preload("res://experiments/playfield/walls/wall.gd")
const Boundary = preload("res://experiments/playfield/boundary/boundary.gd")
const SAMPLE := preload("res://experiments/playfield/playfield_sample.tscn")

var _failed: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var field := SAMPLE.instantiate() as Playfield
	root.add_child(field)
	_test_wall_updates()
	_test_restore(field)
	field.free()

	var item := Flipper.new()
	root.add_child(item)
	_check(item.restitution == Flipper.defaults(false).restitution, "Different default restitution")
	_test_motion(item)
	_test_contact(item)
	item.free()
	if not _failed:
		print("Boundary and flipper checks passed.")
	quit(int(_failed))


func _test_wall_updates() -> void:
	var wall := Wall.new()
	root.add_child(wall)
	var outline := wall.outline
	outline.points = PackedVector2Array([Vector2.ZERO, Vector2(80, 0), Vector2(80, 60)])
	_check(wall.line.is_empty() and not wall._collider.shape, "Incomplete wall still active")
	outline.radii = PackedFloat32Array([0, 0, 0])
	_check(wall.line.is_empty(), "Missing bulge accepted")
	outline.bulges = PackedFloat32Array([0, 0, 0])
	_check(wall.line == outline.points and wall._collider.shape != null, "Wall not restored")
	wall.free()


func _test_restore(field: Playfield) -> void:
	var boundary := field.get_boundary() as Boundary
	var area := boundary.play_area()
	var walls := boundary.get_shape_owners().size()
	var count := field.get_flippers().size()
	var generated := boundary.flippers.size()
	_check(not area.is_empty() and walls > 0 and generated > 0, "Missing sample geometry")
	for i in 3:
		field.remove_child(boundary)
		_check(boundary.get_shape_owners().is_empty(), "Detached wall still active")
		_check(field.get_flippers().size() == count - generated, "Stale flipper registration")
		if i == 1:
			boundary.request_ready()
		field.add_child(boundary)
		_check(boundary.play_area() == area, "Area not restored")
		_check(boundary.get_shape_owners().size() == walls, "Wall count changed")
		_check(field.get_flippers().size() == count, "Flipper count changed")
		for item in boundary.flippers.values():
			_check(field.get_flippers().count(item) == 1, "Invalid registration")
			_check(item.get_shape_owners().size() == 1, "Duplicate collider")

	var duplicate := boundary.duplicate()
	field.add_child(duplicate)
	_check(boundary.flippers.is_empty() and boundary.play_area().is_empty(), "Duplicate still active")
	duplicate.free()
	_check(boundary.play_area() == area and field.get_flippers().size() == count, "Recovery failed")


func _test_motion(item: Flipper) -> void:
	# 3° を 720°/s で進めると、ラジアンへの換算順序によって丸め誤差が生じる。
	item.travel = 3.0
	item.advance(3.0 / 720.0, true)
	_check(item.angular_velocity == 0.0, "Still rotating at target")
	item.advance(1.0, false)
	item.travel = 45.0
	var stop := item.travel / item.raise_speed
	var axis := item.pivot()
	var endpoint := axis + (Vector2(65, -4) - axis).rotated(-PI / 4)
	# 停止直前の接触は、停止時にも円が触れていても回転中の速度を持つ。
	var before := axis + (Vector2(65, -4) - axis).rotated(-PI / 4 + 1.0e-6)
	var hit := item.sweep(before, Vector2.ZERO, 4.0, stop, true)
	_check(hit and hit.time < stop and hit.time > stop - 1.0e-6, "Lost pre-stop contact")
	if hit:
		var expected: Vector2 = (axis - hit.point).orthogonal() * -deg_to_rad(item.raise_speed)
		_check(hit.surface_velocity.is_equal_approx(expected), "Wrong pre-stop velocity")
		_check(is_equal_approx(hit.pose.get_rotation(), -deg_to_rad(item.raise_speed) * hit.time),
			"Wrong pre-stop pose")
	var velocity := Vector2.DOWN.rotated(-PI / 4) * 64.0
	var after := item.sweep(endpoint - velocity * 0.125, velocity, 4.0, 0.15, true)
	_check(after and absf(after.time - 0.125) < 1.0e-6 and after.surface_velocity == Vector2.ZERO,
		"Wrong post-stop contact")
	item.advance(stop, true)
	var stopped := item.contact_at(endpoint, 4.0)
	_check(stopped and stopped.surface_velocity == Vector2.ZERO, "Wrong velocity at stop")
	item.advance(1.0, false)
	var moving := item.sweep(Vector2(65, -15), Vector2.ZERO, 4.0, stop, true)
	_check(moving and moving.surface_velocity.y < 0.0, "Missing rotation velocity")
	item.advance(stop * 0.5, true)
	item.advance(stop * 0.25, false)
	_check(item.angular_velocity > 0.0, "Incorrect return direction")
	item.advance(1.0, false)
	_check(item.angular_velocity == 0.0, "Still rotating at rest")


func _test_contact(item: Flipper) -> void:
	var speed := Vector2(0, 100000)
	var hit := item.sweep(Vector2(55, -123), speed, 0.05, 0.01, false)
	_check(hit and absf(hit.time - 122.95 / speed.y) < 1.0e-7, "Missed fast crossing")
	var tangent := Vector2(item.length + item.tip_diameter * 0.5 + 4.0, -20)
	_check(not item.sweep(tangent, speed, 4.0, 0.01, false).is_empty(), "Missed tangent")
	_check(item.sweep(tangent + Vector2(0.01, 0), speed, 4.0, 0.01, false).is_empty(), "False hit")
	var overlap := item.sweep(Vector2(50, -3), Vector2.UP, 4.0, 0.1, false)
	_check(overlap and overlap.time == 0.0 and is_equal_approx(overlap.depth, 1.0), "Wrong overlap")


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error(message)
