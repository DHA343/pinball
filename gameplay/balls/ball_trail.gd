extends Line2D
## ワールド座標系で衝突点と時刻比率を保持し、補間済みボール位置とズレなく軌跡を描画するノード。

@export_range(0.01, 0.40, 0.01, "suffix:s") var lifetime: float = 0.15
@export_range(0.0, 0.40, 0.01, "suffix:s") var width_hold: float = 0.02
@export_range(1.0, 32.0, 1.0, "suffix:px") var sample_spacing: float = 8.0

var _history_positions: PackedVector2Array = PackedVector2Array()
var _history_ages: PackedFloat32Array = PackedFloat32Array()

var _step_start_position: Vector2 = Vector2.ZERO
var _step_end_position: Vector2 = Vector2.ZERO
var _step_bounce_positions: PackedVector2Array = PackedVector2Array()
var _step_bounce_ratios: PackedFloat32Array = PackedFloat32Array()
var _step_delta: float = 0.0
var _has_step: bool = false

var _widths: Curve = Curve.new()
var _ages: Gradient = Gradient.new()


func _ready() -> void:
	top_level = true
	# 親（Ball / Visual）の移動と二重変換にならないようワールド原点へ固定する。
	global_transform = Transform2D.IDENTITY
	width_curve = _widths
	gradient = _ages


## 1物理ステップの始点・終点・フレーム内衝突点・時刻比率を記録する。
func record_step(
	previous_position: Vector2,
	current_position: Vector2,
	bounce_positions: PackedVector2Array,
	bounce_ratios: PackedFloat32Array,
	delta: float,
) -> void:
	if _has_step:
		_commit_active_step_to_history()

	_step_start_position = previous_position
	_step_end_position = current_position
	_step_bounce_positions = PackedVector2Array(bounce_positions)
	_step_bounce_ratios = PackedFloat32Array(bounce_ratios)
	_step_delta = delta
	_has_step = true


## 現在の描画フレームの補間座標と時刻比率に合わせて軌跡頂点・幅曲線・年齢グラデーションを更新する。
func update_display(head_position: Vector2, fraction: float) -> void:
	if not _has_step:
		clear_points()
		return

	var current_offset := fraction * _step_delta
	var samples_pos := PackedVector2Array()
	var samples_age := PackedFloat32Array()

	for i in range(_history_positions.size()):
		_append_sample(
			samples_pos, samples_age, _history_positions[i], _history_ages[i] + current_offset
		)

	var seg_start := _step_start_position
	var seg_start_age := current_offset
	for i in range(_step_bounce_positions.size()):
		var ratio := _step_bounce_ratios[i]
		if ratio < fraction:
			var bounce_pos := _step_bounce_positions[i]
			var bounce_age := (fraction - ratio) * _step_delta
			_append_subdivided_segment(
				samples_pos, samples_age, seg_start, seg_start_age, bounce_pos, bounce_age
			)
			seg_start = bounce_pos
			seg_start_age = bounce_age

	_append_subdivided_segment(
		samples_pos, samples_age, seg_start, seg_start_age, head_position, 0.0
	)

	var centers := PackedVector2Array()
	var visible_ages := PackedFloat32Array()
	_trim_to_lifetime(samples_pos, samples_age, centers, visible_ages)

	if centers.size() < 2:
		clear_points()
		return

	var distances := PackedFloat32Array([0.0])
	for index in range(1, centers.size()):
		distances.append(distances[index - 1] + centers[index - 1].distance_to(centers[index]))
	var total_length := distances[distances.size() - 1]
	if is_zero_approx(total_length):
		clear_points()
		return

	var taper_duration := lifetime - width_hold
	var offsets := PackedFloat32Array()
	var colors := PackedColorArray()
	_widths.clear_points()
	for index in range(centers.size()):
		var offset := distances[index] / total_length
		var age := visible_ages[index]
		var width_ratio := (
			minf((lifetime - age) / taper_duration, 1.0) if taper_duration > 0.0 else 1.0
		)
		(
			_widths
			. add_point(
				Vector2(offset, width_ratio),
				0.0,
				0.0,
				Curve.TANGENT_LINEAR,
				Curve.TANGENT_LINEAR,
			)
		)
		offsets.append(offset)
		colors.append(Color(1.0, 1.0, 1.0, clampf(age / lifetime, 0.0, 1.0)))

	_ages.offsets = offsets
	_ages.colors = colors
	points = centers


func clear() -> void:
	_history_positions.clear()
	_history_ages.clear()
	_step_bounce_positions.clear()
	_step_bounce_ratios.clear()
	_step_delta = 0.0
	_has_step = false
	clear_points()


func _commit_active_step_to_history() -> void:
	for i in range(_history_ages.size()):
		_history_ages[i] += _step_delta

	var seg_start := _step_start_position
	var seg_start_age := _step_delta
	for i in range(_step_bounce_positions.size()):
		var bounce_pos := _step_bounce_positions[i]
		var bounce_age := (1.0 - _step_bounce_ratios[i]) * _step_delta
		_append_subdivided_segment(
			_history_positions, _history_ages, seg_start, seg_start_age, bounce_pos, bounce_age
		)
		seg_start = bounce_pos
		seg_start_age = bounce_age

	_append_subdivided_segment(
		_history_positions, _history_ages, seg_start, seg_start_age, _step_end_position, 0.0
	)

	# 末尾補間のため寿命を超えた直前1点まで残し、それより古い履歴を削除する。
	var drop_count := 0
	var count := _history_ages.size()
	while drop_count < count - 1 and _history_ages[drop_count + 1] > lifetime:
		drop_count += 1
	if drop_count > 0:
		_history_positions = _history_positions.slice(drop_count)
		_history_ages = _history_ages.slice(drop_count)


func _append_subdivided_segment(
	positions: PackedVector2Array,
	ages: PackedFloat32Array,
	start_pos: Vector2,
	start_age: float,
	end_pos: Vector2,
	end_age: float,
) -> void:
	_append_sample(positions, ages, start_pos, start_age)
	var distance := start_pos.distance_to(end_pos)
	if distance > sample_spacing:
		var offset := sample_spacing
		while offset < distance - 0.001:
			var t := offset / distance
			_append_sample(
				positions,
				ages,
				start_pos.lerp(end_pos, t),
				lerpf(start_age, end_age, t),
			)
			offset += sample_spacing
	_append_sample(positions, ages, end_pos, end_age)


func _trim_to_lifetime(
	samples_pos: PackedVector2Array,
	samples_age: PackedFloat32Array,
	out_positions: PackedVector2Array,
	out_ages: PackedFloat32Array,
) -> void:
	var count := samples_pos.size()
	for i in range(count):
		var age := samples_age[i]
		if age > lifetime:
			if i + 1 < count and samples_age[i + 1] <= lifetime:
				var next_age := samples_age[i + 1]
				var span := age - next_age
				var t := (
					clampf((age - lifetime) / span, 0.0, 1.0) if not is_zero_approx(span) else 1.0
				)
				var tail_point := samples_pos[i].lerp(samples_pos[i + 1], t)
				_append_sample(out_positions, out_ages, tail_point, lifetime)
			continue
		_append_sample(out_positions, out_ages, samples_pos[i], age)


func _append_sample(
	positions: PackedVector2Array,
	ages: PackedFloat32Array,
	point: Vector2,
	age: float,
) -> void:
	if not positions.is_empty() and positions[positions.size() - 1].is_equal_approx(point):
		ages[ages.size() - 1] = minf(ages[ages.size() - 1], age)
		return
	positions.append(point)
	ages.append(age)
