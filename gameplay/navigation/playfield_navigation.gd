class_name PlayfieldNavigation
extends Node

const CELL_SIZE: float = 3.0
const AGENT_CLEARANCE: float = 1.5
const RADIUS_BUCKET_STEP: float = 3.0
const LANE_ENTRY_OVERLAP: float = 4.0
const TARGET_REACH_TOLERANCE: float = 6.0
const POINT_SNAP_TOLERANCE: float = 3.0
const CIRCLE_OBSTACLE_SEGMENTS: int = 32

var revision: int = 0

var _interior_polygons: Array[PackedVector2Array] = []
var _lanes: Array[LaneSnapshot] = []
var _obstacle_polygons: Array[PackedVector2Array] = []
var _maps: Dictionary[int, RID] = {}
var _regions: Dictionary[int, RID] = {}


func _exit_tree() -> void:
	_clear_maps()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_clear_maps()


func setup(field: Playfield) -> void:
	_clear_maps()
	revision += 1
	_interior_polygons = field.get_interior_polygons()
	_lanes.clear()
	_obstacle_polygons.clear()

	for element in field.get_elements():
		if element is Lane:
			var lane := element as Lane
			_lanes.append(LaneSnapshot.new(lane.global_transform, lane.width, lane.length))
		elif element is not Boundary:
			_collect_element_obstacles(element)


func prepare(radius: float) -> void:
	if _interior_polygons.is_empty():
		return
	var bucket := _radius_bucket(radius)
	if _maps.has(bucket):
		return

	var bucket_radius := float(bucket) * RADIUS_BUCKET_STEP
	var navigation := NavigationPolygon.new()
	navigation.cell_size = CELL_SIZE
	navigation.agent_radius = bucket_radius + AGENT_CLEARANCE

	var geometry := NavigationMeshSourceGeometryData2D.new()
	for polygon in _interior_polygons:
		geometry.add_traversable_outline(polygon)

	for lane in _lanes:
		if lane.width <= 2.0 * navigation.agent_radius:
			continue
		var half := lane.width * 0.5
		# 出口側には壁がないため、NavigationPolygon の内側収縮分を延長して通路終端まで到達可能にする。
		var exit_y := lane.length + navigation.agent_radius
		var local_poly := PackedVector2Array(
			[
				Vector2(-half, -LANE_ENTRY_OVERLAP),
				Vector2(half, -LANE_ENTRY_OVERLAP),
				Vector2(half, exit_y),
				Vector2(-half, exit_y),
			]
		)
		var world_poly := PlayfieldGeometry.normalize_clockwise(lane.transform * local_poly)
		geometry.add_traversable_outline(world_poly)

	for polygon in _obstacle_polygons:
		geometry.add_obstruction_outline(polygon)

	NavigationServer2D.bake_from_source_geometry_data(navigation, geometry)
	if navigation.get_polygon_count() == 0:
		_maps[bucket] = RID()
		return
	var map := NavigationServer2D.map_create()
	NavigationServer2D.map_set_cell_size(map, CELL_SIZE)
	NavigationServer2D.map_set_active(map, true)
	var region := NavigationServer2D.region_create()
	NavigationServer2D.region_set_navigation_polygon(region, navigation)
	NavigationServer2D.region_set_map(region, map)
	_maps[bucket] = map
	_regions[bucket] = region


func prepare_radii(radii: Array[float]) -> void:
	for radius: float in radii:
		prepare(radius)


func is_ready_for(radius: float) -> bool:
	return _get_ready_map(radius).is_valid()


func find_path(
	from: Vector2,
	to: Vector2,
	radius: float,
	require_target_reach: bool = true,
) -> PackedVector2Array:
	var map := _get_ready_map(radius)
	if not map.is_valid():
		return PackedVector2Array()
	var path := NavigationServer2D.map_get_path(map, from, to, true)
	if path.is_empty():
		return PackedVector2Array()
	if require_target_reach and path[path.size() - 1].distance_to(to) > TARGET_REACH_TOLERANCE:
		return PackedVector2Array()
	return path


func is_walkable(point: Vector2, radius: float) -> bool:
	var map := _get_ready_map(radius)
	if not map.is_valid():
		return false
	if not NavigationServer2D.map_get_closest_point_owner(map, point).is_valid():
		return false
	var closest := NavigationServer2D.map_get_closest_point(map, point)
	return closest.distance_to(point) <= POINT_SNAP_TOLERANCE


func can_reach(from: Vector2, to: Vector2, radius: float) -> bool:
	var path := find_path(from, to, radius, true)
	return not path.is_empty() and path[0].distance_to(from) <= POINT_SNAP_TOLERANCE


func _get_ready_map(radius: float) -> RID:
	var bucket := _radius_bucket(radius)
	if not _maps.has(bucket):
		return RID()
	var map: RID = _maps[bucket]
	if not map.is_valid() or NavigationServer2D.map_get_iteration_id(map) == 0:
		return RID()
	return map


func _radius_bucket(radius: float) -> int:
	return maxi(1, ceili(maxf(radius, PlayfieldGeometry.EPSILON) / RADIUS_BUCKET_STEP))


func _collect_element_obstacles(element: PlayfieldElement) -> void:
	# 静的障害物（ContactBody を持つ Block・Bumper 等）の衝突形状から障害物アウトラインを抽出する。
	var body := element.get_contact_body()
	if body == null:
		return

	for owner_id in body.get_shape_owners():
		if body.is_shape_owner_disabled(owner_id):
			continue
		var shape_xform := body.global_transform * body.shape_owner_get_transform(owner_id)
		for shape_idx in body.shape_owner_get_shape_count(owner_id):
			var shape := body.shape_owner_get_shape(owner_id, shape_idx)
			if shape is ConvexPolygonShape2D:
				var points := (shape as ConvexPolygonShape2D).points
				if points.size() >= 3:
					var world_poly: PackedVector2Array = shape_xform * points
					_obstacle_polygons.append(PlayfieldGeometry.normalize_clockwise(world_poly))
			elif shape is CircleShape2D:
				var circle_radius := (shape as CircleShape2D).radius
				if circle_radius > PlayfieldGeometry.EPSILON:
					var world_poly := PackedVector2Array()
					world_poly.resize(CIRCLE_OBSTACLE_SEGMENTS)
					for i in CIRCLE_OBSTACLE_SEGMENTS:
						var angle := TAU * float(i) / float(CIRCLE_OBSTACLE_SEGMENTS)
						world_poly[i] = shape_xform * (Vector2.RIGHT.rotated(angle) * circle_radius)
					_obstacle_polygons.append(PlayfieldGeometry.normalize_clockwise(world_poly))


func _clear_maps() -> void:
	for region: RID in _regions.values():
		NavigationServer2D.free_rid(region)
	for map: RID in _maps.values():
		if map.is_valid():
			NavigationServer2D.free_rid(map)
	_regions.clear()
	_maps.clear()


class LaneSnapshot:
	var transform: Transform2D
	var width: float
	var length: float

	func _init(world_transform: Transform2D, lane_width: float, lane_length: float) -> void:
		transform = world_transform
		width = lane_width
		length = lane_length
