extends Line2D
## ワールド座標系（top_level + 単位変換固定）で折れ線補間後のボール軌跡を描画するノード。

signal head_color_changed(color: Color)

const History = preload("res://gameplay/balls/ball_trail_history.gd")

@export_range(0.01, 0.40, 0.01, "suffix:s") var lifetime: float = 0.15
@export_range(0.25, 2.0, 0.05, "suffix:×") var width_scale: float = 1.0
@export_range(0.0, 0.40, 0.01, "suffix:s") var width_hold: float = 0.02

var radius: float = 24.0
var head_position_provider: Callable

var _history: History = History.new()
var _widths: Curve = Curve.new()
var _ages: Gradient = Gradient.new()
var _last_step_delta: float = 0.0
var _despawned: bool = false
var _despawn_elapsed: float = 0.0


func _ready() -> void:
	top_level = true
	# 親（Ball / Visual）の移動と二重変換にならないようワールド原点へ固定する。
	global_transform = Transform2D.IDENTITY
	width_curve = _widths
	gradient = _ages
	if texture is GradientTexture1D:
		var palette := texture as GradientTexture1D
		if not palette.changed.is_connected(sync_head_color):
			palette.changed.connect(sync_head_color)
		sync_head_color()


func _process(delta: float) -> void:
	# 親ノード移動の影響を完全に遮断し、頂点座標をそのままワールド座標として扱う。
	global_transform = Transform2D.IDENTITY

	if _history.is_empty():
		if get_point_count() > 0:
			clear_points()
		return

	var display_time: float
	var head_pos := Vector2.ZERO
	var include_head := not _despawned

	if _despawned:
		_despawn_elapsed += delta
		display_time = _history.get_elapsed() + _despawn_elapsed
	else:
		var fraction := clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
		display_time = _history.get_elapsed() - _last_step_delta * (1.0 - fraction)
		if head_position_provider.is_valid():
			head_pos = head_position_provider.call()

	var samples := (
		_history
		. visible_samples(
			display_time,
			head_pos,
			include_head,
			lifetime,
			width_hold,
		)
	)

	var centers := PackedVector2Array()
	var profile := PackedVector2Array()
	for sample in samples:
		var world_point := Vector2(sample.x, sample.y)
		var width_and_age := Vector2(sample.z, sample.w)
		if not centers.is_empty() and centers[-1].is_equal_approx(world_point):
			profile[-1] = width_and_age
			continue
		centers.append(world_point)
		profile.append(width_and_age)

	if centers.size() < 2:
		clear_points()
		if _despawned and _despawn_elapsed >= lifetime:
			_history.clear()
		return

	var distances := PackedFloat32Array([0.0])
	for index in range(1, centers.size()):
		distances.append(distances[-1] + centers[index - 1].distance_to(centers[index]))
	var total_length := distances[-1]
	if total_length <= 0.0001:
		clear_points()
		return

	var root_age := profile[-1].y
	var offsets := PackedFloat32Array()
	var ages := PackedColorArray()
	_widths.clear_points()
	for index in centers.size():
		var offset := distances[index] / total_length
		(
			_widths
			. add_point(
				Vector2(offset, profile[index].x),
				0.0,
				0.0,
				Curve.TANGENT_LINEAR,
				Curve.TANGENT_LINEAR,
			)
		)
		offsets.append(offset)
		ages.append(Color(1.0, 1.0, 1.0, clampf(profile[index].y - root_age, 0.0, 1.0)))
	_ages.offsets = offsets
	_ages.colors = ages
	width = radius * width_scale * 2.0
	points = centers


## 1物理フレーム分の経由点列を記録する。
func record_step(waypoints: Array[BallWaypoint], frame_delta: float) -> void:
	_despawned = false
	_despawn_elapsed = 0.0
	_last_step_delta = frame_delta
	_history.record_waypoints(waypoints, frame_delta, radius / 3.0, lifetime)


## ボール消滅時に新規サンプル追加を止め、残存軌跡の寿命減衰へ移行する。
func begin_despawn() -> void:
	_despawned = true
	_despawn_elapsed = 0.0


## 軌跡履歴と描画頂点を全消去する。
func clear() -> void:
	_despawned = false
	_despawn_elapsed = 0.0
	_last_step_delta = 0.0
	_history.clear()
	clear_points()


## テクスチャ先頭色を通知する。
func sync_head_color() -> void:
	var palette := texture as GradientTexture1D
	if palette != null and palette.gradient != null:
		head_color_changed.emit(palette.gradient.sample(0.0))
