@tool
class_name CRTPhosphorBloom
extends Node

const REFERENCE_HEIGHT: float = 1080.0

var _context: PassSourceContext
var _main_viewport: Viewport
var _layer_index: int
var _bloom_material: ShaderMaterial
var _core_viewport: SubViewport
var _viewports: Array[SubViewport] = []
var _source_material: ShaderMaterial
var _near_materials: Array[ShaderMaterial] = []
var _far_materials: Array[ShaderMaterial] = []
var _near_width: float = 0.0
var _far_width: float = 0.0
var _tracked_scene_root: Node
var _tracked_layers: Array[CanvasLayer] = []
var _attached_canvases: Dictionary[RID, CanvasLayer] = {}
var _replayed_passes: Dictionary[PassSourceContext.Pass, ColorRect] = {}
var _replayed_copies: Dictionary[PassSourceContext.Pass, BackBufferCopy] = {}


func _ready() -> void:
	set_process(false)
	_core_viewport = _create_viewport("Emission")
	_core_viewport.world_2d = _main_viewport.world_2d
	_replay_core()

	var source := _create_filter("Source", _core_viewport.get_texture(), 0)
	_source_material = source.material
	var near_horizontal := _create_filter("NearHorizontal", source.viewport.get_texture(), 1)
	var near_vertical := _create_filter("NearVertical", near_horizontal.viewport.get_texture(), 2)
	_near_materials = [near_horizontal.material, near_vertical.material]
	var far_horizontal := _create_filter("FarHorizontal", source.viewport.get_texture(), 1)
	var far_vertical := _create_filter("FarVertical", far_horizontal.viewport.get_texture(), 2)
	_far_materials = [far_horizontal.material, far_vertical.material]

	_bloom_material.set_shader_parameter(&"source_texture", source.viewport.get_texture())
	_bloom_material.set_shader_parameter(&"near_texture", near_vertical.viewport.get_texture())
	_bloom_material.set_shader_parameter(&"far_texture", far_vertical.viewport.get_texture())

	var tree := get_tree()
	tree.node_added.connect(_on_tree_node_added)
	tree.node_removed.connect(_on_tree_node_removed)


func _process(_delta: float) -> void:
	_sync_viewports()


func _exit_tree() -> void:
	var tree := get_tree()
	tree.node_added.disconnect(_on_tree_node_added)
	tree.node_removed.disconnect(_on_tree_node_removed)
	_detach_all_canvases()
	_tracked_layers.clear()
	_tracked_scene_root = null


func initialize(context: PassSourceContext, bloom_material: ShaderMaterial) -> void:
	_context = context
	_main_viewport = context.main_viewport
	_layer_index = context.layer_index
	_bloom_material = bloom_material


func set_parameters(hdr_limit: float, near_width: float, far_width: float) -> void:
	_near_width = near_width
	_far_width = far_width
	_source_material.set_shader_parameter(&"bloom_hdr_limit", hdr_limit)
	_update_blur_widths()


func sync_state() -> void:
	var is_enabled := _context.is_enabled()
	set_process(is_enabled)
	var update_mode := SubViewport.UPDATE_ALWAYS if is_enabled else SubViewport.UPDATE_DISABLED
	for viewport: SubViewport in _viewports:
		viewport.render_target_update_mode = update_mode

	for preceding: PassSourceContext.Pass in _replayed_passes:
		var pass_enabled := preceding.is_enabled()
		_replayed_passes[preceding].visible = pass_enabled
		_replayed_copies[preceding].visible = pass_enabled

	if is_enabled:
		_sync_viewports()


func _on_tree_node_added(node: Node) -> void:
	if node is not CanvasLayer:
		return
	if _tracked_scene_root == null:
		return
	if node != _tracked_scene_root and not _tracked_scene_root.is_ancestor_of(node):
		return

	var layer := node as CanvasLayer
	if not _tracked_layers.has(layer):
		_tracked_layers.append(layer)


func _on_tree_node_removed(node: Node) -> void:
	if node is not CanvasLayer:
		return

	var layer := node as CanvasLayer
	_tracked_layers.erase(layer)
	var canvas := layer.get_canvas()
	if _attached_canvases.has(canvas):
		RenderingServer.viewport_remove_canvas(_core_viewport.get_viewport_rid(), canvas)
		_attached_canvases.erase(canvas)


func _create_viewport(viewport_name: String) -> SubViewport:
	var initial_size := _output_size()
	var viewport := SubViewport.new()
	viewport.name = viewport_name
	viewport.size = Vector2i(maxi(initial_size.x, 1), maxi(initial_size.y, 1))
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.use_hdr_2d = true
	viewport.disable_3d = true
	viewport.transparent_bg = _main_viewport.transparent_bg
	viewport.canvas_cull_mask = _main_viewport.canvas_cull_mask
	viewport.canvas_item_default_texture_filter = _main_viewport.canvas_item_default_texture_filter
	viewport.canvas_item_default_texture_repeat = _main_viewport.canvas_item_default_texture_repeat
	add_child(viewport)
	_viewports.append(viewport)
	return viewport


