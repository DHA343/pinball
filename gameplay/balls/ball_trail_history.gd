extends RefCounted

var _samples: Array[Sample]
var _elapsed: float
var _sample_progress: float


func is_empty() -> bool:
	return _samples.is_empty()


func advance(delta: float, lifetime: float) -> void:
	_elapsed += delta
	# 補間後のフレームにまだ表示される可能性があるサンプルを残す。
	var oldest_visible := _elapsed - delta - lifetime
	while not _samples.is_empty() and _samples[0].born_at <= oldest_visible:
		_samples.pop_front()


func record(
	start: Vector2,
	end: Vector2,
	start_time: float,
	end_time: float,
	spacing: float,
) -> void:
	var distance := start.distance_to(end)
	var offset := spacing - _sample_progress
	while offset <= distance:
		var fraction := offset / distance
		var point := start.lerp(end, fraction)
		var born_at := _elapsed + lerpf(start_time, end_time, fraction)
		_samples.append(Sample.new(point, born_at))
		offset += spacing
	_sample_progress = fposmod(_sample_progress + distance, spacing)


## 各要素にはワールド座標の位置、幅の割合、経過時間の割合を格納する。
func visible_samples(delay: float, lifetime: float, width_hold: float) -> PackedVector4Array:
	var samples := PackedVector4Array()
	var display_time := _elapsed - delay
	var taper_duration := lifetime - width_hold
	for sample in _samples:
		var age := display_time - sample.born_at
		if age < 0.0:
			break
		var time_left := lifetime - age
		if time_left <= 0.0:
			continue
		var width := minf(time_left / taper_duration, 1.0) if taper_duration > 0.0 else 1.0
		samples.append(Vector4(sample.point.x, sample.point.y, width, age / lifetime))
	return samples


func clear() -> void:
	_samples.clear()
	_elapsed = 0.0
	_sample_progress = 0.0


class Sample:
	var point: Vector2
	var born_at: float

	func _init(world_point: Vector2, time: float) -> void:
		point = world_point
		born_at = time
