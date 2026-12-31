## ピンボール物理コア（フェーズ1）の単体検証シーン制御。
extends Node2D

signal playfield_changed(playfield: Node)

const BallScript = preload("ball.gd")
const BumperScript = preload("bumper.gd")
const PinballStepperScript = preload("pinball_stepper.gd")
const WallScript = preload("wall.gd")

const _SPAWN_POSITION: Vector2 = Vector2(960.0, 140.0)
const _SPAWN_HORIZONTAL_SPEED: float = 240.0

var _bounce_count: int = 0
var _bumper_hit_count: int = 0
var _drain_count: int = 0
var _display_speed: float = 0.0
var _spawn_direction: float = 1.0

@onready var _stepper: PinballStepperScript = $PinballStepper
@onready var _playfield: Node2D = $Playfield
@onready var _boundary_wall: WallScript = $Playfield/BoundaryWall
@onready var _left_slingshot: WallScript = $Playfield/LeftSlingshot
@onready var _right_slingshot: WallScript = $Playfield/RightSlingshot
@onready var _ball: BallScript = $Ball
@onready var _drain_area: Area2D = $Playfield/BallDrainArea
@onready var _respawn_timer: Timer = $RespawnTimer
@onready var _status_label: Label = $Hud/StatusLabel


func _ready() -> void:
	_setup_walls()
	_connect_signals()
	playfield_changed.emit(_playfield)
	_spawn_ball()


func _process(_delta: float) -> void:
	_update_status_label()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo and key_event.keycode == KEY_R:
			_respawn_timer.stop()
			_spawn_ball()


func _on_ball_bounced(_world_position: Vector2, _time_ratio: float) -> void:
	_bounce_count += 1


func _on_ball_moved(previous_position: Vector2, current_position: Vector2, delta: float) -> void:
	_display_speed = previous_position.distance_to(current_position) / delta


func _on_ball_placed(_world_position: Vector2) -> void:
	_display_speed = 0.0


func _on_ball_despawned() -> void:
	_display_speed = 0.0


func _on_bumper_hit(_point: Vector2) -> void:
	_bumper_hit_count += 1


func _on_drain_area_body_entered(body: Node2D) -> void:
	if body != _ball or not _ball.is_active():
		return

	_drain_count += 1
	_ball.despawn()
	_respawn_timer.start()


func _on_respawn_timer_timeout() -> void:
	_spawn_ball()


func _setup_walls() -> void:
	# 辺ごとに反発係数を切り替えた外周壁（上部=高反発、側面=中反発、インレーン=低反発）。
	_boundary_wall.clear_segments()
	_boundary_wall.add_segment(Vector2(600.0, 40.0), Vector2(1320.0, 40.0), 0.85)
	_boundary_wall.add_segment(Vector2(1320.0, 40.0), Vector2(1440.0, 160.0), 0.85)
	_boundary_wall.add_segment(Vector2(1440.0, 160.0), Vector2(1440.0, 795.0), 0.65)
	_boundary_wall.add_segment(Vector2(1440.0, 795.0), Vector2(1247.0, 893.0), 0.25)
	_boundary_wall.add_segment(Vector2(673.0, 893.0), Vector2(480.0, 795.0), 0.25)
	_boundary_wall.add_segment(Vector2(480.0, 795.0), Vector2(480.0, 160.0), 0.65)
	_boundary_wall.add_segment(Vector2(480.0, 160.0), Vector2(600.0, 40.0), 0.85)

	# 左右の高反発スリングショット壁。
	_left_slingshot.clear_segments()
	_left_slingshot.add_segment(Vector2(560.0, 560.0), Vector2(655.0, 745.0), 0.95)
	_left_slingshot.add_segment(Vector2(655.0, 745.0), Vector2(560.0, 690.0), 0.5)
	_left_slingshot.add_segment(Vector2(560.0, 690.0), Vector2(560.0, 560.0), 0.5)

	_right_slingshot.clear_segments()
	_right_slingshot.add_segment(Vector2(1360.0, 560.0), Vector2(1360.0, 690.0), 0.5)
	_right_slingshot.add_segment(Vector2(1360.0, 690.0), Vector2(1265.0, 745.0), 0.5)
	_right_slingshot.add_segment(Vector2(1265.0, 745.0), Vector2(1360.0, 560.0), 0.95)


func _connect_signals() -> void:
	playfield_changed.connect(_stepper.set_playfield)
	_ball.bounced.connect(_on_ball_bounced)
	_ball.moved.connect(_on_ball_moved)
	_ball.placed.connect(_on_ball_placed)
	_ball.despawned.connect(_on_ball_despawned)
	_drain_area.body_entered.connect(_on_drain_area_body_entered)
	_respawn_timer.timeout.connect(_on_respawn_timer_timeout)

	for child in _playfield.get_children():
		if child is BumperScript:
			var bumper := child as BumperScript
			bumper.hit.connect(_on_bumper_hit)


func _spawn_ball() -> void:
	var initial_velocity := Vector2(_SPAWN_HORIZONTAL_SPEED * _spawn_direction, 0.0)
	_spawn_direction = -_spawn_direction
	_ball.place(_SPAWN_POSITION, initial_velocity)


func _update_status_label() -> void:
	var state := "ACTIVE" if _ball.is_active() else "RESPAWNING"
	_status_label.text = (
		"Pinball Physics Prototype (Phase 1)\n"
		+ (
			"FPS: %d | Physics: %d Hz | Ball: %s\n"
			% [Engine.get_frames_per_second(), Engine.physics_ticks_per_second, state]
		)
		+ (
			"Speed: %.0f px/s | Bounces: %d | Bumpers: %d | Drains: %d\n"
			% [_display_speed, _bounce_count, _bumper_hit_count, _drain_count]
		)
		+ "Controls: [A / Left] Left Flipper | [D / Right] Right Flipper | [Space] Both | [R] Respawn"
	)
