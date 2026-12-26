class_name ImpactCamera
extends Camera2D

const NOISE_SPEED: float = 36.0
const NOISE_Y_OFFSET: float = 1000.0

@export_range(0.01, 0.5, 0.01, "suffix:s") var shake_duration: float = 0.16
@export var shake_amplitude: Vector2 = Vector2(24.0, 16.0)

var _noise := FastNoiseLite.new()
var _phase: float = 0.0
var _shakes: Array[Shake] = []


func _enter_tree() -> void:
	CameraShake.requested.connect(_on_shake_requested)


func _ready() -> void:
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	_noise.frequency = 1.0
	# 戦闘やスポーンが使う乱数列から独立させる。
	_noise.seed = get_instance_id()


func _process(delta: float) -> void:
	if _shakes.is_empty() and offset == Vector2.ZERO:
		return
	var strength := 0.0
	for index in range(_shakes.size() - 1, -1, -1):
		var shake := _shakes[index]
		var remaining_ratio := 1.0 - shake.elapsed / shake_duration
		var contribution := shake.strength * remaining_ratio * remaining_ratio
		strength += (1.0 - strength) * contribution
		shake.elapsed += delta
		if shake.elapsed >= shake_duration:
			_shakes.remove_at(index)
	var sample := Vector2(_noise.get_noise_1d(_phase), _noise.get_noise_1d(_phase + NOISE_Y_OFFSET))
	offset = sample.limit_length() * shake_amplitude * strength
	_phase += delta * NOISE_SPEED
	force_update_scroll()


func _exit_tree() -> void:
	CameraShake.requested.disconnect(_on_shake_requested)


func _on_shake_requested(strength: float) -> void:
	var shake := Shake.new()
	shake.strength = strength
	_shakes.append(shake)


class Shake:
	var strength: float
	var elapsed: float = 0.0
