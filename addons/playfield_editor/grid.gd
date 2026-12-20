@tool
extends RefCounted

const PREFIX := "playfield_editor/display/"
const OLD_PREFIX := "playfield_workbench/表示/"
const MAJOR := PREFIX + "major_grid_opacity"
const RATIO := PREFIX + "minor_grid_opacity_ratio"
const SPACING := PREFIX + "minimum_grid_spacing"
const TINT := Color("#82b0cc")

var major_alpha := 0.08
var minor_ratio := 0.4
var spacing := 10.0


func register(settings: EditorSettings) -> void:
	for key: String in [MAJOR, RATIO, SPACING]:
		var legacy := key.replace("playfield_editor/", "playfield_workbench/")
		if settings.has_setting(legacy) and not settings.has_setting(key):
			settings.set_setting(key, settings.get_setting(legacy))
	var previous := {
		"グリッド主線の不透明度": MAJOR, "グリッド補助線の不透明度倍率": RATIO,
		"グリッドの最小描画間隔": SPACING,
	}
	for label: String in previous:
		var old_key := OLD_PREFIX + label
		if settings.has_setting(old_key):
			if not settings.has_setting(previous[label]):
				settings.set_setting(previous[label], settings.get_setting(old_key))
			settings.erase(old_key)
	var strength := OLD_PREFIX + "グリッドの濃さ"
	var minimum := OLD_PREFIX + "最小描画間隔"
	if settings.has_setting(strength):
		var percent := int(settings.get_setting(strength))
		if percent != 50 and not settings.has_setting(MAJOR):
			settings.set_setting(MAJOR, roundi(0.21 * percent))
			if not settings.has_setting(RATIO):
				settings.set_setting(RATIO, 43)
	if settings.has_setting(minimum) and not settings.has_setting(SPACING):
		settings.set_setting(SPACING, settings.get_setting(minimum))
	for key in [strength, minimum, OLD_PREFIX + "グリッドの表示形式"]:
		if settings.has_setting(key):
			settings.erase(key)
	_option(settings, MAJOR, 8, "0,100,1,suffix:%")
	_option(settings, RATIO, 40, "0,100,1,suffix:%")
	_option(settings, SPACING, 10, "5,24,1,suffix:px")
	read(settings)


func _option(
	settings: EditorSettings, key: String, initial: int, choices: String
) -> void:
	if not settings.has_setting(key):
		settings.set_setting(key, initial)
	settings.set_initial_value(key, initial, false)
	settings.add_property_info({
		"name": key, "type": TYPE_INT, "hint": PROPERTY_HINT_RANGE, "hint_string": choices,
	})


func read(settings: EditorSettings) -> void:
	if not settings.has_setting(MAJOR) or not settings.has_setting(RATIO) or not settings.has_setting(SPACING):
		return
	major_alpha = clampf(float(settings.get_setting(MAJOR)), 0, 100) / 100.0
	minor_ratio = clampf(float(settings.get_setting(RATIO)), 0, 100) / 100.0
	spacing = clampf(float(settings.get_setting(SPACING)), 5, 24)


func draw(overlay: Control, view: Transform2D, interval: float, axes: bool) -> void:
	if major_alpha == 0.0 or not view.is_finite() or absf(view.determinant()) < 0.000001:
		return
	var scale := EditorInterface.get_editor_scale()
	var zoom := absf(view.determinant()) / maxf(view.x.length(), view.y.length())
	var minimum := spacing * scale / zoom
	var step := interval
	while step < minimum:
		step *= 2.0
	var lattice := Transform2D(view.x * step, view.y * step, view.origin)
	var bounds := lattice.affine_inverse() * Rect2(Vector2.ZERO, overlay.size)
	var lines := PackedColorArray()
	var minor_alpha := major_alpha * minor_ratio
	# 奇数・2の倍数・4の倍数に分け、同じ盤面座標の濃さをズーム前後で連続させる。
	for stride in [1, 2, 4]:
		var distance: float = step * stride
		var fade := smoothstep(1.0, 1.6, distance / minimum)
		var major := smoothstep(2.0, 4.0, distance / maxf(interval, minimum))
		var alpha := fade * lerpf(minor_alpha, major_alpha, major)
		lines.append(Color(TINT, alpha))
	for dim in 2:
		var start := lattice[1 - dim] * bounds.position[1 - dim]
		var end := lattice[1 - dim] * bounds.end[1 - dim]
		for index in range(ceili(bounds.position[dim]), floori(bounds.end[dim]) + 1):
			var color := lines[_level(index)]
			if color.a == 0 or (axes and index == 0):
				continue
			var base := lattice.origin + index * lattice[dim]
			overlay.draw_line(base + start, base + end, color)


static func _level(index: int) -> int:
	if index % 4 == 0:
		return 2
	return 1 if index % 2 == 0 else 0
