@tool
extends PanelContainer

const Settings = preload("res://addons/playfield_editor/settings.gd")

var preferences: Settings
var _snap: Button
var _panel: PopupPanel
var _grid: GridContainer
var _checks: Dictionary[StringName, CheckBox]
var _interval: OptionButton
var _angle: OptionButton
var _display: PopupMenu


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override(&"panel", get_theme_stylebox(&"panel", &"PopupMenu"))
	var row := HBoxContainer.new()
	add_child(row)
	_interval = _choices(&"interval", Settings.STEPS, " px")
	_interval.fit_to_longest_item = false
	_interval.tooltip_text = "グリッド間隔"
	_interval.focus_mode = Control.FOCUS_NONE
	row.add_child(_interval)
	_interval.theme_changed.connect(_fit_interval)
	_fit_interval()
	_snap = Button.new()
	_snap.text = "Snap"
	_snap.flat = true
	_snap.focus_mode = Control.FOCUS_NONE
	_snap.pressed.connect(_on_snap_pressed)
	row.add_child(_snap)
	_build_snap_panel()

	var display := MenuButton.new()
	display.text = "View"
	display.focus_mode = Control.FOCUS_NONE
	row.add_child(display)
	_display = display.get_popup()
	_display.hide_on_checkable_item_selection = false
	_display_check("Grid", &"show_grid")
	_display_check("Axes and Ticks", &"show_axes")
	_display.add_separator()
	_display_check("Play Area", &"show_area")
	_display_check("Motion Range", &"show_sweep")
	_display.index_pressed.connect(_on_display_pressed)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	refresh()


func _fit_interval() -> void:
	# ポップアップの項目用余白を含めず、閉じた状態の最大幅を使う。
	var selected := _interval.selected
	_interval.select(Settings.STEPS.size() - 1)
	_interval.custom_minimum_size.x = _interval.get_minimum_size().x
	_interval.select(selected)


func _build_snap_panel() -> void:
	_panel = PopupPanel.new()
	add_child(_panel)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override(
		&"h_separation", roundi(12 * EditorInterface.get_editor_scale())
	)
	_panel.add_child(_grid)
	_check("Position", &"position_snap")
	_grid.add_child(Control.new())
	_check("Angle", &"angle_snap")
	_angle = _choices(&"angle_step", Settings.ANGLES, "°")
	_angle.custom_minimum_size.x = roundf(96 * EditorInterface.get_editor_scale())
	_grid.add_child(_angle)
	_check("Endpoints", &"endpoint_snap")


func _check(label: String, key: StringName) -> void:
	var check := CheckBox.new()
	check.text = label
	check.toggled.connect(func(enabled: bool): preferences.set_preference(key, enabled))
	_grid.add_child(check)
	_checks[key] = check


func _choices(key: StringName, values: Array, unit: String) -> OptionButton:
	var button := OptionButton.new()
	button.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for value: float in values:
		var label := str(int(value)) if value == int(value) else str(value)
		button.add_item(label + unit)
	button.item_selected.connect(func(index: int): preferences.set_preference(key, values[index]))
	return button


func _display_check(label: String, key: StringName) -> void:
	_display.add_check_item(label)
	_display.set_item_metadata(_display.item_count - 1, key)


func _on_display_pressed(index: int) -> void:
	var key: StringName = _display.get_item_metadata(index)
	preferences.set_preference(key, not preferences.get(key))


func _on_snap_pressed() -> void:
	_panel.reset_size()
	var corner := _snap.get_screen_position() + _snap.size
	_panel.position = Vector2i(corner) - Vector2i(_panel.size.x, 0)
	_panel.popup()


func refresh() -> void:
	if not is_node_ready():
		return
	_snap.self_modulate.a = (
		1.0
		if (preferences.position_snap or preferences.angle_snap or preferences.endpoint_snap)
		else 0.6
	)
	for key in _checks:
		_checks[key].set_pressed_no_signal(preferences.get(key))
	_interval.select(Settings.STEPS.find(preferences.interval))
	_angle.select(Settings.ANGLES.find(preferences.angle_step))
	for index in _display.item_count:
		if not _display.is_item_separator(index):
			_display.set_item_checked(index, preferences.get(_display.get_item_metadata(index)))
	set_anchors_and_offsets_preset(
		Control.PRESET_TOP_RIGHT,
		Control.PRESET_MODE_MINSIZE,
		roundi(8 * EditorInterface.get_editor_scale())
	)


func close_menus() -> void:
	if not is_node_ready():
		return
	_interval.get_popup().hide()
	_angle.get_popup().hide()
	_panel.hide()
	_display.hide()


func is_menu_open() -> bool:
	return is_node_ready() and (_interval.get_popup().visible or _panel.visible or _display.visible)
