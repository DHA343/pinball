class_name PlayfieldExitCheck
extends RefCounted
## Playfield の壁がない辺と境界外接矩形＋フリッパー可動域から退出・領域外逸脱を判定する。

const OUT_OF_BOUNDS_MARGIN: float = 120.0
const FLIPPER_COVER_TOLERANCE: float = 2.0

var _bounds: Rect2
var _exit_edges: Array[OpenEdge] = []


## 構築済みの Playfield からフリッパーに覆われていない退出辺と許容領域矩形を確定する。
func setup(field: Playfield) -> void:
	var flippers: Array[Flipper] = []
	for element in field.get_elements():
		var flipper := element as Flipper
		if flipper != null:
			flippers.append(flipper)

	_exit_edges.clear()
	for edge in field.get_open_edges():
		if not _is_covered_by_flipper(edge, flippers):
			_exit_edges.append(edge)

	var boundary_bounds := field.get_boundary_bounds()
	if not boundary_bounds.has_area() and field.get_interior_polygon().is_empty():
		_bounds = Rect2()
		return

	var combined := boundary_bounds
	for flipper in flippers:
		combined = combined.merge(flipper.get_motion_bounds())
	_bounds = combined.grow(OUT_OF_BOUNDS_MARGIN)


## 線分 start -> end が退出対象の壁がない辺を内側から外側へ通過したかを判定する。
func crosses_open_edge(start: Vector2, end: Vector2) -> bool:
	for edge in _exit_edges:
		var before := (start - edge.start).dot(edge.outward_normal)
		var after := (end - edge.start).dot(edge.outward_normal)
		if before > 0.0 or after <= 0.0:
			continue
		var point := start.lerp(end, -before / (after - before))
		var along := (point - edge.start).dot(edge.end - edge.start)
		if along >= 0.0 and along <= edge.start.distance_squared_to(edge.end):
			return true
	return false


## Ball の経由点列のいずれかの区間が退出対象の壁がない辺を通過したかを判定する。
func crosses_any_waypoint(waypoints: Array[BallWaypoint]) -> bool:
	for index in range(waypoints.size() - 1):
		if crosses_open_edge(waypoints[index].position, waypoints[index + 1].position):
			return true
	return false


## 指定したワールド座標が許容外接矩形の外へ逸脱しているかを判定する。
func is_out_of_bounds(center: Vector2) -> bool:
	return _bounds.has_area() and center != center.clamp(_bounds.position, _bounds.end)


static func _is_covered_by_flipper(edge: OpenEdge, flippers: Array[Flipper]) -> bool:
	var midpoint := (edge.start + edge.end) * 0.5
	for flipper in flippers:
		if flipper.overlaps_rest_pose(midpoint, FLIPPER_COVER_TOLERANCE):
			return true
	return false
