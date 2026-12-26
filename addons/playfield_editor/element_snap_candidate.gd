@tool
extends RefCounted
## Flipper・Lane 共通の吸着候補データ。

enum GuideKind {
	FLIPPER_EDGE,
	LANE_OPEN_EDGE,
}

var position: Vector2
var rotation: float
var action_name: String
var extra_properties: Dictionary[StringName, Variant]
var preview_field_polygon: PackedVector2Array
var guide_kind: GuideKind
var guide_start: Vector2
var guide_end: Vector2


func _init(
	snapped_pos: Vector2,
	snapped_rot: float,
	undo_action_name: String,
	properties: Dictionary[StringName, Variant],
	preview_poly: PackedVector2Array,
	kind: GuideKind,
	mark_start: Vector2,
	mark_end: Vector2 = Vector2.ZERO,
) -> void:
	position = snapped_pos
	rotation = snapped_rot
	action_name = undo_action_name
	extra_properties = properties
	preview_field_polygon = preview_poly
	guide_kind = kind
	guide_start = mark_start
	guide_end = mark_end
