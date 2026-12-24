extends RefCounted
## 経由点列（衝突点を含む折れ線）を時刻付きで保持し、表示時刻に応じた可視軌跡サンプルを返す。

var _samples: Array[Sample] = []
var _elapsed: float = 0.0
var _sample_progress: float = 0.0


## 保持サンプルが空であるかを返す。
func is_empty() -> bool:
	return _samples.is_empty()


## 最新物理ステップの終了時刻を返す。
func get_elapsed() -> float:
	return _elapsed


## 1物理フレーム分の経由点列を記録し、寿命切れの古いサンプルを破棄する。
func record_waypoints(
	waypoints: Array[BallWaypoint],
	frame_delta: float,
	spacing: float,
	lifetime: float,
) -> void:
	if frame_delta <= 0.0:
		return

	if _samples.is_empty() and not waypoints.is_empty():
		_samples.append(Sample.new(waypoints[0].position, _elapsed))

	var step_spacing := maxf(spacing, 1.0)
	for index in range(waypoints.size() - 1):
		var start_wp := waypoints[index]
		var end_wp := waypoints[index + 1]
		var start := start_wp.position
		var end := end_wp.position
		var distance := start.distance_to(end)
		var start_time := _elapsed + start_wp.time_ratio * frame_delta
		var end_time := _elapsed + end_wp.time_ratio * frame_delta

		if distance > 0.0001:
			var offset := step_spacing - _sample_progress
			while offset < distance - 0.001:
				var ratio := offset / distance
				(
					_samples
					. append(
						(
							Sample
							. new(
								start.lerp(end, ratio),
								lerpf(start_time, end_time, ratio),
							)
						)
					)
				)
				offset += step_spacing
			_sample_progress = fposmod(_sample_progress + distance, step_spacing)

		# 壁・バンパー等の衝突折れ点およびステップ終点を厳密に保持する。
		if distance > 0.0001 or _samples.is_empty():
			_append_sample(end, end_time)
			_sample_progress = 0.0

	_elapsed += frame_delta
	_prune(_elapsed - frame_delta - lifetime)


## 表示時刻・補間先頭座標に対する可視サンプル配列（x, y, width_ratio, age_ratio）を返す。
func visible_samples(
	display_time: float,
	head_position: Vector2,
	include_head: bool,
	lifetime: float,
	width_hold: float,
) -> PackedVector4Array:
	var result := PackedVector4Array()
	if _samples.is_empty() or lifetime <= 0.0:
		return result

	var oldest_time := display_time - lifetime
	var taper_duration := lifetime - width_hold

	for index in _samples.size():
		var sample := _samples[index]
		if sample.born_at > display_time:
			break
		if sample.born_at <= oldest_time:
			if index + 1 < _samples.size() and _samples[index + 1].born_at > oldest_time:
				var next_sample := _samples[index + 1]
				var seg_end_time := minf(next_sample.born_at, display_time)
				var span := next_sample.born_at - sample.born_at
				if span > 0.000001 and seg_end_time > oldest_time:
					var tail_ratio := clampf((oldest_time - sample.born_at) / span, 0.0, 1.0)
					var tail_point := sample.point.lerp(next_sample.point, tail_ratio)
					result.append(Vector4(tail_point.x, tail_point.y, 0.0, 1.0))
			continue

		var age := display_time - sample.born_at
		var time_left := lifetime - age
		var width_ratio := minf(time_left / taper_duration, 1.0) if taper_duration > 0.0 else 1.0
		result.append(Vector4(sample.point.x, sample.point.y, width_ratio, age / lifetime))

	if include_head:
		result.append(Vector4(head_position.x, head_position.y, 1.0, 0.0))
	return result


## 保持履歴を全消去する。
func clear() -> void:
	_samples.clear()
	_elapsed = 0.0
	_sample_progress = 0.0


func _append_sample(world_point: Vector2, time: float) -> void:
	if not _samples.is_empty():
		var last := _samples[-1]
		if last.point.is_equal_approx(world_point):
			last.born_at = maxf(last.born_at, time)
			return
	_samples.append(Sample.new(world_point, time))


func _prune(oldest_visible: float) -> void:
	while _samples.size() >= 2 and _samples[1].born_at <= oldest_visible:
		_samples.pop_front()


class Sample:
	var point: Vector2
	var born_at: float

	func _init(world_point: Vector2, time: float) -> void:
		point = world_point
		born_at = time
