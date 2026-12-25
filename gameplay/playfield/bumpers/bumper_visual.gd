@tool
extends Node2D
## Bumper の半径と作動イベントを購読して通常円およびヒット演出を描画する Visual 子ノード。

@export var body_color: Color = Color("#5eaf83"):
	set(value):
		body_color = value
		queue_redraw()

@export var flash_color: Color = Color(0.68, 0.96, 0.81, 0.85):
	set(value):
		flash_color = value
		queue_redraw()

var _bumper: Bumper
var _flash_scale: float = 1.0
var _flash_alpha: float = 0.0
var _tween: Tween


func _enter_tree() -> void:
	_bumper = get_parent() as Bumper
	if _bumper == null:
		return
	if not _bumper.shape_changed.is_connected(_on_shape_changed):
		_bumper.shape_changed.connect(_on_shape_changed)
	if not Engine.is_editor_hint() and not _bumper.hit.is_connected(_on_bumper_hit):
		_bumper.hit.connect(_on_bumper_hit)


func _ready() -> void:
	queue_redraw()


func _exit_tree() -> void:
	if _tween != null:
		_tween.kill()
		_tween = null
	if is_instance_valid(_bumper):
		if _bumper.shape_changed.is_connected(_on_shape_changed):
			_bumper.shape_changed.disconnect(_on_shape_changed)
		if _bumper.hit.is_connected(_on_bumper_hit):
			_bumper.hit.disconnect(_on_bumper_hit)
	_bumper = null


func _draw() -> void:
	if _bumper == null:
		return
	draw_circle(Vector2.ZERO, _bumper.radius, body_color, true, -1.0, true)
	if _flash_alpha > 0.001:
		var color := Color(
			flash_color.r, flash_color.g, flash_color.b, flash_color.a * _flash_alpha
		)
		draw_circle(Vector2.ZERO, _bumper.radius * _flash_scale, color, true, -1.0, true)


func _on_shape_changed() -> void:
	queue_redraw()


func _on_bumper_hit(_point: Vector2) -> void:
	if _tween != null:
		_tween.kill()
	_flash_scale = 1.0
	_flash_alpha = 1.0
	queue_redraw()
	_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_method(_set_flash_scale, 1.0, 1.2, 0.05)
	_tween.tween_method(_set_flash_fade, 1.0, 0.0, 0.15)


func _set_flash_scale(value: float) -> void:
	_flash_scale = value
	queue_redraw()


func _set_flash_fade(progress: float) -> void:
	_flash_scale = lerpf(1.0, 1.2, progress)
	_flash_alpha = progress
	queue_redraw()
