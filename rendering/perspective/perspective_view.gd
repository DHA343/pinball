class_name PerspectiveView
extends Node
## 2D 盤面を拡張 SubViewport へ描画し、3D 平面板と Camera3D で斜め視点に投影する。

## 有効時は 3D 平面板による斜め投影を表示する。無効時は通常の 2D 表示へ戻る。
@export var enabled: bool = true:
	set(value):
		if enabled == value:
			return

		enabled = value
		if is_node_ready():
			_apply_enabled_state()

## 投影結果を出力する CanvasLayer のレイヤー番号。
@export_range(-128, 128, 1) var output_layer: int = 1:
	set(value):
		if output_layer == value:
			return

		output_layer = value
		if is_node_ready():
			_output_layer.layer = output_layer

## 盤面を奥へ倒す角度。大きいほど斜め下から覗き込む見え方になる。
@export_range(0.0, 45.0, 0.5, "suffix:deg") var tilt_angle_deg: float = 15.0:
	set(value):
		if is_equal_approx(tilt_angle_deg, value):
			return

		tilt_angle_deg = value
		if is_node_ready():
			_update_projection_rig()

## 透視投影の垂直視野角。大きいほど手前と奥の遠近差が強くなる。
@export_range(15.0, 90.0, 0.5, "suffix:deg") var fov_deg: float = 45.0:
	set(value):
		if is_equal_approx(fov_deg, value):
			return

		fov_deg = value
		if is_node_ready():
			_update_projection_rig()

## 左右上の見切れ防止と手前側の解像度維持に使う 2D 撮影領域の拡張倍率。
@export_range(1.0, 2.0, 0.05) var overscan_scale: float = 1.25:
	set(value):
		if is_equal_approx(overscan_scale, value):
			return

		overscan_scale = value
		if is_node_ready():
			_sync_viewports()
			_update_projection_rig()

var _main_viewport: Viewport
var _quad_mesh: QuadMesh

@onready var _board_viewport: SubViewport = $BoardViewport
@onready var _stage_viewport: SubViewport = $StageViewport
@onready var _board_mesh: MeshInstance3D = $StageViewport/BoardMesh
@onready var _camera_3d: Camera3D = $StageViewport/Camera3D
@onready var _output_layer: CanvasLayer = $OutputLayer
@onready var _output_rect: TextureRect = $OutputLayer/OutputRect


func _ready() -> void:
	_main_viewport = get_viewport()
	_output_layer.layer = output_layer

	_bind_board_viewport()
	_bind_stage_resources()
	_sync_viewports()
	_update_projection_rig()
	_sync_board_transform()
	_apply_enabled_state()


func _process(_delta: float) -> void:
	if not enabled:
		return

	if _sync_viewports():
		_update_projection_rig()
	_sync_board_transform()


## 2D ワールド座標を、斜め投影後の仮想画面座標へ変換する。
func project_world_to_screen(world_position: Vector2) -> Vector2:
	if _main_viewport == null:
		return world_position
	if not enabled:
		return _main_viewport.canvas_transform * world_position

	_sync_board_transform()
	var board_size := Vector2(_board_viewport.size)
	if board_size.x <= 0.0 or board_size.y <= 0.0:
		return world_position

	var board_pixel := _board_viewport.canvas_transform * world_position
	var uv := board_pixel / board_size
	var local_point := Vector3(
		(uv.x - 0.5) * _quad_mesh.size.x,
		(0.5 - uv.y) * _quad_mesh.size.y,
		0.0,
	)
	var world_3d := _board_mesh.to_global(local_point)
	var stage_size := Vector2(_stage_viewport.size)
	if stage_size.x <= 0.0 or stage_size.y <= 0.0:
		return world_position

	var stage_pixel := _camera_3d.unproject_position(world_3d)
	var stage_uv := stage_pixel / stage_size
	return stage_uv * _main_viewport.get_visible_rect().size


