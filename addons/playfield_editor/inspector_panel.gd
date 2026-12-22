@tool
extends VBoxContainer

enum Mode {
	OBJECT,
	INTERNAL,
	TARGET,
	REPAIR,
	BLOCKED,
}

const Editing = preload("res://addons/playfield_editor/editing.gd")
const MirrorSync = preload("res://addons/playfield_editor/mirror_sync.gd")
const WallEdit = preload("res://addons/playfield_editor/wall_edit.gd")
const Placement = preload("res://addons/playfield_editor/placement.gd")
const Selection = preload("res://addons/playfield_editor/selection.gd")
const Mirrors = preload("res://addons/playfield_editor/mirrors.gd")
const Boundary = preload("res://gameplay/playfield/boundary/playfield_boundary.gd")
const Guides = preload("res://addons/playfield_editor/guides.gd")
const Wall = preload("res://gameplay/playfield/walls/wall.gd")
const Flipper = preload("res://gameplay/playfield/flippers/flipper.gd")
const FLIPPER := Boundary.Outline.Kind.FLIPPER
const GROUPS := {
	"Shape":
	{
		&"closed": "Closed",
		&"length": "Length",
		&"root_diameter": "Root Diameter",
		&"tip_diameter": "Tip Diameter",
		&"body_above_edge": "Body Above Edge",
		&"radius": "Radius",
	},
	"Motion":
	{
		&"raise_speed": "Raise Speed",
		&"return_speed": "Return Speed",
		&"travel": "Travel",
		&"direction": "Direction",
		&"input_side": "Input Side"
	},
	"Shot":
	{
		&"shot_mode": "Shot Mode",
		&"root_speed": "Root Speed",
		&"tip_speed": "Tip Speed",
		&"root_offset": "Root Offset",
		&"tip_offset": "Tip Offset",
	},
	"Physics": {&"restitution": "Restitution", &"min_rebound_speed": "Min Rebound Speed"},
	"Appearance": {&"line_color": "Line Color", &"line_width": "Line Width"},
}

var item: Node2D
var _plugin: EditorPlugin
var _editing: Editing
var _mirror_sync: MirrorSync
var _wall_edit: WallEdit
var _placement: Placement
var _selection: Selection
var _mode: Mode
var _rebuild_pending: bool = false

var _vertex: VBoxContainer
var _point_x: SpinBox
var _point_y: SpinBox
var _radius: SpinBox
var _applied: Label
var _segment: VBoxContainer
var _slider: EditorSpinSlider
var _interrupted_slider: EditorSpinSlider
var _sagitta: EditorSpinSlider
var _diagnostics: VBoxContainer
var _validity: Label
var _kind: OptionButton
var _override: CheckBox
var _coefficient: EditorSpinSlider
var _repair: Button
var _detach: Button
var _flipper: VBoxContainer
var _settings: Dictionary
var _reason: Label
var _element: int = -1

var _mirror: VBoxContainer
var _status: Label
var _source: Button
var _values: Dictionary
var _transform: Dictionary


func setup(plugin: EditorPlugin, node: Node2D) -> void:
	item = node
	_plugin = plugin
	_editing = plugin.editing
	_mirror_sync = plugin.mirror_sync
	_wall_edit = plugin.wall_edit
	_placement = plugin.placement
	_selection = plugin.selection
	_editing.preview_finished.connect(_on_preview_finished)
	_mode = _current_mode()
	if _mode in [Mode.REPAIR, Mode.BLOCKED]:
		_status = _value_label()
		_section("Editing Paused").add_child(_status)
		var select_transformed := _button(
			self,
			"Select Transformed Node",
			func():
				var issue: CanvasItem = _mirror_sync.transform_problem(item)
				if issue is Node2D:
					_plugin.select_object(issue)
				elif issue:
					EditorInterface.edit_node(issue)
		)
		select_transformed.visible = _mode == Mode.BLOCKED
		if item is Boundary and _mode == Mode.REPAIR:
			_button(self, "Reset Transform", func(): _editing.reset_boundary_transform(item))
		refresh()
		return
	if item is Boundary:
		_diagnostics = _section("Boundary")
		_validity = _value_label()
		_diagnostics.add_child(_validity)
		_detach = _button(
			_diagnostics, "Unlink and Keep Boundary", func(): _mirror_sync.unlink(item)
		)
		_repair = _button(_diagnostics, "Redraw Boundary", func(): _placement.redraw_boundary(item))
		_repair.tooltip_text = "始点で閉じると、外周・区間設定・内部ミラーを新しい輪郭に置き換える"
	if item is Wall and _mode != Mode.TARGET:
		_build_elements(item)
	_build_mirror()
	refresh()


