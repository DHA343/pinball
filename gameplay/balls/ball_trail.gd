extends Line2D

const History = preload("res://gameplay/balls/ball_trail_history.gd")

@export_range(0.01, 0.40, 0.01, "suffix:s") var lifetime: float = 0.15
@export_range(0.25, 2.0, 0.05, "suffix:×") var width_scale: float = 1.0
@export_range(0.0, 0.40, 0.01, "suffix:s") var width_hold: float = 0.02

var _history: History = History.new()
var _widths: Curve = Curve.new()
var _ages: Gradient = Gradient.new()

@onready var _ball: Ball = get_parent() as Ball


func _ready() -> void:
	width_curve = _widths
	gradient = _ages
	_ball.traveled.connect(_on_ball_traveled)
	_ball.repositioned.connect(_on_ball_repositioned)
	if texture is GradientTexture1D:
		texture.changed.connect(_sync_outline_color)
		_sync_outline_color()


func _physics_process(delta: float) -> void:
	_history.advance(delta, lifetime)


func _process(_delta: float) -> void:
	if _history.is_empty() and get_point_count() == 0:
		return
	# top_level の軌跡がボール本体に重ならないよう、一段奥に描く。
	z_index = _ball.z_index - 1
	var samples := _history.visible_samples(_ball.get_interpolation_delay(), lifetime, width_hold)
	var centers := PackedVector2Array()
	var profile := PackedVector2Array()
	for sample in samples:
		var center := to_local(Vector2(sample.x, sample.y))
		var width_and_age := Vector2(sample.z, sample.w)
		if not centers.is_empty() and centers[-1].is_equal_approx(center):
			profile[-1] = width_and_age
			continue
		centers.append(center)
		profile.append(width_and_age)
	if centers.size() < 2:
		clear_points()
		return

	# Line2D は線に沿った距離で補間する。各点の経過時間は頂点のアルファ値に格納する。
	var distances := PackedFloat32Array([0.0])
	for index in range(1, centers.size()):
		distances.append(distances[-1] + centers[index - 1].distance_to(centers[index]))
	var total_length := distances[-1]
	var root_age := profile[-1].y
	var offsets := PackedFloat32Array()
	var ages := PackedColorArray()
	_widths.clear_points()
	for index in centers.size():
		var offset := distances[index] / total_length
		_widths.add_point(
			Vector2(offset, profile[index].x), 0.0, 0.0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR
		)
		offsets.append(offset)
		ages.append(Color(1.0, 1.0, 1.0, profile[index].y - root_age))
	_ages.offsets = offsets
	_ages.colors = ages
	width = _ball.radius * width_scale * 2.0
	points = centers


func _on_ball_traveled(
	start: Vector2,
	end: Vector2,
	start_time: float,
	end_time: float,
) -> void:
	_history.record(start, end, start_time, end_time, _ball.radius / 3.0)


func _on_ball_repositioned() -> void:
	_history.clear()
	clear_points()


func _sync_outline_color() -> void:
	var palette := texture as GradientTexture1D
	if palette != null and palette.gradient != null:
		_ball.aura_color = palette.gradient.sample(0.0)
