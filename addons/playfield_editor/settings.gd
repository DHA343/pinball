@tool
extends RefCounted

signal changed

const SETTINGS := "playfield_editor"
const PROJECT_KEYS := [
	"interval",
	"angle_step",
	"position_snap",
	"angle_snap",
	"endpoint_snap",
	"show_grid",
	"show_sweep",
	"show_area",
	"show_axes",
]
const STEPS := [1, 2, 4, 8, 16, 32, 64, 128]
const ANGLES := [0.5, 1.0, 2.0, 5.0, 10.0, 15.0, 30.0, 45.0, 90.0]

const PREFIX := "playfield_editor/display/"
const OLD_PREFIX := "playfield_workbench/表示/"
const MAJOR := PREFIX + "major_grid_opacity"
const RATIO := PREFIX + "minor_grid_opacity_ratio"
const SPACING := PREFIX + "minimum_grid_spacing"

var interval: int = 16
var angle_step: float = 5.0
var position_snap: bool = true
var angle_snap: bool = true
var endpoint_snap: bool = true
var show_grid: bool = true
var show_sweep: bool = true
var show_axes: bool = true
var show_area: bool = true
var major_alpha: float = 0.08
var minor_ratio: float = 0.4
var spacing: float = 10.0


func register(settings: EditorSettings) -> void:
	for key: String in PROJECT_KEYS:
		var value: Variant = settings.get_project_metadata(SETTINGS, key, "")
		if value is String and value.is_empty():
			value = settings.get_project_metadata("playfield_workbench", key, "")
			if _valid(key, value):
				settings.set_project_metadata(SETTINGS, key, value)
		if _valid(key, value):
			set(key, value)

	for key: String in [MAJOR, RATIO, SPACING]:
		var legacy := key.replace("playfield_editor/", "playfield_workbench/")
		if settings.has_setting(legacy) and not settings.has_setting(key):
			settings.set_setting(key, settings.get_setting(legacy))
	var previous := {
		"グリッド主線の不透明度": MAJOR,
		"グリッド補助線の不透明度倍率": RATIO,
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


func read(settings: EditorSettings) -> void:
	if (
		not settings.has_setting(MAJOR)
		or not settings.has_setting(RATIO)
		or not settings.has_setting(SPACING)
	):
		return
	major_alpha = clampf(float(settings.get_setting(MAJOR)), 0, 100) / 100.0
	minor_ratio = clampf(float(settings.get_setting(RATIO)), 0, 100) / 100.0
	spacing = clampf(float(settings.get_setting(SPACING)), 5, 24)


func set_preference(key: StringName, value: Variant) -> void:
	if not _valid(key, value) or get(key) == value:
		return
	set(key, value)
	EditorInterface.get_editor_settings().set_project_metadata(SETTINGS, key, value)
	changed.emit()


func _valid(key: StringName, value: Variant) -> bool:
	match key:
		&"interval":
			return value is int and STEPS.has(value)
		&"angle_step":
			return (value is float or value is int) and ANGLES.has(float(value))
	return key in PROJECT_KEYS and value is bool


func _option(settings: EditorSettings, key: String, initial: int, choices: String) -> void:
	if not settings.has_setting(key):
		settings.set_setting(key, initial)
	settings.set_initial_value(key, initial, false)
	(
		settings
		. add_property_info(
			{
				"name": key,
				"type": TYPE_INT,
				"hint": PROPERTY_HINT_RANGE,
				"hint_string": choices,
			}
		)
	)
