@tool
extends Node2D
## 移動距離に応じて球面シェーダーの3D回転基底を更新する描画ノード。

const MAX_ROLL_SPEED: float = 36.0

## ハイライト有効時に差し替える本体色。アルファが 0 のときは差し替えない。
@export var highlight_color: Color = Color.TRANSPARENT

var radius: float = 24.0:
	set(value):
		radius = value
		queue_redraw()

var _orientation: Quaternion = Quaternion.IDENTITY
var _highlight_active: bool = false
var _base_body_color: Color
var _surface: ShaderMaterial


func _ready() -> void:
	_surface = material as ShaderMaterial


func _draw() -> void:
	var extent := Vector2.ONE * radius
	draw_rect(Rect2(-extent, extent * 2.0), Color.WHITE)


## 1物理ステップの経由点列から球体の転がり回転を積算してシェーダーへ反映する。
func record_waypoints(waypoints: Array[BallWaypoint], frame_delta: float) -> void:
	if waypoints.size() < 2 or frame_delta <= 0.0:
		return
	var total_distance := 0.0
	for index in range(waypoints.size() - 1):
		total_distance += waypoints[index].position.distance_to(waypoints[index + 1].position)
	if total_distance <= 0.0001:
		return

	var factor := minf(1.0, radius * MAX_ROLL_SPEED * frame_delta / total_distance)
	for index in range(waypoints.size() - 1):
		var travel := waypoints[index + 1].position - waypoints[index].position
		var distance := travel.length()
		if distance <= 0.0001:
			continue
		# カメラ座標系では +Z が視点側を向き、画面の +Y は 3D の -Y を向く。
		var axis := Vector3(travel.y, travel.x, 0.0) / distance
		var angle := distance / radius * factor
		_orientation = (Quaternion(axis, angle) * _orientation).normalized()
	_update_surface_basis()


## 転がり姿勢とハイライト状態を初期状態へ戻す。
func reset_roll() -> void:
	_orientation = Quaternion.IDENTITY
	_update_surface_basis()
	set_highlight_active(false)


## 本体色のハイライト表示を切り替える。
func set_highlight_active(active: bool) -> void:
	if _surface == null:
		_surface = material as ShaderMaterial
	if _surface == null:
		return
	var show_highlight := active and highlight_color.a > 0.0
	if show_highlight == _highlight_active:
		return
	if show_highlight:
		_base_body_color = _surface.get_shader_parameter(&"body_color")
	(
		_surface
		. set_shader_parameter(
			&"body_color",
			highlight_color if show_highlight else _base_body_color,
		)
	)
	_highlight_active = show_highlight


func _update_surface_basis() -> void:
	if _surface == null:
		_surface = material as ShaderMaterial
	if _surface != null:
		_surface.set_shader_parameter(&"surface_basis", Basis(_orientation).transposed())
