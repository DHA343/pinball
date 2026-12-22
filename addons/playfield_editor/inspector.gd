@tool
extends EditorInspectorPlugin

const MirrorSync = preload("res://addons/playfield_editor/mirror_sync.gd")
const Boundary = preload("res://gameplay/playfield/boundary/playfield_boundary.gd")
const Mirrors = preload("res://addons/playfield_editor/mirrors.gd")
const InspectorPanel = preload("res://addons/playfield_editor/inspector_panel.gd")

const TRANSFORM_PROPERTIES := [
	"position",
	"rotation",
	"rotation_degrees",
	"scale",
	"skew",
	"transform",
	"top_level",
]

var plugin: EditorPlugin
var mirror_sync: MirrorSync
var _panel: InspectorPanel
var _creating_editor: bool = false


func _can_handle(object: Object) -> bool:
	return object is Node2D and is_instance_valid(plugin) and (mirror_sync.contains(object))


func _parse_begin(object: Object) -> void:
	_panel = InspectorPanel.new()
	_panel.setup(plugin, object)
	add_custom_control(_panel)


func _parse_group(object: Object, group: String) -> void:
	if is_instance_valid(_panel) and _panel.item == object:
		var contents := _panel.property_group(group)
		if contents:
			add_custom_control(contents)


func _parse_end(object: Object) -> void:
	if is_instance_valid(_panel) and _panel.item == object:
		_panel.refresh()


func _parse_property(
	object: Object,
	type: Variant.Type,
	property: String,
	hint: PropertyHint,
	hint_string: String,
	usage: int,
	wide: bool
) -> bool:
	if _creating_editor:
		return false
	if object is Boundary and (property == "closed" or property in TRANSFORM_PROPERTIES):
		return true
	var issue: CanvasItem = mirror_sync.transform_problem(object)
	if property in ["scale", "skew"]:
		return issue != object
	if issue or mirror_sync.source_for(object):
		return true
	if (
		not mirror_sync.half_for(object).is_empty()
		and (property == "closed" or property in TRANSFORM_PROPERTIES)
	):
		return true
	var label := ""
	for group: Dictionary in InspectorPanel.GROUPS.values():
		if group.has(property):
			label = group[property]
			break
	if label.is_empty():
		return false
	_creating_editor = true
	var editor := EditorInspector.instantiate_property_editor(
		object, type, property, hint, hint_string, usage, wide
	)
	_creating_editor = false
	if not editor:
		return false
	add_property_editor(property, editor, false, label)
	return true


func refresh() -> void:
	if is_instance_valid(_panel) and is_instance_valid(_panel.item) and _can_handle(_panel.item):
		_panel.refresh()
