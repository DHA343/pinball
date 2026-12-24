@tool
extends PanelContainer
## Boundary 選択中に CONTAINER_CANVAS_EDITOR_BOTTOM へ表示する1行固定の専用編集バー。

signal corner_radius_committed(vertex_index: int, radius: float)
signal remove_vertex_requested(vertex_index: int)
signal edge_bulge_committed(edge_index: int, bulge: float)
signal edge_open_committed(edge_index: int, is_open: bool)
signal edge_surface_committed(edge_index: int, surface: PlayfieldSurface)

const ROW_HEIGHT: float = 34.0

var _boundary: Boundary
var _selected_vertex: int = -1
var _selected_edge: int = -1
var _updating_ui: bool = false

var _row: HBoxContainer
var _info_box: HBoxContainer
var _info_label: Label

var _vertex_box: HBoxContainer
var _vertex_title: Label
var _corner_radius_spin: SpinBox
var _remove_vertex_button: Button

var _edge_box: HBoxContainer
var _edge_title: Label
var _bulge_spin: SpinBox
var _straighten_button: Button
var _open_check: CheckBox
var _surface_picker: EditorResourcePicker


func _init() -> void:
	var scale := EditorInterface.get_editor_scale()
	custom_minimum_size = Vector2(0.0, ROW_HEIGHT * scale)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", roundi(8.0 * scale))
	margin.add_theme_constant_override("margin_right", roundi(8.0 * scale))
	margin.add_theme_constant_override("margin_top", roundi(2.0 * scale))
	margin.add_theme_constant_override("margin_bottom", roundi(2.0 * scale))
	add_child(margin)

	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", roundi(10.0 * scale))
	_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	margin.add_child(_row)

	_build_info_controls()
	_build_vertex_controls(scale)
	_build_edge_controls(scale)


## 表示対象の Boundary と選択中の頂点・辺インデックスを同期して UI を更新する。
func sync_state(boundary: Boundary, vertex_index: int, edge_index: int) -> void:
	_boundary = boundary
	_selected_vertex = vertex_index
	_selected_edge = edge_index

	if _boundary == null:
		visible = false
		return

	visible = true
	_updating_ui = true

	var count := _boundary.vertices.size()
	var valid_vertex := _selected_vertex >= 0 and _selected_vertex < count
	var valid_edge := not valid_vertex and _selected_edge >= 0 and _selected_edge < count

	_info_box.visible = not valid_vertex and not valid_edge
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
	else:
		if count < 3:
			_info_label.text = (
				"Boundary (%d/3 vertices): Left-click in 2D viewport to append vertices." % count
			)
		else:
			_info_label.text = (
				"Boundary: Click a vertex or edge to edit. "
				+ "Double-click an edge to insert a vertex."
			)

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


func _build_info_controls() -> void:
	_info_box = HBoxContainer.new()
	_info_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_info_label = Label.new()
	_info_box.add_child(_info_label)
	_row.add_child(_info_box)


func _build_vertex_controls(scale: float) -> void:
	_vertex_box = HBoxContainer.new()
	_vertex_box.add_theme_constant_override("separation", roundi(8.0 * scale))
	_vertex_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	_vertex_title = Label.new()
	_vertex_box.add_child(_vertex_title)
	_vertex_box.add_child(VSeparator.new())

	var radius_label := Label.new()
	radius_label.text = "Corner Radius"
	_vertex_box.add_child(radius_label)

	_corner_radius_spin = SpinBox.new()
	_corner_radius_spin.min_value = 0.0
	_corner_radius_spin.max_value = 512.0
	_corner_radius_spin.step = 0.5
	_corner_radius_spin.suffix = "px"
	_corner_radius_spin.custom_minimum_size.x = 110.0 * scale
	_corner_radius_spin.value_changed.connect(_on_corner_radius_changed)
	_vertex_box.add_child(_corner_radius_spin)

	_remove_vertex_button = Button.new()
	_remove_vertex_button.text = "Remove Vertex"
	_remove_vertex_button.pressed.connect(_on_remove_vertex_pressed)
	_vertex_box.add_child(_remove_vertex_button)

	_row.add_child(_vertex_box)


func _build_edge_controls(scale: float) -> void:
	_edge_box = HBoxContainer.new()
	_edge_box.add_theme_constant_override("separation", roundi(8.0 * scale))
	_edge_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	_edge_title = Label.new()
	_edge_box.add_child(_edge_title)
	_edge_box.add_child(VSeparator.new())

	var bulge_label := Label.new()
	bulge_label.text = "Bulge"
	_edge_box.add_child(bulge_label)

	_bulge_spin = SpinBox.new()
	_bulge_spin.min_value = -1.0
	_bulge_spin.max_value = 1.0
	_bulge_spin.step = 0.005
	_bulge_spin.custom_minimum_size.x = 100.0 * scale
	_bulge_spin.value_changed.connect(_on_bulge_changed)
	_edge_box.add_child(_bulge_spin)

	_straighten_button = Button.new()
	_straighten_button.text = "0"
	_straighten_button.tooltip_text = "Reset bulge to 0 (straight edge)."
	_straighten_button.pressed.connect(_on_straighten_pressed)
	_edge_box.add_child(_straighten_button)

	_edge_box.add_child(VSeparator.new())

	_open_check = CheckBox.new()
	_open_check.text = "Open"
	_open_check.toggled.connect(_on_open_toggled)
	_edge_box.add_child(_open_check)

	_edge_box.add_child(VSeparator.new())

	var surface_label := Label.new()
	surface_label.text = "Surface"
	_edge_box.add_child(surface_label)

	_surface_picker = EditorResourcePicker.new()
	_surface_picker.base_type = "PlayfieldSurface"
	_surface_picker.custom_minimum_size.x = 180.0 * scale
	_surface_picker.resource_changed.connect(_on_surface_changed)
	_edge_box.add_child(_surface_picker)

	_row.add_child(_edge_box)