func property_group(group: String) -> VBoxContainer:
	if item is Boundary:
		return null
	if group == "Transform" and (_mode == Mode.TARGET or _mode == Mode.INTERNAL):
		return _transform_group()
	if _mode == Mode.INTERNAL and group == "Shape":
		var section := VBoxContainer.new()
		_values[&"closed"] = _row(section, "Closed", _value_label())
		return section
	if _mode != Mode.TARGET or not GROUPS.has(group):
		return null
	var section := VBoxContainer.new()
	for key: StringName in GROUPS[group]:
		if item.get(key) != null:
			_values[key] = _row(section, GROUPS[group][key], _value_label())
	return section


func refresh() -> void:
	if not is_instance_valid(item):
		return
	if _mode != _current_mode():
		if not _rebuild_pending:
			_rebuild_pending = true
			item.notify_property_list_changed.call_deferred()
		return

	if _mode == Mode.REPAIR:
		if item is Boundary:
			_status.text = "外周の座標系は盤面に固定。初期化で復旧できる。"
			return
		_status.text = "このノードの Scale を (1, 1)、Skew を 0° に戻すと編集を再開できる。"
		return
	if _mode == Mode.BLOCKED:
		var issue: CanvasItem = _mirror_sync.transform_problem(item)
		var role := "親" if issue.is_ancestor_of(item) else "ミラー相手またはその親"
		_status.text = "%sの変形を修正する\n%s" % [role, issue.get_path()]
		return
	if item is Boundary:
		_diagnostics.visible = not item.problem.is_empty()
		_validity.text = item.problem
		_repair.visible = not item.problem.is_empty() and item == _plugin.field.get_boundary()
		_detach.visible = (
			_repair.visible
			and not item.mirror_readable()
			and item.contour
			and item.contour.error.is_empty()
		)
	var from: Node2D = _mirror_sync.source_for(item)
	var peer: Node2D = _mirror_sync.target_for(item)
	_mirror.visible = _mirror_sync.has_relation(item)
	_source.visible = from != null or peer != null
	_source.text = "Select Source" if from else "Select Target"
	if _mirror_sync.has_invalid_pair(item):
		_status.text = "ミラーの参照が不正。Unlink Mirror で解除できる"
	elif from:
		_status.text = "Target · Source %s" % from.name
	elif peer:
		_status.text = "Source · Target %s" % peer.name
	elif _mode == Mode.INTERNAL:
		_status.text = "Internal Mirror"

	if item is Wall and _mode != Mode.TARGET:
		_refresh_elements(item)
	for key: StringName in _values:
		_values[key].text = _property_text(key, item.get(key))
	_update_transform()


func _current_mode() -> Mode:
	var issue: CanvasItem = _mirror_sync.transform_problem(item)
	if issue:
		return Mode.REPAIR if issue == item else Mode.BLOCKED
	if _mirror_sync.source_for(item):
		return Mode.TARGET
	if not _mirror_sync.half_for(item).is_empty():
		return Mode.INTERNAL
	return Mode.OBJECT


func _build_mirror() -> void:
	_mirror = _section("Mirror")
	_status = _value_label()
	_mirror.add_child(_status)
	var actions := HBoxContainer.new()
	_mirror.add_child(actions)
	_source = _button(
		actions,
		"Select Source",
		func():
			var source: Node2D = _mirror_sync.source_for(item)
			if not source:
				source = _mirror_sync.target_for(item)
			if source:
				_plugin.select_object(source)
	)
	_button(actions, "Unlink Mirror", func(): _mirror_sync.unlink(item))


