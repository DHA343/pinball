@tool
extends PanelContainer
## Boundary の選択中頂点・辺の属性を編集する 2D ビューポート右上フローティングパネル。

signal corner_radius_committed(vertex_index: int, radius: float)
signal remove_vertex_requested(vertex_index: int)
signal edge_bulge_committed(edge_index: int, bulge: float)
signal edge_open_committed(edge_index: int, is_open: bool)
signal edge_surface_committed(edge_index: int, surface: PlayfieldSurface)

var _boundary: Boundary
var _selected_vertex: int = -1
var _selected_edge: int = -1
var _updating_ui: bool = false

var _root_vbox: VBoxContainer
var _vertex_box: VBoxContainer
var _vertex_title: Label
var _corner_radius_spin: SpinBox
var _remove_vertex_button: Button

var _edge_box: VBoxContainer
var _edge_title: Label
var _open_check: CheckBox
var _bulge_spin: SpinBox
var _straighten_button: Button
var _surface_picker: EditorResourcePicker


func _init() -> void:
	var scale := EditorInterface.get_editor_scale()
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	custom_minimum_size = Vector2(240.0 * scale, 0.0)
	_apply_floating_style(scale)

	var margin := MarginContainer.new()
	var pad := roundi(8.0 * scale)
	margin.add_theme_constant_override("margin_left", pad)
	margin.add_theme_constant_override("margin_right", pad)
	margin.add_theme_constant_override("margin_top", pad)
	margin.add_theme_constant_override("margin_bottom", pad)
	add_child(margin)

	_root_vbox = VBoxContainer.new()
	_root_vbox.add_theme_constant_override("separation", roundi(6.0 * scale))
	margin.add_child(_root_vbox)

	_build_vertex_controls(scale)
	_build_edge_controls(scale)


## 表示対象の Boundary と選択部位を同期して UI を更新する。
func sync_state(boundary: Boundary, vertex_index: int, edge_index: int) -> void:
	_boundary = boundary
	_selected_vertex = vertex_index
	_selected_edge = edge_index

	if _boundary == null:
		visible = false
		return

	var count := _boundary.vertices.size()
	var valid_vertex := _selected_vertex >= 0 and _selected_vertex < count
	var valid_edge := not valid_vertex and _selected_edge >= 0 and _selected_edge < count
	if not valid_vertex and not valid_edge:
		visible = false
		return

	visible = true
	_updating_ui = true
	_vertex_box.visible = valid_vertex
	_edge_box.visible = valid_edge

	if valid_vertex:
		var vertex := _boundary.vertices[_selected_vertex]
		_vertex_title.text = "Vertex %d" % _selected_vertex
		var can_round := _boundary.can_round_vertex(_selected_vertex)
		_corner_radius_spin.editable = can_round
		_corner_radius_spin.value = vertex.corner_radius if vertex != null else 0.0
		_corner_radius_spin.tooltip_text = (
			"Corner rounding radius."
			if can_round
			else "Requires two adjacent straight wall edges sharing the same effective surface."
		)
		_remove_vertex_button.disabled = count <= 3
	elif valid_edge:
		var vertex := _boundary.vertices[_selected_edge]
		var is_open := vertex.open if vertex != null else false
		var bulge_val := vertex.bulge if vertex != null else 0.0
		_edge_title.text = "Edge %d" % _selected_edge
		_open_check.button_pressed = is_open
		_bulge_spin.editable = not is_open
		_bulge_spin.value = bulge_val
		_straighten_button.disabled = is_open or is_zero_approx(bulge_val)
		_surface_picker.editable = not is_open
		_surface_picker.edited_resource = vertex.surface if vertex != null else null

	_updating_ui = false


func _on_corner_radius_changed(value: float) -> void:
	if _updating_ui or _boundary == null or _selected_vertex < 0:
		return
	corner_radius_committed.emit(_selected_vertex, value)


func _on_remove_vertex_pressed() -> void:
	if _updating_ui or _boundary == null or _selected_vertex < 0:
		return
	remove_vertex_requested.emit(_selected_vertex)


func _on_bulge_changed(value: float) -> void:
	if _updating_ui or _boundary == null or _selected_edge < 0:
		return
	edge_bulge_committed.emit(_selected_edge, value)


func _on_straighten_pressed() -> void:
	if _updating_ui or _boundary == null or _selected_edge < 0:
		return
	edge_bulge_committed.emit(_selected_edge, 0.0)


func _on_open_toggled(toggled_on: bool) -> void:
	if _updating_ui or _boundary == null or _selected_edge < 0:
		return
	edge_open_committed.emit(_selected_edge, toggled_on)


