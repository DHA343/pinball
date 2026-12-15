@tool
extends "res://experiments/playfield/symmetry.gd"

const Boundary = preload("res://experiments/playfield/boundary/boundary.gd")
const Wall = preload("res://experiments/playfield/walls/wall.gd")

const PAIRS := &"_playfield_pairs"
const ID := &"_playfield_id"

const WALL_PROPERTIES: Array[StringName] = [&"closed", &"outline", &"restitution", &"line_color", &"line_width"]
const FLIPPER_PROPERTIES: Array[StringName] = [
	&"length", &"root_diameter", &"tip_diameter", &"travel", &"restitution", &"raise_speed", &"return_speed",
	&"direction", &"input_side", &"body_above_edge",
	&"shot_mode", &"root_speed", &"tip_speed", &"root_offset", &"tip_offset",
]
const BUMPER_PROPERTIES: Array[StringName] = [&"radius", &"min_rebound_speed"]


static func snapshot(node: Node2D) -> Dictionary:
	var state := {&"transform": node.transform}
	var properties := BUMPER_PROPERTIES
	if node is Wall:
		state[HALF] = node.get_meta(HALF) if node.has_meta(HALF) else null
		properties = WALL_PROPERTIES
	elif node is Flipper:
		properties = FLIPPER_PROPERTIES
	for property in properties:
		state[property] = node.get(property)
	return state


static func value(node: Node2D, key: StringName) -> Variant:
	if key == HALF:
		return node.get_meta(HALF) if node.has_meta(HALF) else null
	return node.get(key)


static func apply(node: Node2D, state: Dictionary) -> void:
	if node is Boundary and state.has(HALF) and state.has("outline"):
		if not equal(value(node, HALF), state[HALF]) or not equal(node.outline, state.outline):
			node.apply_shape(state.outline, state[HALF])
	for key: StringName in state:
		var target: Variant = state[key]
		if equal(value(node, key), target):
			continue
		if key == HALF:
			node.set_meta(key, target)
		elif key == &"transform":
			node.apply_transform(target)
		else:
			node.set(key, target)


static func equal(a: Variant, b: Variant) -> bool:
	if a is Outline and b is Outline:
		return a.matches(b)
	if a is Transform2D and b is Transform2D:
		return a.is_equal_approx(b)
	if a is Dictionary and b is Dictionary and a.has("outline") and b.has("outline"):
		if not a.has_all(["first", "last", "begin", "end"]) or not b.has_all(["first", "last", "begin", "end"]):
			return false
		return a.first == b.first and a.last == b.last and a.begin == b.begin and a.end == b.end \
			and a.get("begin_section") == b.get("begin_section") and equal(a.outline, b.outline)
	return a == b


static func parent_transform(node: Node2D) -> Transform2D:
	var parent := node.get_parent() as CanvasItem
	return parent.get_global_transform() if parent and not node.top_level else Transform2D.IDENTITY


static func relative(field: Node2D, node: Node2D, transform: Transform2D) -> Transform2D:
	return field.global_transform.affine_inverse() * parent_transform(node) * transform


static func object_state(
	field: Node2D, target: Node2D, source: Node2D, state: Dictionary
) -> Dictionary:
	var result := state.duplicate()
	var local := Transform2D.FLIP_X if source is Wall else Transform2D.FLIP_Y
	var reflected := Transform2D.FLIP_X * relative(field, source, state.transform) * local
	result.transform = parent_transform(target).affine_inverse() * field.global_transform * reflected
	result.erase(HALF)
	if source is Wall:
		result.outline = (state.outline as Outline).reflected()
	elif source is Flipper:
		result.direction = -int(state.direction)
		result.input_side = Flipper.opposite_input(state.input_side)
		result.body_above_edge = not state.body_above_edge
	return result