func _build_elements(wall: Wall) -> void:
	_vertex = _section("Vertex")
	_point_x = _number(
		_vertex,
		"X",
		"px",
		func(value: float):
			_wall_edit.set_vertex_component(wall, value, 0)
			if _selection.selected == wall and _selection.vertex >= 0:
				_restore(_point_x, _wall_edit.point_in_field(wall).x)
	)
	_point_y = _number(
		_vertex,
		"Y",
		"px",
		func(value: float):
			_wall_edit.set_vertex_component(wall, value, 1)
			if _selection.selected == wall and _selection.vertex >= 0:
				_restore(_point_y, _wall_edit.point_in_field(wall).y)
	)
	_radius = _number(
		_vertex, "Corner Radius", "px", func(value: float): _wall_edit.set_radius(wall, value)
	)
	_radius.min_value = 0
	_radius.allow_lesser = false
	_applied = _value_label()
	_vertex.add_child(_applied)
	_segment = _section("Segment")
	_sagitta = _make_slider(
		_segment,
		"Sagitta",
		"-1,1,0.1,suffix:px",
		func(value: float):
			_wall_edit.set_sagitta(wall, value)
			if _selection.selected == wall and _selection.edge >= 0:
				_restore(
					_sagitta, wall.outline.bulges[_selection.edge] * _wall_edit.sagitta_limit(wall)
				)
	)
	if wall is Boundary:
		_kind = OptionButton.new()
		for label in Guides.KINDS:
			_kind.add_item(label)
		_kind.item_selected.connect(
			func(index: int):
				if _selection.selected == wall:
					_wall_edit.set_section(index)
		)
		_row(_segment, "Type", _kind)
		_override = CheckBox.new()
		_override.text = "Override Restitution"
		_override.toggled.connect(
			func(enabled: bool):
				if _selection.selected == wall:
					_wall_edit.set_section(0, wall.restitution if enabled else null, true)
		)
		_segment.add_child(_override)
		_coefficient = _make_slider(
			_segment,
			"Restitution",
			"0,1,0.01",
			func(value: float):
				if _selection.selected == wall:
					_wall_edit.set_section(0, value, true)
		)
		_reason = _value_label()
		_segment.add_child(_reason)
		_build_flipper()


func _build_flipper() -> void:
	_flipper = VBoxContainer.new()
	_segment.add_child(_flipper)
	var choices := {
		"root_at_end": ["Root", "Start", "End"],
		"direction": ["Direction", "Counterclockwise", "Clockwise"],
		"input_side": ["Input Side", "Left", "Right"],
		"shot_mode": ["Shot Mode", "Physics", "Custom Speed and Angle"],
	}
	for key: String in choices:
		var menu := OptionButton.new()
		menu.add_item(choices[key][1])
		menu.add_item(choices[key][2])
		menu.item_selected.connect(
			func(index: int):
				var value: Variant = index
				if key == "root_at_end":
					value = bool(index)
				elif key == "direction":
					value = index * 2 - 1
				_change_setting(value, key)
		)
		_settings[key] = _row(_flipper, choices[key][0], menu)
	# 単独の Flipper と同じ順序・範囲・刻み幅・単位で表示する。
	var script: Script = Flipper
	for property: Dictionary in script.get_script_property_list():
		var key: String = property.name
		if Flipper.LIMITS.has(key):
			_settings[key] = _make_slider(
				_flipper, key.capitalize(), property.hint_string, _change_setting.bind(key)
			)


func _on_preview_finished() -> void:
	if _slider:
		_interrupted_slider = _slider
		_slider = null


func _on_slider_grabbed(slider: EditorSpinSlider, wall: Wall) -> void:
	var items: Array[Node2D] = [wall]
	if (
		wall != _selection.selected
		or not _plugin.can_edit_canvas(wall)
		or not _editing.begin_preview(items)
	):
		_interrupted_slider = slider
		return
	_interrupted_slider = null
	_slider = slider