## 斜め投影後の仮想画面座標を、盤面平面上の 2D ワールド座標へ逆変換する。
## レイが盤面平面と交わらない場合は Vector2.INF を返す。
func unproject_screen_to_world(screen_position: Vector2) -> Vector2:
	if _main_viewport == null:
		return screen_position
	if not enabled:
		return _main_viewport.canvas_transform.affine_inverse() * screen_position

	_sync_board_transform()
	var visible_size := _main_viewport.get_visible_rect().size
	var stage_size := Vector2(_stage_viewport.size)
	var board_size := Vector2(_board_viewport.size)
	if (
		visible_size.x <= 0.0
		or visible_size.y <= 0.0
		or stage_size.x <= 0.0
		or stage_size.y <= 0.0
		or board_size.x <= 0.0
		or board_size.y <= 0.0
		or _quad_mesh.size.x <= 0.0
		or _quad_mesh.size.y <= 0.0
	):
		return Vector2.INF

	var stage_uv := screen_position / visible_size
	var stage_pixel := stage_uv * stage_size
	var ray_origin := _camera_3d.project_ray_origin(stage_pixel)
	var ray_normal := _camera_3d.project_ray_normal(stage_pixel)

	var plane_normal := _board_mesh.global_basis.z
	var denominator := ray_normal.dot(plane_normal)
	if is_zero_approx(denominator):
		return Vector2.INF

	var distance := (_board_mesh.global_position - ray_origin).dot(plane_normal) / denominator
	if distance < 0.0:
		return Vector2.INF

	var world_3d := ray_origin + ray_normal * distance
	var local_point := _board_mesh.to_local(world_3d)
	var uv := Vector2(
		local_point.x / _quad_mesh.size.x + 0.5,
		0.5 - local_point.y / _quad_mesh.size.y,
	)
	var board_pixel := uv * board_size
	return _board_viewport.canvas_transform.affine_inverse() * board_pixel


func _bind_board_viewport() -> void:
	_board_viewport.world_2d = _main_viewport.world_2d
	_board_viewport.canvas_cull_mask = _main_viewport.canvas_cull_mask
	_board_viewport.canvas_item_default_texture_filter = (
		_main_viewport.canvas_item_default_texture_filter
	)
	_board_viewport.canvas_item_default_texture_repeat = (
		_main_viewport.canvas_item_default_texture_repeat
	)


func _bind_stage_resources() -> void:
	_quad_mesh = _board_mesh.mesh as QuadMesh
	assert(_quad_mesh != null, "BoardMesh must use a QuadMesh.")

	var board_material := _board_mesh.material_override as StandardMaterial3D
	assert(board_material != null, "BoardMesh must have a StandardMaterial3D override.")

	board_material.albedo_texture = _board_viewport.get_texture()
	_output_rect.texture = _stage_viewport.get_texture()


func _apply_enabled_state() -> void:
	var update_mode := SubViewport.UPDATE_ALWAYS if enabled else SubViewport.UPDATE_DISABLED
	_board_viewport.render_target_update_mode = update_mode
	_stage_viewport.render_target_update_mode = update_mode
	_output_layer.visible = enabled


func _sync_viewports() -> bool:
	var output_size := _output_size()
	if output_size.x <= 0 or output_size.y <= 0:
		return false

	var board_size := Vector2i((Vector2(output_size) * overscan_scale).round())
	board_size = Vector2i(maxi(board_size.x, 1), maxi(board_size.y, 1))

	var resized := false
	if _stage_viewport.size != output_size:
		_stage_viewport.size = output_size
		resized = true
	if _board_viewport.size != board_size:
		_board_viewport.size = board_size
		resized = true

	return resized


func _sync_board_transform() -> void:
	var output_size := Vector2(_output_size())
	var center_margin := (Vector2(_board_viewport.size) - output_size) * 0.5
	_board_viewport.canvas_transform = (
		Transform2D(0.0, center_margin)
		* _main_viewport.get_stretch_transform()
		* _main_viewport.canvas_transform
	)
	_board_viewport.snap_2d_transforms_to_pixel = _main_viewport.snap_2d_transforms_to_pixel
	_board_viewport.snap_2d_vertices_to_pixel = _main_viewport.snap_2d_vertices_to_pixel


func _update_projection_rig() -> void:
	var visible_size := _main_viewport.get_visible_rect().size
	var aspect := visible_size.x / maxf(visible_size.y, 1.0)
	_quad_mesh.size = Vector2(2.0 * aspect * overscan_scale, 2.0 * overscan_scale)

	var tilt_rad := deg_to_rad(tilt_angle_deg)
	_board_mesh.rotation = Vector3(-tilt_rad, 0.0, 0.0)

	var half_fov := deg_to_rad(fov_deg * 0.5)
	var focal := 1.0 / maxf(tan(half_fov), 0.001)
	var sin_t := sin(tilt_rad)
	var cos_t := cos(tilt_rad)
	var dist := maxf(focal, sin_t * overscan_scale + 0.1)

	# 傾けた盤面の上下端が画面中央に対して上下対称に収まるカメラ高さ。
	var center_y := -(sin_t * cos_t) / dist
	_camera_3d.fov = fov_deg
	_camera_3d.position = Vector3(0.0, center_y, dist)
	_camera_3d.rotation = Vector3.ZERO


func _output_size() -> Vector2i:
	var scale_factor := _main_viewport.get_stretch_transform().get_scale()
	return Vector2i((_main_viewport.get_visible_rect().size * scale_factor).round())
