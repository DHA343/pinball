@tool
extends VBoxContainer

enum Mode {
	OBJECT,
	INTERNAL,
	TARGET,
	REPAIR,
	BLOCKED,
}

const Mirrors = preload("res://experiments/playfield/editor/mirrors.gd")
const Boundary = preload("res://experiments/playfield/boundary/boundary.gd")
const Guides = preload("res://experiments/playfield/editor/guides.gd")
const Wall = preload("res://experiments/playfield/walls/wall.gd")

const Flipper = preload("res://experiments/playfield/flippers/flipper.gd")
const FLIPPER := Boundary.Outline.Kind.FLIPPER
const GROUPS := {
	"形状": {
		&"closed": "壁を閉じる", &"length": "長さ", &"root_diameter": "根元の直径",
		&"tip_diameter": "先端の直径", &"body_above_edge": "基準辺に対する本体の位置", &"radius": "半径",
	},
	"動作": {
		&"raise_speed": "上昇速度", &"return_speed": "下降速度", &"travel": "可動角度", &"direction": "回転方向", &"input_side": "入力の割り当て"},
	"打球": {
		&"shot_mode": "打球方式", &"root_speed": "根元の打球速度", &"tip_speed": "先端の打球速度",
		&"root_offset": "根元の補正角度", &"tip_offset": "先端の補正角度",
	},
	"物理": {&"restitution": "反発係数", &"min_rebound_speed": "最低反発速度"},
	"外観": {&"line_color": "線の色", &"line_width": "線幅"},
}

var item: Node2D
var _plugin: EditorPlugin
var _canvas: RefCounted
var _mode: Mode
var _rebuild_pending := false

var _vertex: VBoxContainer
var _point_x: SpinBox
var _point_y: SpinBox
var _radius: SpinBox
var _applied: Label
var _segment: VBoxContainer
var _sagitta: SpinBox
var _validity: Label
var _kind: OptionButton
var _override: CheckBox
var _coefficient: SpinBox
var _repair: Button
var _detach: Button
var _flipper: VBoxContainer
var _settings: Dictionary
var _reason: Label
var _element := -1

var _mirror: VBoxContainer
var _status: Label
var _source: Button
var _values: Dictionary
var _transform: Dictionary


func setup(plugin: EditorPlugin, node: Node2D) -> void:
	item = node
	_plugin = plugin
	_canvas = plugin.canvas()
	_mode = _current_mode()
	if _mode in [Mode.REPAIR, Mode.BLOCKED]:
		_status = _value_label()
		_section("盤面編集を停止中").add_child(_status)
		_button(self, "変形したノードを選択", func():
			var issue: CanvasItem = _plugin.transform_problem(item)
			if issue is Node2D:
				_plugin.select_object(issue)
			elif issue:
				EditorInterface.edit_node(issue)).visible = _mode == Mode.BLOCKED
		if item is Boundary and _mode == Mode.REPAIR:
			_button(self, "Transform を初期化", func(): _plugin.reset_boundary_transform(item))
		refresh()
		return
	if item is Boundary:
		var section := _section("外周")
		_validity = _value_label()
		section.add_child(_validity)
		_detach = _button(section, "保存済みの外周を残してミラーを解除", func(): _plugin.unlink(item))
		_repair = _button(section, "外周を描き直す", func(): _plugin.redraw_boundary(item))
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
	if _mode == Mode.INTERNAL and group == "形状":
		var section := VBoxContainer.new()
		_values[&"closed"] = _row(section, "開閉", _value_label())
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
		var issue: CanvasItem = _plugin.transform_problem(item)
		var role := "親" if issue.is_ancestor_of(item) else "ミラー相手またはその親"
		_status.text = "%sの変形を修正する\n%s" % [role, issue.get_path()]
		return
	if item is Boundary:
		_validity.text = "有効な閉じた外周" if item.problem.is_empty() else item.problem
		_repair.visible = not item.problem.is_empty() and item == _plugin.field.get_boundary()
		_detach.visible = _repair.visible and not item.mirror_readable() \
			and item.contour and item.contour.error.is_empty()
	var from: Node2D = _plugin.source_for(item)
	var peer: Node2D = _plugin.target_for(item)
	_mirror.visible = _plugin.has_relation(item)
	_source.visible = from != null or peer != null
	_source.text = "編集元を選択" if from else "反転先を選択"
	if from:
		_status.text = "反転先 · 編集元 %s" % from.name
	elif peer:
		_status.text = "編集元 · 反転先 %s" % peer.name
	elif _mode == Mode.INTERNAL:
		_status.text = "内部ミラー"
	else:
		_status.text = "ミラーの相手が見つからない"

	if item is Wall and _mode != Mode.TARGET:
		_refresh_elements(item)
	for key: StringName in _values:
		_values[key].text = _property_text(key, item.get(key))
	_update_transform()


