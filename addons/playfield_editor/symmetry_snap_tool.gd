@tool
extends RefCounted
## ドラッグ中に反対側の同種要素・頂点を X = 0 で折り返した対称候補と吸着結果を算出する。

const CENTER_AXIS_EPSILON: float = 0.01


## Boundary の頂点ドラッグ中における反対側頂点の折り返し目印一覧と吸着座標（Playfield ローカル）を算出する。
func evaluate_boundary_vertex(
	playfield: Playfield,
	boundary: Boundary,
	dragged_index: int,
	raw_field_position: Vector2,
	field_to_screen: Transform2D,
	max_screen_distance: float,
	bypass: bool,
) -> Result:
	var result := Result.new()
	if playfield == null or boundary == null:
		return result

	var to_field := playfield.global_transform.affine_inverse() * boundary.global_transform

	for index in boundary.vertices.size():
		if index == dragged_index:
			continue
		var vertex := boundary.vertices[index]
		if vertex == null:
			continue
		var field_pos := to_field * vertex.position
		if absf(field_pos.x) <= CENTER_AXIS_EPSILON:
			continue
		if not _is_opposite_side(field_pos.x, raw_field_position.x):
			continue
		result.markers_field.append(Vector2(-field_pos.x, field_pos.y))

	if not bypass:
		_pick_closest_snap(result, raw_field_position, field_to_screen, max_screen_distance)
	return result


## Playfield 直下ノードのドラッグ中における反対側の同種兄弟ノードの折り返し目印一覧と吸着座標を算出する。
func evaluate_sibling_node(
	playfield: Playfield,
	dragged_node: Node2D,
	raw_field_position: Vector2,
	field_to_screen: Transform2D,
	max_screen_distance: float,
	bypass: bool,
) -> Result:
	var result := Result.new()
	if playfield == null or dragged_node == null or dragged_node is Boundary:
		return result

	var target_script: Variant = dragged_node.get_script()
	if target_script == null:
		return result

	for child in playfield.get_children():
		if child == dragged_node or child is not Node2D:
			continue
		if child.get_script() != target_script:
			continue
		var sibling := child as Node2D
		if absf(sibling.position.x) <= CENTER_AXIS_EPSILON:
			continue
		if not _is_opposite_side(sibling.position.x, raw_field_position.x):
			continue
		result.markers_field.append(Vector2(-sibling.position.x, sibling.position.y))

	if not bypass:
		_pick_closest_snap(result, raw_field_position, field_to_screen, max_screen_distance)
	return result


func _is_opposite_side(source_x: float, dragged_x: float) -> bool:
	if absf(dragged_x) <= CENTER_AXIS_EPSILON:
		return true
	return source_x * dragged_x < 0.0


func _pick_closest_snap(
	result: Result,
	raw_field_position: Vector2,
	field_to_screen: Transform2D,
	max_screen_distance: float,
) -> void:
	var screen_cursor := field_to_screen * raw_field_position
	var best_distance := max_screen_distance
	for marker in result.markers_field:
		var dist := screen_cursor.distance_to(field_to_screen * marker)
		if dist <= best_distance:
			best_distance = dist
			result.has_snap = true
			result.snapped_field_position = marker


class Result:
	var markers_field: PackedVector2Array
	var has_snap: bool = false
	var snapped_field_position: Vector2 = Vector2.ZERO
