class_name EnemyRoutes
extends Node
## 本体の半径ごとにナビゲーションマップを用意する。フリッパーは動く物理障害物として扱う。

const Boundary = preload("res://gameplay/playfield/boundary/playfield_boundary.gd")
const Wall = preload("res://gameplay/playfield/walls/wall.gd")
const Bumper = preload("res://gameplay/playfield/bumpers/bumper.gd")

var revision: int = 0
var exit_target: Vector2
var area: PackedVector2Array
var passage: Dictionary
var _field: Playfield
var _boundary: Boundary
var _maps: Dictionary[float, RID] = {}
var _regions: Dictionary[float, RID] = {}
var _layout_revision: int = -1
var _field_transform: Transform2D = Transform2D.IDENTITY
var _has_snapshot: bool = false


func _exit_tree() -> void:
	_clear_maps()


func setup(field: Playfield) -> void:
	_field = field
	refresh()


func refresh() -> void:
	var boundary := _field.get_boundary() as Boundary
	var layout_changed := (
		not _has_snapshot
		or _layout_revision != _field.layout_revision
		or _field_transform != _field.global_transform
		or boundary != _boundary
	)
	if not layout_changed:
		return
	if boundary != _boundary:
		if is_instance_valid(_boundary):
			_boundary.area_changed.disconnect(_update_area)
		_boundary = boundary
		if boundary:
			boundary.area_changed.connect(_update_area)
	_update_area()
	_layout_revision = _field.layout_revision
	_field_transform = _field.global_transform
	_has_snapshot = true
	_invalidate()


func _update_area() -> void:
	area = PackedVector2Array()
	passage = {}
	exit_target = Vector2.ZERO
	if not _boundary:
		return
	area = _boundary.global_transform * _boundary.play_area()
	passage = _boundary.passage()
	if not passage.is_empty():
		exit_target = (passage.a + passage.b) * 0.5 + passage.normal * 96.0


func prepare(radius: float) -> void:
	if _maps.has(radius):
		return
	var navigation := NavigationPolygon.new()
	navigation.cell_size = 3.0
	navigation.agent_radius = radius + 1.5
	var geometry := NavigationMeshSourceGeometryData2D.new()
	if passage.is_empty() or passage.a.distance_to(passage.b) <= 2.0 * navigation.agent_radius:
		return
	var extension: Vector2 = passage.normal * 192.0
	geometry.add_traversable_outline(area)
	(
		geometry
		. add_traversable_outline(
			PackedVector2Array(
				[
					passage.a,
					passage.b,
					passage.b + extension,
					passage.a + extension,
				]
			)
		)
	)
	for node in _field.get_bumpers():
		var bumper := node as Bumper
		if bumper == null:
			continue
		var points := PackedVector2Array()
		for index in 48:
			var offset: Vector2 = Vector2.RIGHT.rotated(TAU * index / 48.0) * bumper.radius
			points.append(bumper.to_global(offset))
		geometry.add_obstruction_outline(points)
	for node in _field.get_walls():
		var wall := node as Wall
		if wall == null or wall == _boundary:
			continue
		var line: PackedVector2Array = wall.global_transform * wall.line
		for i in range(1, line.size()):
			var a := line[i - 1]
			var b := line[i]
			if a.is_equal_approx(b):
				continue
			var side := a.direction_to(b).orthogonal() * 0.5
			geometry.add_obstruction_outline(
				PackedVector2Array([a + side, b + side, b - side, a - side])
			)
	NavigationServer2D.bake_from_source_geometry_data(navigation, geometry)
	var map := NavigationServer2D.map_create()
	NavigationServer2D.map_set_cell_size(map, 3.0)
	NavigationServer2D.map_set_active(map, true)
	var region := NavigationServer2D.region_create()
	NavigationServer2D.region_set_navigation_polygon(region, navigation)
	NavigationServer2D.region_set_map(region, map)
	_maps[radius] = map
	_regions[radius] = region


func path_from(point: Vector2, radius: float) -> PackedVector2Array:
	prepare(radius)
	if not _maps.has(radius):
		return PackedVector2Array()
	var map: RID = _maps[radius]
	if NavigationServer2D.map_get_iteration_id(map) == 0:
		return PackedVector2Array()
	var target := exit_target
	var path := NavigationServer2D.map_get_path(map, point, target, true)
	if path.is_empty() or path[path.size() - 1].distance_to(target) > 6.0:
		return PackedVector2Array()
	return path


## 出現位置はナビゲーションメッシュ上に置く。移動中の敵は、外に押し出されるとメッシュ上に戻る必要がある場合がある。
func is_spawn_point(point: Vector2, radius: float) -> bool:
	var path := path_from(point, radius)
	return not path.is_empty() and path[0].distance_to(point) <= 3.0


func _invalidate() -> void:
	var radii := _maps.keys()
	_clear_maps()
	revision += 1
	for radius: float in radii:
		prepare(radius)


func _clear_maps() -> void:
	for region: RID in _regions.values():
		NavigationServer2D.free_rid(region)
	for map: RID in _maps.values():
		NavigationServer2D.free_rid(map)
	_regions.clear()
	_maps.clear()