func _replay_core() -> void:
	var layer := CanvasLayer.new()
	layer.name = "Core"
	layer.layer = _layer_index
	_core_viewport.add_child(layer)

	# 同じレイヤー上の先行エフェクトを含め、この Core までのパスだけを再実行する。
	# 同じフレーム内の出力だけに依存させ、前フレームの Bloom が自身の入力に戻るのを防ぐ。
	for preceding: PassSourceContext.Pass in _context.preceding_passes:
		var copy := BackBufferCopy.new()
		copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
		copy.visible = preceding.is_enabled()
		layer.add_child(copy)
		_replayed_copies[preceding] = copy

		var rect := ColorRect.new()
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.material = preceding.material
		rect.visible = preceding.is_enabled()
		layer.add_child(rect)
		rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_replayed_passes[preceding] = rect


func _create_filter(
	filter_name: String,
	input_texture: Texture2D,
	stage: int,
) -> FilterPass:
	var viewport := _create_viewport(filter_name)
	var material := ShaderMaterial.new()
	material.shader = _bloom_material.shader
	material.set_shader_parameter(&"source_texture", input_texture)
	material.set_shader_parameter(&"pass_stage", stage)
	material.set_shader_parameter(&"gaussian_axis", Vector2.DOWN if stage == 2 else Vector2.RIGHT)

	var rect := ColorRect.new()
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.material = material
	viewport.add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return FilterPass.new(viewport, material)


func _update_blur_widths() -> void:
	var scale_factor := float(_core_viewport.size.y) / REFERENCE_HEIGHT
	var near_fwhm := _near_width * scale_factor
	var far_fwhm := _far_width * scale_factor
	for material in _near_materials:
		material.set_shader_parameter(&"gaussian_fwhm", near_fwhm)
	for material in _far_materials:
		material.set_shader_parameter(&"gaussian_fwhm", far_fwhm)


func _sync_viewports() -> void:
	var viewport_size := _output_size()
	if viewport_size.x <= 0 or viewport_size.y <= 0:
		return

	if _core_viewport.size != viewport_size:
		for viewport: SubViewport in _viewports:
			viewport.size = viewport_size
		_update_blur_widths()

	_core_viewport.canvas_transform = _main_viewport.canvas_transform
	_core_viewport.global_canvas_transform = (
		_main_viewport.get_stretch_transform() * _main_viewport.global_canvas_transform
	)
	_core_viewport.snap_2d_transforms_to_pixel = _main_viewport.snap_2d_transforms_to_pixel
	_core_viewport.snap_2d_vertices_to_pixel = _main_viewport.snap_2d_vertices_to_pixel
	_sync_canvas_layers()


func _sync_canvas_layers() -> void:
	var scene_root: Node = (
		get_tree().edited_scene_root if Engine.is_editor_hint() else get_tree().current_scene
	)
	if scene_root != _tracked_scene_root:
		_refresh_tracked_layers(scene_root)
	if _tracked_scene_root == null:
		return

	var core_rid := _core_viewport.get_viewport_rid()
	for layer in _tracked_layers:
		var canvas := layer.get_canvas()
		var should_attach := (
			layer.get_viewport() == _main_viewport
			and layer.layer < _layer_index
			and (layer.custom_viewport == null or layer.custom_viewport == _main_viewport)
		)
		if should_attach:
			if not _attached_canvases.has(canvas):
				RenderingServer.viewport_attach_canvas(core_rid, canvas)
				_attached_canvases[canvas] = layer
			RenderingServer.viewport_set_canvas_stacking(core_rid, canvas, layer.layer, 0)
			# 共有キャンバスは親の World2D を維持する。カメラ追従はその World2D ですでに適用されている。
			RenderingServer.viewport_set_canvas_transform(core_rid, canvas, layer.transform)
		elif _attached_canvases.has(canvas):
			RenderingServer.viewport_remove_canvas(core_rid, canvas)
			_attached_canvases.erase(canvas)


func _refresh_tracked_layers(scene_root: Node) -> void:
	_detach_all_canvases()
	_tracked_layers.clear()
	_tracked_scene_root = scene_root
	if scene_root != null:
		_collect_canvas_layers(scene_root)


func _collect_canvas_layers(node: Node) -> void:
	if node is CanvasLayer:
		_tracked_layers.append(node as CanvasLayer)
	for child in node.get_children(true):
		_collect_canvas_layers(child)


func _detach_all_canvases() -> void:
	var core_rid := _core_viewport.get_viewport_rid()
	for canvas: RID in _attached_canvases:
		RenderingServer.viewport_remove_canvas(core_rid, canvas)
	_attached_canvases.clear()


func _output_size() -> Vector2i:
	var scale_factor := _main_viewport.get_stretch_transform().get_scale()
	return Vector2i((_main_viewport.get_visible_rect().size * scale_factor).round())


class FilterPass:
	var viewport: SubViewport
	var material: ShaderMaterial

	func _init(filter_viewport: SubViewport, filter_material: ShaderMaterial) -> void:
		viewport = filter_viewport
		material = filter_material
