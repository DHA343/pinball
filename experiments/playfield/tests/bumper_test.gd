extends SceneTree

const Bumper = preload("res://experiments/playfield/bumpers/bumper.gd")


func _initialize() -> void:
	var bumper := Bumper.new()
	var normal := Vector2(3, 4).normalized()
	var tangent := normal.orthogonal() * 250.0
	var cases := {100: 1000, 500: 1000, 1000: 1000, 2000: 2000, 3000: 3000, 0: 0, -100: 100}
	var failed := false
	for speed: int in cases:
		var result := bumper.rebound_velocity(tangent - normal * speed, normal)
		if not result.is_equal_approx(tangent + normal * float(cases[speed])):
			push_error("Unexpected rebound at %d px/s: %s" % [speed, result])
			failed = true
	bumper.min_rebound_speed = 0.0
	if bumper.rebound_velocity(Vector2.LEFT, Vector2.RIGHT) != Vector2.RIGHT:
		push_error("Expected elastic reflection")
		failed = true
	bumper.free()
	quit(1 if failed else 0)