func _current_mode() -> Mode:
	var issue: CanvasItem = _plugin.transform_problem(item)
	if issue:
		return Mode.REPAIR if issue == item else Mode.BLOCKED
	if _plugin.source_for(item):
		return Mode.TARGET
	if not _plugin.half_for(item).is_empty():
		return Mode.INTERNAL
	return Mode.OBJECT


func _build_mirror() -> void:
	_mirror = _section("ミラー")
	_status = _value_label()
	_mirror.add_child(_status)
	var actions := HBoxContainer.new()
	_mirror.add_child(actions)
	_source = _button(actions, "編集元を選択", func():
		var source: Node2D = _plugin.source_for(item)
		if not source:
			source = _plugin.target_for(item)
		if source:
			_plugin.select_object(source))
	_button(actions, "ミラーを解除", func(): _plugin.unlink(item))


func _build_elements(wall: Wall) -> void:
	_vertex = _section("頂点")
	_point_x = _number(_vertex, "X 座標", "px", func(value: float):
		_canvas.set_vertex_component(wall, value, 0)
		if _canvas.selected == wall and _canvas.vertex >= 0:
			_restore(_point_x, _canvas.point_in_field(wall).x))
	_point_y = _number(_vertex, "Y 座標", "px", func(value: float):
		_canvas.set_vertex_component(wall, value, 1)
		if _canvas.selected == wall and _canvas.vertex >= 0:
			_restore(_point_y, _canvas.point_in_field(wall).y))
	_radius = _number(_vertex, "丸め半径", "px", func(value: float): _canvas.set_radius(wall, value))
	_radius.min_value = 0
	_radius.allow_lesser = false
	_applied = _value_label()
	_vertex.add_child(_applied)
	_segment = _section("区間")
	_sagitta = _number(_segment, "膨らみ", "px", func(value: float):
		_canvas.set_sagitta(wall, value)
		if _canvas.selected == wall and _canvas.edge >= 0:
			_restore(_sagitta, wall.outline.bulges[_canvas.edge] * _canvas.sagitta_limit(wall)))
	_sagitta.allow_greater = false
	_sagitta.allow_lesser = false
	if wall is Boundary:
		_kind = OptionButton.new()
		for label in Guides.KINDS:
			_kind.add_item(label)
		_kind.item_selected.connect(func(index: int):
			if _canvas.selected == wall:
				_canvas.set_section(index))
		_row(_segment, "種類", _kind)
		_override = CheckBox.new()
		_override.text = "基本反発係数を上書き"
		_override.toggled.connect(func(enabled: bool):
			if _canvas.selected == wall:
				_canvas.set_section(0, wall.restitution if enabled else null, true))
		_segment.add_child(_override)
		_coefficient = _number(_segment, "反発係数", "", func(value: float):
			if _canvas.selected == wall:
				_canvas.set_section(0, value, true))
		_coefficient.allow_lesser = false
		_coefficient.allow_greater = false
		_coefficient.min_value = 0
		_coefficient.max_value = 1
		_coefficient.step = 0.01
		_reason = _value_label()
		_segment.add_child(_reason)
		_build_flipper()


func _build_flipper() -> void:
	_flipper = VBoxContainer.new()
	_segment.add_child(_flipper)
	var choices := {
		"root_at_end": ["根元", "始点", "終点"], "direction": ["回転方向", "反時計回り", "時計回り"],
		"input_side": ["入力", "左", "右"],
		"shot_mode": ["打球方式", "通常物理", "速度指定＋角度補正"],
	}
	for key: String in choices:
		var menu := OptionButton.new()
		menu.add_item(choices[key][1])
		menu.add_item(choices[key][2])
		menu.item_selected.connect(func(index: int):
			var value: Variant = index
			if key == "root_at_end":
				value = bool(index)
			elif key == "direction":
				value = index * 2 - 1
			_change_setting(value, key))
		_settings[key] = _row(_flipper, choices[key][0], menu)
	for key: String in Flipper.LIMITS:
		var label: String = GROUPS["形状"].get(key, GROUPS["動作"].get(key, GROUPS["打球"].get(key, "反発係数")))
		var unit := "px" if key.ends_with("diameter") else "°/s"
		if key == "travel" or key.ends_with("_offset"):
			unit = "°"
		elif key == "restitution":
			unit = ""
		elif key in ["root_speed", "tip_speed"]:
			unit = "px/s"
		var number := _number(_flipper, label, unit, _change_setting.bind(key))
		number.allow_lesser = false
		number.allow_greater = is_inf(Flipper.LIMITS[key].y)
		number.set_block_signals(true)
		number.min_value = Flipper.LIMITS[key].x
		number.max_value = 3600.0 if number.allow_greater else Flipper.LIMITS[key].y
		number.step = 0.01 if key == "restitution" else 0.0
		number.set_block_signals(false)
		_settings[key] = number


