class_name EnemyRoutes
extends Node
## Playfield の公開空間データと盤面要素の衝突形状から半径ごとのナビゲーションマップを構築する。

const CELL_SIZE: float = 3.0
const AGENT_CLEARANCE: float = 1.5
const EXIT_EXTENSION_DISTANCE: float = 192.0
const EXIT_TARGET_DISTANCE: float = 96.0
const TARGET_REACH_TOLERANCE: float = 6.0
const SPAWN_SNAP_TOLERANCE: float = 3.0
const CIRCLE_OBSTACLE_SEGMENTS: int = 32

var revision: int = 0
var has_exit: bool = false
var exit_target: Vector2 = Vector2.ZERO

var _interior_polygons: Array[PackedVector2Array] = []
var _drains: Array[Drain] = []
var _obstacle_polygons: Array[PackedVector2Array] = []
var _maps: Dictionary[float, RID] = {}
var _regions: Dictionary[float, RID] = {}


func _exit_tree() -> void:
	_clear_maps()


## 構築済みの Playfield から内側ポリゴン群・Drain・静的障害物ポリゴン群を取り込む。
func setup(field: Playfield) -> void:
	_clear_maps()
	revision += 1
	_interior_polygons = field.get_interior_polygons()
	_drains.clear()
	_obstacle_polygons.clear()

	for element in field.get_elements():
		if element is Drain:
			_drains.append(element as Drain)
		elif element is not Boundary:
			_collect_element_obstacles(element)

	_compute_exit_target()


## 指定した敵半径用のナビゲーションマップが未構築であればベイクして登録する。
func prepare(radius: float) -> void:
	if _maps.has(radius) or _interior_polygons.is_empty():
		return

	var navigation := NavigationPolygon.new()
	navigation.cell_size = CELL_SIZE
	navigation.agent_radius = radius + AGENT_CLEARANCE

	var geometry := NavigationMeshSourceGeometryData2D.new()
	var traversable_count := 0
	for polygon in _interior_polygons:
		if polygon.size() >= 3:
			geometry.add_traversable_outline(polygon)
			traversable_count += 1
	if traversable_count == 0:
		return

	if not _drains.is_empty():
		var passable_drain_count := 0
		for drain in _drains:
			if not is_instance_valid(drain) or not drain.is_valid():
				continue
			var seg := drain.get_world_segment()
			if seg[0].distance_to(seg[1]) <= 2.0 * navigation.agent_radius:
				continue
			passable_drain_count += 1
			var extension := drain.get_world_outward_normal() * EXIT_EXTENSION_DISTANCE
			(
				geometry
				. add_traversable_outline(
					PackedVector2Array(
						[
							seg[0],
							seg[1],
							seg[1] + extension,
							seg[0] + extension,
						]
					)
				)
			)
		if passable_drain_count == 0:
			return

	for polygon in _obstacle_polygons:
		if polygon.size() >= 3:
			geometry.add_obstruction_outline(polygon)

	NavigationServer2D.bake_from_source_geometry_data(navigation, geometry)
	var map := NavigationServer2D.map_create()
	NavigationServer2D.map_set_cell_size(map, CELL_SIZE)
	NavigationServer2D.map_set_active(map, true)
	var region := NavigationServer2D.region_create()
	NavigationServer2D.region_set_navigation_polygon(region, navigation)
	NavigationServer2D.region_set_map(region, map)
	_maps[radius] = map
	_regions[radius] = region


## 指定座標から出口目標への経路頂点列を返す。出口がない場合や到達不能時は空配列を返す。
func path_from(point: Vector2, radius: float) -> PackedVector2Array:
	if not has_exit:
		return PackedVector2Array()
	prepare(radius)
	if not _maps.has(radius):
		return PackedVector2Array()
	var map: RID = _maps[radius]
	if NavigationServer2D.map_get_iteration_id(map) == 0:
		return PackedVector2Array()
	var path := NavigationServer2D.map_get_path(map, point, exit_target, true)
	if path.is_empty() or path[path.size() - 1].distance_to(exit_target) > TARGET_REACH_TOLERANCE:
		return PackedVector2Array()
	return path


## 指定座標がナビゲーションメッシュ上の有効な出現位置であるかを返す。
func is_spawn_point(point: Vector2, radius: float) -> bool:
	prepare(radius)
	if not _maps.has(radius):
		return false
	if has_exit:
		var path := path_from(point, radius)
		return not path.is_empty() and path[0].distance_to(point) <= SPAWN_SNAP_TOLERANCE
	var map: RID = _maps[radius]
	if NavigationServer2D.map_get_iteration_id(map) == 0:
		return false
	var closest := NavigationServer2D.map_get_closest_point(map, point)
	return closest.distance_to(point) <= SPAWN_SNAP_TOLERANCE


func _collect_element_obstacles(element: PlayfieldElement) -> void:
	# 静的障害物（ContactBody を持つ Block・Bumper 等）の衝突形状から障害物アウトラインを抽出する。
	var body := element.get_node_or_null("Body") as ContactBody
	if not is_instance_valid(body):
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


func _compute_exit_target() -> void:
	has_exit = false
	exit_target = Vector2.ZERO
	if _drains.is_empty():
		return

	var avg_normal := Vector2.ZERO
	for drain in _drains:
		avg_normal += drain.get_world_outward_normal()
	if avg_normal.is_zero_approx():
		avg_normal = _drains[0].get_world_outward_normal()
	else:
		avg_normal = avg_normal.normalized()

	var primary_drain := _drains[0]
	var best_projection := -INF
	for drain in _drains:
		var seg := drain.get_world_segment()
		var midpoint := (seg[0] + seg[1]) * 0.5
		var projection := midpoint.dot(avg_normal)
		if projection > best_projection:
			best_projection = projection
			primary_drain = drain

	var primary_seg := primary_drain.get_world_segment()
	has_exit = true
	exit_target = (
		(primary_seg[0] + primary_seg[1]) * 0.5
		+ primary_drain.get_world_outward_normal() * EXIT_TARGET_DISTANCE
	)


func _clear_maps() -> void:
	for region: RID in _regions.values():
		NavigationServer2D.free_rid(region)
	for map: RID in _maps.values():
		NavigationServer2D.free_rid(map)
	_regions.clear()
	_maps.clear()