func _on_slider_finished(slider: EditorSpinSlider, commit: bool) -> void:
	if slider == _interrupted_slider:
		_interrupted_slider = null
		_plugin.refresh()
		return
	if _slider != slider:
		return
	_slider = null
	_editing.finish_preview(commit)


func _on_slider_changed(value: float, slider: EditorSpinSlider, edit: Callable) -> void:
	# 履歴操作などで中断したドラッグは、ボタンを離すまで通常入力に戻さない。
	if slider != _interrupted_slider and (not _slider or slider == _slider):
		edit.call(value)


func _make_slider(
	section: VBoxContainer, label: String, hint: String, edit: Callable
) -> EditorSpinSlider:
	var parts := hint.split(",")
	var slider := EditorSpinSlider.new()
	slider.min_value = float(parts[0])
	slider.max_value = float(parts[1])
	slider.step = float(parts[2])
	for option in parts:
		if option == "or_greater":
			slider.allow_greater = true
		elif option.begins_with("suffix:"):
			slider.suffix = option.trim_prefix("suffix:")
	slider.grabbed.connect(_on_slider_grabbed.bind(slider, item))
	slider.ungrabbed.connect(_on_slider_finished.bind(slider, true))
	slider.tree_exiting.connect(_on_slider_finished.bind(slider, false))
	slider.value_changed.connect(_on_slider_changed.bind(slider, edit))
	_row(section, label, slider)
	return slider


func _change_setting(value: Variant, key: String) -> void:
	if (
		_selection.selected == item
		and _selection.edge >= 0
		and item.outline.kind(_selection.edge) == FLIPPER
	):
		_wall_edit.set_section(FLIPPER, null, false, {key: value})


func _refresh_elements(wall: Wall) -> void:
	var active: bool = _selection.selected == item and _plugin.can_edit_canvas(item)
	var vertex: int = _selection.vertex if active else -1
	var edge: int = _selection.edge if active else -1
	_vertex.visible = vertex >= 0
	_segment.visible = edge >= 0
	var element := vertex + 1 if vertex >= 0 else (-2 - edge if edge >= 0 else -1)
	var changed := element != _element
	_element = element
	if vertex >= 0:
		var position: Vector2 = _wall_edit.point_in_field(wall)
		_display(_point_x, position.x, changed)
		_display(_point_y, position.y, changed)
		_point_x.editable = not _wall_edit.shared_vertex(wall)
		var radius := wall.outline.radii[vertex]
		var applied := wall.outline.applied_radius(vertex, wall.closed)
		_display(_radius, radius, changed)
		_radius.editable = wall.outline.can_round(vertex, wall.closed)
		_applied.visible = not is_equal_approx(radius, applied)
		_applied.text = "Applied Radius  %s px" % str(snappedf(applied, 0.01))
		if wall is Boundary and wall.outline.is_transition(vertex):
			_applied.visible = true
			_applied.text = "区間の種類が切り替わる頂点では丸めを適用しない"
	elif edge >= 0:
		if wall is Boundary:
			var section := wall.outline.sections[edge]
			_kind.select(section.kind)
			_reason.text = _wall_edit.flipper_restriction(wall, edge)
			_reason.visible = not _reason.text.is_empty()
			if _reason.visible:
				_reason.text = "Flipper の制限　" + _reason.text
			_kind.set_item_disabled(FLIPPER, _reason.visible)
			_flipper.visible = section.kind == FLIPPER
			_sagitta.get_parent().visible = not _flipper.visible
			if _flipper.visible:
				var settings := Flipper.SHOT_DEFAULTS.merged(section.flipper, true)
				_settings.shot_mode.select(settings.shot_mode)
				_settings.root_at_end.select(int(settings.root_at_end))
				_settings.direction.select(int(settings.direction > 0))
				_settings.input_side.select(settings.input_side)
				for key in Flipper.LIMITS:
					_settings[key].set_value_no_signal(settings[key])
			_override.visible = section.kind == 0
			_override.set_pressed_no_signal(section.has("restitution"))
			_coefficient.get_parent().visible = _override.visible and _override.button_pressed
			_coefficient.set_value_no_signal(section.get("restitution", wall.restitution))
		var limit: float = _wall_edit.sagitta_limit(wall)
		if not is_equal_approx(_sagitta.max_value, limit):
			_sagitta.set_block_signals(true)
			_sagitta.min_value = -limit
			_sagitta.max_value = limit
			_sagitta.set_block_signals(false)
		_sagitta.set_value_no_signal(wall.outline.bulges[edge] * limit)


