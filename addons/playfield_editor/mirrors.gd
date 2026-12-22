@tool
extends "res://gameplay/playfield/playfield_symmetry.gd"

const Wall = preload("res://gameplay/playfield/walls/wall.gd")

const PAIRS := &"_playfield_pairs"
const ID := &"_playfield_id"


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
	result.transform = (
		parent_transform(target).affine_inverse() * field.global_transform * reflected
	)
	result.erase(HALF)
	if source is Wall:
		result.outline = (state.outline as Outline).reflected()
	elif source is Flipper:
		result.direction = -int(state.direction)
		result.input_side = Flipper.opposite_input(state.input_side)
		result.body_above_edge = not state.body_above_edge
	return result
