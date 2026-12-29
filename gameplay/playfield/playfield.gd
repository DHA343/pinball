@tool
class_name Playfield
extends Node2D
## 盤面直下の要素を構築し、ワールド座標系の空間データと有効要素一覧を汎用公開するルートノード。

var _interior_polygons: Array[PackedVector2Array] = []
var _boundary_bounds: Rect2
var _elements: Array[PlayfieldElement] = []


func _ready() -> void:
	if Engine.is_editor_hint():
		set_notify_transform(true)
		build()


func _notification(what: int) -> void:
	if (
		Engine.is_editor_hint()
		and is_node_ready()
		and is_inside_tree()
		and what == NOTIFICATION_TRANSFORM_CHANGED
	):
		update_configuration_warnings()


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if is_inside_tree() and not PlayfieldGeometry.has_rigid_transform(global_transform):
		warnings.append("Scale or skew is not allowed.")
	if _has_nested_elements():
		warnings.append("PlayfieldElement nodes must be direct children of Playfield.")
	return warnings


## 直下に配置された全要素を構築し、ワールド座標系の空間データと有効要素一覧を確定する。
func build() -> void:
	_interior_polygons.clear()
	_boundary_bounds = Rect2()
	_elements.clear()

	if not PlayfieldGeometry.has_rigid_transform(global_transform):
		if not Engine.is_editor_hint():
			push_error("Scale or skew is not allowed.")
		return

	var has_bounds := false

	for child in get_children():
		if child.is_queued_for_deletion():
			continue
		var element := child as PlayfieldElement
		if element == null:
			continue
		element.build()
		if not element.is_valid():
			continue
		_elements.append(element)
		if element is Boundary:
			var boundary := element as Boundary
			var world_interior: PackedVector2Array = (
				boundary.global_transform * boundary.get_interior_polygon()
			)
			var normalized := PlayfieldGeometry.normalize_clockwise(world_interior)
			_interior_polygons.append(normalized)
			var bounds := PlayfieldGeometry.compute_bounds(normalized)
			if not has_bounds:
				_boundary_bounds = bounds
				has_bounds = true
			else:
				_boundary_bounds = _boundary_bounds.merge(bounds)


## 盤面内側ポリゴン群をワールド座標系（時計回り）で返す。
func get_interior_polygons() -> Array[PackedVector2Array]:
	var copy: Array[PackedVector2Array] = []
	for polygon in _interior_polygons:
		copy.append(polygon.duplicate())
	return copy


## 指定したワールド座標がいずれかの盤面内側ポリゴンに含まれるかを返す。
func contains_point(point: Vector2) -> bool:
	for polygon in _interior_polygons:
		if Geometry2D.is_point_in_polygon(point, polygon):
			return true
	return false


## 全 Boundary を包含する外接矩形をワールド座標系で返す。
func get_boundary_bounds() -> Rect2:
	return _boundary_bounds


## Playfield 直下の全有効要素一覧を返す。
func get_elements() -> Array[PlayfieldElement]:
	return _elements.duplicate()


func _has_nested_elements() -> bool:
	for child in get_children():
		if _contains_element_descendant(child):
			return true
	return false


func _contains_element_descendant(node: Node) -> bool:
	for child in node.get_children():
		if child is PlayfieldElement or _contains_element_descendant(child):
			return true
	return false