func _change_setting(value: Variant, key: String) -> void:
	if _canvas.selected == item and _canvas.edge >= 0 and item.outline.kind(_canvas.edge) == FLIPPER:
		_canvas.set_section(FLIPPER, null, false, {key: value})


func _refresh_elements(wall: Wall) -> void:
	var active: bool = _canvas.selected == item and _plugin.can_edit_canvas(item)
	var vertex: int = _canvas.vertex if active else -1
	var edge: int = _canvas.edge if active else -1
	_vertex.visible = vertex >= 0
	_segment.visible = edge >= 0
	var element := vertex + 1 if vertex >= 0 else (-2 - edge if edge >= 0 else -1)
	var changed := element != _element
	_element = element
	if vertex >= 0:
		var position: Vector2 = _canvas.point_in_field(wall)
		_display(_point_x, position.x, changed)
		_display(_point_y, position.y, changed)
		_point_x.editable = not _canvas.shared_vertex(wall)
		var radius := wall.outline.radii[vertex]
		var applied := wall.outline.applied_radius(vertex, wall.closed)
		_display(_radius, radius, changed)
		_radius.editable = wall.outline.can_round(vertex, wall.closed)
		_applied.visible = not is_equal_approx(radius, applied)
		_applied.text = "適用半径  %s px" % str(snappedf(applied, 0.01))
		if wall is Boundary and wall.outline.is_transition(vertex):
			_applied.visible = true
			_applied.text = "区間の種類が切り替わる頂点では丸めを適用しない"
	elif edge >= 0:
		if wall is Boundary:
			var section := wall.outline.sections[edge]
			_kind.select(section.kind)
			_reason.text = _canvas.flipper_restriction(wall, edge)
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
					_display(_settings[key], settings[key], changed)
			_override.visible = section.kind == 0
			_override.set_pressed_no_signal(section.has("restitution"))
			_coefficient.get_parent().visible = _override.visible and _override.button_pressed
			_display(_coefficient, section.get("restitution", wall.restitution), changed)
		var limit: float = _canvas.sagitta_limit(wall)
		if changed or not _sagitta.get_line_edit().has_focus():
			_sagitta.set_block_signals(true)
			_sagitta.min_value = -limit
			_sagitta.max_value = limit
			_sagitta.set_block_signals(false)
		_display(_sagitta, wall.outline.bulges[edge] * limit, changed)


func _transform_group() -> VBoxContainer:
	var section := VBoxContainer.new()
	var labels := ["位置 X", "位置 Y", "回転"]
	var units := ["px", "px", "°"]
	for index in labels.size():
		if _mode == Mode.INTERNAL:
			_transform[index] = _number(section, labels[index], units[index], _change_transform.bind(index))
		else:
			_transform[index] = _row(section, labels[index], _value_label())
	return section


func _update_transform() -> void:
	if _transform.is_empty():
		return
	var values := [
		item.position.x, item.position.y, item.rotation_degrees,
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
	_plugin.commit_edit("壁のトランスフォームを変更", item, {
		&"transform": Transform2D(rotation, size, skew, position),
	})
	var actual := [
		item.position.x, item.position.y, item.rotation_degrees,
	]
	_restore(_transform[index], actual[index])


func _section(title: String) -> VBoxContainer:
	var section := VBoxContainer.new()
	var heading := Label.new()
	heading.text = title
	heading.add_theme_color_override(&"font_color", EditorInterface.get_editor_theme().get_color(
		&"accent_color", &"Editor"
	))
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


func _restore(number: SpinBox, value: float) -> void:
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
			return "閉じた壁" if value else "開いた壁"
		&"direction":
			return "時計回り" if value > 0 else "反時計回り"
		&"input_side":
			return "左" if value == 0 else "右"
		&"body_above_edge":
			return "上側" if value else "下側"
		&"raise_speed", &"return_speed":
			return "%s°/s" % str(value)
		&"shot_mode":
			return "通常物理" if value == Flipper.ShotMode.PHYSICS else "速度指定＋角度補正"
		&"min_rebound_speed", &"root_speed", &"tip_speed":
			return "%s px/s" % str(value)
		&"travel", &"root_offset", &"tip_offset":
			return "%s°" % str(value)
		&"line_width", &"length", &"root_diameter", &"tip_diameter", &"radius":
			return "%s px" % str(value)
		&"line_color":
			return "#" + value.to_html()
	return str(value)