func _on_surface_changed(resource: Resource) -> void:
	if _updating_ui or _boundary == null or _selected_edge < 0:
		return
	edge_surface_committed.emit(_selected_edge, resource as PlayfieldSurface)


func _apply_floating_style(scale: float) -> void:
	var style := StyleBoxFlat.new()
	var base := EditorInterface.get_base_control()
	var bg := (
		base.get_theme_color(&"dark_color_2", &"Editor")
		if base != null
		else Color(0.13, 0.15, 0.19, 1.0)
	)
	var border := (
		base.get_theme_color(&"accent_color", &"Editor")
		if base != null
		else Color(0.44, 0.73, 0.98, 1.0)
	)
	style.bg_color = Color(bg.r, bg.g, bg.b, 0.92)
	style.border_color = Color(border.r, border.g, border.b, 0.45)
	var bw := maxi(1, roundi(1.0 * scale))
	style.border_width_left = bw
	style.border_width_right = bw
	style.border_width_top = bw
	style.border_width_bottom = bw
	var cr := roundi(4.0 * scale)
	style.corner_radius_top_left = cr
	style.corner_radius_top_right = cr
	style.corner_radius_bottom_left = cr
	style.corner_radius_bottom_right = cr
	add_theme_stylebox_override("panel", style)


func _build_vertex_controls(scale: float) -> void:
	_vertex_box = VBoxContainer.new()
	_vertex_box.add_theme_constant_override("separation", roundi(6.0 * scale))

	_vertex_title = Label.new()
	_vertex_box.add_child(_vertex_title)
	_vertex_box.add_child(HSeparator.new())

	var radius_row := HBoxContainer.new()
	radius_row.add_theme_constant_override("separation", roundi(8.0 * scale))
	var radius_label := Label.new()
	radius_label.text = "Corner Radius"
	radius_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	radius_row.add_child(radius_label)

	_corner_radius_spin = SpinBox.new()
	_corner_radius_spin.min_value = 0.0
	_corner_radius_spin.max_value = 512.0
	_corner_radius_spin.step = 0.5
	_corner_radius_spin.suffix = "px"
	_corner_radius_spin.custom_minimum_size.x = 110.0 * scale
	_corner_radius_spin.value_changed.connect(_on_corner_radius_changed)
	radius_row.add_child(_corner_radius_spin)
	_vertex_box.add_child(radius_row)

	_remove_vertex_button = Button.new()
	_remove_vertex_button.text = "Remove Vertex"
	_remove_vertex_button.pressed.connect(_on_remove_vertex_pressed)
	_vertex_box.add_child(_remove_vertex_button)

	_root_vbox.add_child(_vertex_box)


func _build_edge_controls(scale: float) -> void:
	_edge_box = VBoxContainer.new()
	_edge_box.add_theme_constant_override("separation", roundi(6.0 * scale))

	_edge_title = Label.new()
	_edge_box.add_child(_edge_title)
	_edge_box.add_child(HSeparator.new())

	_open_check = CheckBox.new()
	_open_check.text = "Open"
	_open_check.toggled.connect(_on_open_toggled)
	_edge_box.add_child(_open_check)

	var bulge_row := HBoxContainer.new()
	bulge_row.add_theme_constant_override("separation", roundi(6.0 * scale))
	var bulge_label := Label.new()
	bulge_label.text = "Bulge"
	bulge_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bulge_row.add_child(bulge_label)

	_bulge_spin = SpinBox.new()
	_bulge_spin.min_value = -1.0
	_bulge_spin.max_value = 1.0
	_bulge_spin.step = 0.005
	_bulge_spin.custom_minimum_size.x = 96.0 * scale
	_bulge_spin.value_changed.connect(_on_bulge_changed)
	bulge_row.add_child(_bulge_spin)

	_straighten_button = Button.new()
	_straighten_button.text = "0"
	_straighten_button.tooltip_text = "Reset bulge to 0 (straight edge)."
	_straighten_button.pressed.connect(_on_straighten_pressed)
	bulge_row.add_child(_straighten_button)
	_edge_box.add_child(bulge_row)

	var surface_row := HBoxContainer.new()
	surface_row.add_theme_constant_override("separation", roundi(8.0 * scale))
	var surface_label := Label.new()
	surface_label.text = "Surface"
	surface_row.add_child(surface_label)

	_surface_picker = EditorResourcePicker.new()
	_surface_picker.base_type = "PlayfieldSurface"
	_surface_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_surface_picker.custom_minimum_size.x = 140.0 * scale
	_surface_picker.resource_changed.connect(_on_surface_changed)
	surface_row.add_child(_surface_picker)
	_edge_box.add_child(surface_row)

	_root_vbox.add_child(_edge_box)
