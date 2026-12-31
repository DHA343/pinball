## 衝突点座標と時刻比率を履歴へ記録し、補間済みボール位置とズレなく軌跡を描画する。
extends Line2D

@export_range(0.05, 1.0, 0.01, "suffix:s") var trail_lifetime: float = 0.22

var _history_positions: PackedVector2Array = PackedVector2Array()
var _history_ages: PackedFloat32Array = PackedFloat32Array()

var _step_start_position: Vector2 = Vector2.ZERO
var _step_bounce_positions: PackedVector2Array = PackedVector2Array()
var _step_bounce_ratios: PackedFloat32Array = PackedFloat32Array()
var _step_delta: float = 0.0
var _has_step: bool = false


func _ready() -> void:
	top_level = true


## 1物理ステップの始点・フレーム内衝突点・時刻比率を記録する。
func record_step(
	previous_position: Vector2,
	bounce_positions: PackedVector2Array,
	bounce_ratios: PackedFloat32Array,
	delta: float,
) -> void:
	if _has_step:
		_commit_active_step_to_history()

	_step_start_position = previous_position
	_step_bounce_positions = PackedVector2Array(bounce_positions)
	_step_bounce_ratios = PackedFloat32Array(bounce_ratios)
	_step_delta = delta
	_has_step = true


## 現在の描画フレームの補間座標と時刻比率に合わせて軌跡頂点を更新する。
func update_display(head_position: Vector2, fraction: float) -> void:
	if not _has_step:
		clear_points()
		return

	var current_offset := fraction * _step_delta
	var samples_pos := PackedVector2Array()
	var samples_age := PackedFloat32Array()

	for i in range(_history_positions.size()):
		samples_pos.append(_history_positions[i])
		samples_age.append(_history_ages[i] + current_offset)

	samples_pos.append(_step_start_position)
	samples_age.append(current_offset)

	for i in range(_step_bounce_positions.size()):
		var ratio := _step_bounce_ratios[i]
		if ratio < fraction:
			samples_pos.append(_step_bounce_positions[i])
			samples_age.append((fraction - ratio) * _step_delta)

	samples_pos.append(head_position)
	samples_age.append(0.0)

	points = _trim_to_lifetime(samples_pos, samples_age)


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

	_history_positions.append(_step_start_position)
	_history_ages.append(_step_delta)

	for i in range(_step_bounce_positions.size()):
		var age_at_step_end := (1.0 - _step_bounce_ratios[i]) * _step_delta
		_history_positions.append(_step_bounce_positions[i])
		_history_ages.append(age_at_step_end)

	# 末尾補間のため寿命を少し超えた直前1点まで残し、それより古い履歴を削除する。
	var drop_count := 0
	var count := _history_ages.size()
	while drop_count < count - 1 and _history_ages[drop_count + 1] > trail_lifetime:
		drop_count += 1
	if drop_count > 0:
		_history_positions = _history_positions.slice(drop_count)
		_history_ages = _history_ages.slice(drop_count)


func _trim_to_lifetime(
	samples_pos: PackedVector2Array,
	samples_age: PackedFloat32Array,
) -> PackedVector2Array:
	var count := samples_pos.size()
	var result := PackedVector2Array()
	for i in range(count):
		var age := samples_age[i]
		if age > trail_lifetime:
			if i + 1 < count and samples_age[i + 1] <= trail_lifetime:
				var next_age := samples_age[i + 1]
				var span := age - next_age
				var t := (
					clampf((age - trail_lifetime) / span, 0.0, 1.0)
					if not is_zero_approx(span)
					else 1.0
				)
				var tail_point := samples_pos[i].lerp(samples_pos[i + 1], t)
				_append_unique_point(result, tail_point)
			continue
		_append_unique_point(result, samples_pos[i])

	return result


func _append_unique_point(target: PackedVector2Array, point: Vector2) -> void:
	if not target.is_empty() and target[target.size() - 1].is_equal_approx(point):
		return
	target.append(point)
