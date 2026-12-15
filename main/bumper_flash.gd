extends Node2D

const Bumper = preload("res://experiments/playfield/bumpers/bumper.gd")

var _animation: Tween


func play() -> void:
	if _animation:
		_animation.kill()
	_animation = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_animation.tween_property(self, "scale", Vector2.ONE * 1.2, 0.05)
	_animation.tween_property(self, "scale", Vector2.ONE, 0.15)
	_animation.tween_callback(queue_free)


func _draw() -> void:
	draw_circle(Vector2.ZERO, (get_parent() as Bumper).radius, Color("#5eaf83"), true, -1, true)
