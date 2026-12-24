@tool
class_name Playfield
extends Node2D
## 盤面直下の要素を構築し、ワールド座標系の空間データと有効要素一覧を汎用公開するルートノード。

var _interior_polygon: PackedVector2Array
var _boundary_bounds: Rect2
var _open_edges: Array[OpenEdge] = []
var _static_obstacle_polygons: Array[PackedVector2Array] = []
var _elements: Array[Node2D] = []


## 直下に配置された全要素を構築し、ワールド座標系の空間データと有効要素一覧を確定する。
func build() -> void:
	_interior_polygon = PackedVector2Array()
	_boundary_bounds = Rect2()
	_open_edges.clear()
	_static_obstacle_polygons.clear()
	_elements.clear()

	if not PlayfieldElement.has_rigid_transform(global_transform):
		if not Engine.is_editor_hint():
			push_error("Non-uniform scale or skew is not allowed on Playfield.")
		return

	var boundary_nodes: Array[Boundary] = []

	for child in get_children():
		if child.is_queued_for_deletion():
			continue
		var element := child as PlayfieldElement
		if element != null:
			element.build()
			if not element.is_valid():
				continue
			if element is Boundary:
				boundary_nodes.append(element as Boundary)
			else:
				_elements.append(element)
				for local_polygon in element.get_static_obstacle_polygons():
					if local_polygon.size() >= 3:
						var world_polygon: PackedVector2Array = (
							element.global_transform * local_polygon
						)
						_static_obstacle_polygons.append(
							PlayfieldGeometry.normalize_clockwise(world_polygon)
						)
		elif child is Node2D:
			var node_2d := child as Node2D
			if PlayfieldElement.has_rigid_transform(node_2d.global_transform):
				_elements.append(node_2d)

	if boundary_nodes.size() > 1:
		if not Engine.is_editor_hint():
			push_error("Only one Boundary is allowed under Playfield.")
		return

	if boundary_nodes.size() == 1:
		var boundary := boundary_nodes[0]
		_elements.insert(0, boundary)
		var world_interior: PackedVector2Array = (
			boundary.global_transform * boundary.get_interior_polygon()
		)
		_interior_polygon = PlayfieldGeometry.normalize_clockwise(world_interior)
		_boundary_bounds = PlayfieldGeometry.compute_bounds(_interior_polygon)
		for edge in boundary.get_open_edges():
			_open_edges.append(edge.transformed(boundary.global_transform))


## 盤面内側ポリゴンをワールド座標系（時計回り）で返す。
func get_interior_polygon() -> PackedVector2Array:
	return _interior_polygon.duplicate()


## 境界単体の外接矩形をワールド座標系で返す。
func get_boundary_bounds() -> Rect2:
	return _boundary_bounds


## 壁がない辺の幾何情報一覧をワールド座標系で返す。
func get_open_edges() -> Array[OpenEdge]:
	var copy: Array[OpenEdge] = []
	for edge in _open_edges:
		copy.append(OpenEdge.new(edge.start, edge.end, edge.outward_normal))
	return copy


## 静的障害物の占有ポリゴン群をワールド座標系（時計回り）で返す。
func get_static_obstacle_polygons() -> Array[PackedVector2Array]:
	var copy: Array[PackedVector2Array] = []
	for polygon in _static_obstacle_polygons:
		copy.append(polygon.duplicate())
	return copy


## Playfield 直下の全有効要素一覧を返す。
func get_elements() -> Array[Node2D]:
	return _elements.duplicate()
