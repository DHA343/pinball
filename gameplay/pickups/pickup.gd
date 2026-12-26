class_name Pickup
extends Area2D

signal collected(pickup: Pickup)

@export_group("Collection")
@export var collect_sound: SoundCue
## 無効時は速度が負の反動中に回収半径内へ重なっても即回収せず、吸い込み開始後に回収する。
@export var collect_during_recoil: bool = false

@export_group("Attraction")
## 負の値にすると目標と反対側へ反動をつけてから吸い込まれる。
@export_range(-1500.0, 1500.0, 10.0, "suffix:px/s") var initial_speed: float = -420.0
@export_range(0.0, 0.5, 0.01) var initial_speed_variation: float = 0.15
@export_range(200.0, 25000.0, 100.0, "suffix:px/s²") var acceleration: float = 5500.0
@export_range(0.0, 0.5, 0.01) var acceleration_variation: float = 0.15
@export_range(1000.0, 20000.0, 250.0, "suffix:px/s") var max_speed: float = 10000.0
## 追従が長引いた場合に強制完了させる上限時間。
@export_range(0.2, 5.0, 0.05, "suffix:s") var max_duration: float = 1.5

var _is_collecting: bool = false
var _target_node: Node2D
var _collect_radius: float = 0.0
var _last_target_position: Vector2 = Vector2.ZERO
var _scalar_speed: float = 0.0
var _effective_accel: float = 0.0
var _elapsed: float = 0.0


func _ready() -> void:
	set_process(false)


func _process(delta: float) -> void:
	_elapsed += delta
	var target_position := _resolve_target_position()
	var to_target := target_position - global_position
	var distance := to_target.length()
	var direction := to_target / distance if not is_zero_approx(distance) else Vector2.DOWN

	var can_collect := collect_during_recoil or _scalar_speed >= 0.0
	if _elapsed >= max_duration or (can_collect and distance <= _collect_radius):
		global_position = target_position
		_complete_collection()
		return

	_scalar_speed = minf(_scalar_speed + _effective_accel * delta, max_speed)
	var step_distance := _scalar_speed * delta

	if _scalar_speed >= 0.0 and step_distance >= distance:
		global_position = target_position
		_complete_collection()
		return

	global_position += direction * step_distance


func is_collecting() -> bool:
	return _is_collecting


func collect(target: Node2D, collect_radius: float = 0.0) -> bool:
	if _is_collecting:
		return false
	assert(target != null, "Target node must not be null.")

	_is_collecting = true
	set_deferred(&"monitorable", false)
	_target_node = target
	_collect_radius = collect_radius
	_last_target_position = target.global_position
	_elapsed = 0.0
	_scalar_speed = initial_speed * _roll_variation(initial_speed_variation)
	_effective_accel = acceleration * _roll_variation(acceleration_variation)

	set_process(true)
	return true


func _complete_collection() -> void:
	if collect_sound != null:
		Sound.request(SoundRequest.new(collect_sound, global_position, self))
	collected.emit(self)

	set_process(false)
	queue_free()


func _resolve_target_position() -> Vector2:
	if is_instance_valid(_target_node):
		_last_target_position = _target_node.global_position
	return _last_target_position


func _roll_variation(variation: float) -> float:
	return randf_range(1.0 - variation, 1.0 + variation)