func _transform_group() -> VBoxContainer:
	var section := VBoxContainer.new()
	var labels := ["Position X", "Position Y", "Rotation"]
	var units := ["px", "px", "°"]
	for index in labels.size():
		if _mode == Mode.INTERNAL:
			_transform[index] = _number(
				section, labels[index], units[index], _change_transform.bind(index)
			)
		else:
			_transform[index] = _row(section, labels[index], _value_label())
	return section


func _update_transform() -> void:
	if _transform.is_empty():
		return
	var values := [
		item.position.x,
		item.position.y,
		item.rotation_degrees,
	]
	for index: int in _transform:
		if _mode == Mode.INTERNAL:
			_display(_transform[index], values[index])
		else:
			_transform[index].text = str(snappedf(values[index], 0.001))


func _change_transform(value: float, index: int) -> void:
	var position := item.position
	var rotation := item.rotation
	var size := item.scale
	var skew := item.skew
	match index:
		0, 1:
			position[index] = value
		2:
			rotation = deg_to_rad(value)
	(
		_editing
		. commit_edit(
			"Change Wall Transform",
			item,
			{
				&"transform": Transform2D(rotation, size, skew, position),
			}
		)
	)
	var actual := [
		item.position.x,
		item.position.y,
		item.rotation_degrees,
	]
	_restore(_transform[index], actual[index])


func _section(title: String) -> VBoxContainer:
	var section := VBoxContainer.new()
	var heading := Label.new()
	heading.text = title
	heading.add_theme_color_override(
		&"font_color", EditorInterface.get_editor_theme().get_color(&"accent_color", &"Editor")
	)
	section.add_child(heading)
	add_child(section)
	return section


func _row(section: VBoxContainer, label: String, value: Control) -> Control:
	var row := HBoxContainer.new()
	var caption := Label.new()
	caption.text = label
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(caption)
	row.add_child(value)
	section.add_child(row)
	return value


func _number(section: VBoxContainer, label: String, unit: String, edit: Callable) -> SpinBox:
	var number := SpinBox.new()
	number.min_value = -1000000.0
	number.max_value = 1000000.0
	number.allow_lesser = true
	number.allow_greater = true
	number.step = 0.0
	number.suffix = unit
	number.value_changed.connect(edit)
	number.get_line_edit().focus_exited.connect(func(): refresh.call_deferred())
	_row(section, label, number)
	return number


func _display(number: SpinBox, value: float, force := false) -> void:
	if force or not number.get_line_edit().has_focus():
		number.set_value_no_signal(value)


func _restore(number: Range, value: float) -> void:
	if not is_equal_approx(number.value, value):
		number.set_value_no_signal.call_deferred(value)


func _button(row: BoxContainer, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	row.add_child(button)
	return button


func _value_label() -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _property_text(key: StringName, value: Variant) -> String:
	match key:
		&"closed":
			return "Yes" if value else "No"
		&"direction":
			return "Clockwise" if value > 0 else "Counterclockwise"
		&"input_side":
			return "Left" if value == 0 else "Right"
		&"body_above_edge":
			return "Above" if value else "Below"
		&"raise_speed", &"return_speed":
			return "%s°/s" % str(value)
		&"shot_mode":
			return "Physics" if value == Flipper.ShotMode.PHYSICS else "Custom Speed and Angle"
		&"min_rebound_speed", &"root_speed", &"tip_speed":
			return "%s px/s" % str(value)
		&"travel", &"root_offset", &"tip_offset":
			return "%s°" % str(value)
		&"line_width", &"length", &"root_diameter", &"tip_diameter", &"radius":
			return "%s px" % str(value)
		&"line_color":
			return "#" + value.to_html()
	return str(value)
