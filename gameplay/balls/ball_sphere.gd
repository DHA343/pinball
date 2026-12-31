@tool
extends Node2D
## 移動変位に応じて球面シェーダーの3D回転基底を更新する描画ノード。

const MAX_ROLL_SPEED: float = 36.0

@export_range(4.0, 64.0, 1.0, "suffix:px") var radius: float = 24.0:
	set(value):
		radius = value
		queue_redraw()

var _orientation: Quaternion = Quaternion.IDENTITY
var _surface: ShaderMaterial


func _ready() -> void:
	_surface = material as ShaderMaterial
	if not Engine.is_editor_hint():
		assert(_surface != null, "Material must be a ShaderMaterial.")


func _draw() -> void:
	var extent := Vector2.ONE * radius
	draw_rect(Rect2(-extent, extent * 2.0), Color.WHITE)


## 1物理ステップの変位ベクトルから球体の転がり回転を積算してシェーダーへ反映する。
func roll(displacement: Vector2, frame_delta: float) -> void:
	if displacement.is_zero_approx() or frame_delta <= 0.0:
		return

	var distance := displacement.length()
	var factor := minf(1.0, radius * MAX_ROLL_SPEED * frame_delta / distance)
	# カメラ座標系では +Z が視点側を向き、画面の +Y は 3D の -Y を向く。
	var axis := Vector3(displacement.y, displacement.x, 0.0) / distance
	var angle := distance / radius * factor
	_orientation = (Quaternion(axis, angle) * _orientation).normalized()
	_update_surface_basis()


## 転がり姿勢を初期状態へ戻す。
func reset() -> void:
	_orientation = Quaternion.IDENTITY
	_update_surface_basis()


func _update_surface_basis() -> void:
	_surface.set_shader_parameter(&"surface_basis", Basis(_orientation).transposed())
