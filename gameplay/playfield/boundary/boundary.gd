@tool
class_name Boundary
extends PlayfieldElement
## 閉じた輪郭から連続壁の衝突形状・盤面内側領域・壁がない辺を構築する境界要素。

signal geometry_changed

@export var default_surface: PlayfieldSurface:
	set(value):
		if default_surface == value:
			return
		default_surface = value
		if Engine.is_editor_hint() and is_node_ready():
			_watch_resources()
			_rebuild(false)

@export var vertices: Array[BoundaryVertex] = []:
	set(value):
		vertices = value
		if Engine.is_editor_hint() and is_node_ready():
			_watch_resources()
			_rebuild(false)

var _fatal_error: String = ""
var _warning_message: String = ""
var _built_valid: bool = false
var _interior_polygon: PackedVector2Array
var _bounds: Rect2
var _open_edges: Array[OpenEdge] = []
var _wall_polylines: Array[PackedVector2Array] = []
var _straight_edges: Array[PlayfieldGeometry.StraightEdge] = []
var _owner_surfaces: Dictionary[int, PlayfieldSurface] = {}
var _watched_resources: Array[Resource] = []


func _ready() -> void:
	if Engine.is_editor_hint():
		set_notify_local_transform(true)
		set_notify_transform(true)
		_watch_resources()
		_rebuild(false)


func _exit_tree() -> void:
	_unwatch_resources()
	_clear_generated()


func _notification(what: int) -> void:
	if (
		Engine.is_editor_hint()
		and is_node_ready()
		and is_inside_tree()
		and (what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED or what == NOTIFICATION_TRANSFORM_CHANGED)
	):
		_rebuild(false)


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if not _fatal_error.is_empty():
		warnings.append(_fatal_error)
	elif not _warning_message.is_empty():
		warnings.append(_warning_message)
	return warnings


## 幾何検証を実行し、衝突形状・空間データ・描画用データを構築する。
func build() -> void:
	if Engine.is_editor_hint():
		_watch_resources()
	_rebuild(not Engine.is_editor_hint())


## 致命的な幾何エラーがなく有効に構築されているかを返す。
func is_valid() -> bool:
	return _built_valid


## ボール接触時に該当 ShapeOwner の表面設定を引いて反発を適用する。
func on_ball_contact(
	ball: Ball,
	_point: Vector2,
	normal: Vector2,
	_incoming_velocity: Vector2,
	shape_index: int,
) -> void:
	if not _built_valid:
		return
	var owner_id := shape_find_owner(shape_index)
	var surface: PlayfieldSurface = _owner_surfaces.get(owner_id, default_surface)
	if surface != null:
		surface.apply_to_ball(ball, normal)


## ローカル座標系の盤面内側ポリゴンを返す。
func get_interior_polygon() -> PackedVector2Array:
	return _interior_polygon.duplicate()


## ローカル座標系の境界外接矩形を返す。
func get_bounds() -> Rect2:
	return _bounds


## ローカル座標系の壁がない辺一覧を返す。
func get_open_edges() -> Array[OpenEdge]:
	var copy: Array[OpenEdge] = []
	for edge in _open_edges:
		copy.append(OpenEdge.new(edge.start, edge.end, edge.outward_normal))
	return copy


## Visual やガイド描画が参照する、壁あり区間の連続ポリライン配列を返す。
func get_wall_polylines() -> Array[PackedVector2Array]:
	var copy: Array[PackedVector2Array] = []
	for line in _wall_polylines:
		copy.append(line.duplicate())
	return copy


## フリッパー壁接続スナップ等が参照する、構築済みの直線壁辺一覧を返す。
func get_straight_edges() -> Array[PlayfieldGeometry.StraightEdge]:
	return _straight_edges.duplicate()


## 指定した辺の実効表面設定リソースを返す。
func get_effective_surface(edge_index: int) -> PlayfieldSurface:
	if edge_index < 0 or edge_index >= vertices.size() or vertices[edge_index] == null:
		return default_surface
	var override_surface := vertices[edge_index].surface
	return override_surface if override_surface != null else default_surface


## 指定した頂点が角丸設定の幾何制約を満たしているかを返す。
func can_round_vertex(vertex_index: int) -> bool:
	var count := vertices.size()
	if count < 3 or vertex_index < 0 or vertex_index >= count:
		return false
	var prev_index := posmod(vertex_index - 1, count)
	var next_index := (vertex_index + 1) % count
	var prev_vertex := vertices[prev_index]
	var curr_vertex := vertices[vertex_index]
	var next_vertex := vertices[next_index]
	if prev_vertex == null or curr_vertex == null or next_vertex == null:
		return false
	if prev_vertex.open or curr_vertex.open:
		return false
	if (
		absf(prev_vertex.bulge) >= PlayfieldGeometry.ARC_EPSILON
		or absf(curr_vertex.bulge) >= PlayfieldGeometry.ARC_EPSILON
	):
		return false
	if get_effective_surface(prev_index) != get_effective_surface(vertex_index):
		return false
	return (
		PlayfieldGeometry
		. has_valid_corner_angle(
			prev_vertex.position,
			curr_vertex.position,
			next_vertex.position,
		)
	)


## 直近の構築で検出された致命エラー文言（正常時は空文字列）を返す。
func get_fatal_error() -> String:
	return _fatal_error


## 直近の構築で検出された非致命警告文言（正常時は空文字列）を返す。
func get_warning_message() -> String:
	return _warning_message


func _on_watched_resource_changed() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	_watch_resources()
	_rebuild(false)


func _watch_resources() -> void:
	_unwatch_resources()
	_connect_resource(default_surface)
	for vertex in vertices:
		if vertex != null:
			_connect_resource(vertex)
			_connect_resource(vertex.surface)


func _connect_resource(resource: Resource) -> void:
	if resource == null or resource in _watched_resources:
		return
	resource.changed.connect(_on_watched_resource_changed)
	_watched_resources.append(resource)


func _unwatch_resources() -> void:
	for resource in _watched_resources:
		if (
			is_instance_valid(resource)
			and resource.changed.is_connected(_on_watched_resource_changed)
		):
			resource.changed.disconnect(_on_watched_resource_changed)
	_watched_resources.clear()


func _clear_generated() -> void:
	for owner_id in get_shape_owners():
		remove_shape_owner(owner_id)
	_owner_surfaces.clear()
	_interior_polygon = PackedVector2Array()
	_bounds = Rect2()
	_open_edges.clear()
	_wall_polylines.clear()
	_straight_edges.clear()
	_built_valid = false


func _rebuild(log_runtime_issues: bool) -> void:
	_clear_generated()
	_fatal_error = _validate_inputs()
	_warning_message = ""

	if _fatal_error.is_empty():
		var count := vertices.size()
		var points := PackedVector2Array()
		var radii := PackedFloat32Array()
		var bulges := PackedFloat32Array()
		var roundable: Array[bool] = []
		points.resize(count)
		radii.resize(count)
		bulges.resize(count)
		roundable.resize(count)

		for i in count:
			var vertex := vertices[i]
			points[i] = vertex.position
			radii[i] = vertex.corner_radius
			bulges[i] = vertex.bulge
			roundable[i] = can_round_vertex(i)

		var tess := PlayfieldGeometry.tessellate_closed(points, radii, bulges, roundable)
		var loop_error := PlayfieldGeometry.validate_closed_loop(tess.loop)
		if not loop_error.is_empty():
			_fatal_error = loop_error
		else:
			if tess.clamped:
				_warning_message = "Adjacent corner radii exceed edge length and were clamped."
			_populate_built_data(points, tess)
			_built_valid = true

	if log_runtime_issues:
		if not _fatal_error.is_empty():
			push_error(_fatal_error)
		elif not _warning_message.is_empty():
			push_warning(_warning_message)

	if Engine.is_editor_hint():
		update_configuration_warnings()
	geometry_changed.emit()


func _validate_inputs() -> String:
	var parent := get_parent()
	if parent is Playfield and (top_level or not transform.is_equal_approx(Transform2D.IDENTITY)):
		return "Local transform under Playfield must be identity."
	if is_inside_tree() and not PlayfieldElement.has_rigid_transform(global_transform):
		return "Non-uniform scale or skew is not allowed."
	if default_surface == null:
		return "Default surface is required."
	if not default_surface.is_valid():
		return "Default surface has invalid values."

	var count := vertices.size()
	if count < 3:
		return "At least 3 vertices are required."

	for i in count:
		var vertex := vertices[i]
		if vertex == null:
			return "Vertex entry cannot be null."
		if (
			not vertex.position.is_finite()
			or not is_finite(vertex.corner_radius)
			or vertex.corner_radius < 0.0
		):
			return "Vertex position or corner radius is invalid."
		if not is_finite(vertex.bulge) or absf(vertex.bulge) > 1.0:
			return "Edge bulge must be between -1.0 and 1.0."
		if vertex.surface != null and not vertex.surface.is_valid():
			return "Override surface has invalid values."
		var next_vertex := vertices[(i + 1) % count]
		if next_vertex == null:
			return "Vertex entry cannot be null."
		if vertex.position.distance_to(next_vertex.position) <= PlayfieldGeometry.EPSILON:
			return "Zero-length edge is not allowed."
		if vertex.open and absf(vertex.bulge) >= PlayfieldGeometry.ARC_EPSILON:
			return "Open edge cannot have non-zero bulge."

	for i in count:
		if vertices[i].corner_radius > 0.0 and not can_round_vertex(i):
			return (
				"Corner rounding is only allowed between straight wall edges "
				+ "sharing the same surface."
			)
	return ""


func _populate_built_data(
	points: PackedVector2Array,
	tess: PlayfieldGeometry.TessellationResult,
) -> void:
	var raw_clockwise := Geometry2D.is_polygon_clockwise(tess.polygon)
	_interior_polygon = PlayfieldGeometry.normalize_clockwise(tess.polygon)
	_bounds = PlayfieldGeometry.compute_bounds(_interior_polygon)

	var count := vertices.size()
	for i in count:
		var vertex := vertices[i]
		var next := (i + 1) % count
		var a := points[i]
		var b := points[next]
		var ortho := (b - a).orthogonal().normalized()
		var outward := ortho if raw_clockwise else -ortho

		if vertex.open:
			_open_edges.append(OpenEdge.new(a, b, outward))
		elif absf(vertex.bulge) < PlayfieldGeometry.ARC_EPSILON:
			var edge_dir := a.direction_to(b)
			var trimmed_start := a + edge_dir * tess.trims[i]
			var trimmed_end := b - edge_dir * tess.trims[next]
			if (trimmed_end - trimmed_start).dot(edge_dir) > PlayfieldGeometry.EPSILON:
				(
					_straight_edges
					. append(
						(
							PlayfieldGeometry
							. StraightEdge
							. new(
								trimmed_start,
								trimmed_end,
								outward,
								i,
								is_zero_approx(vertex.corner_radius),
								is_zero_approx(vertices[next].corner_radius),
							)
						)
					)
				)

	_build_wall_polylines(tess)
	_build_collision_shapes(tess)


func _build_wall_polylines(tess: PlayfieldGeometry.TessellationResult) -> void:
	var segment_count := tess.edge_sources.size()
	if segment_count == 0:
		return

	var first_open := -1
	for k in segment_count:
		if vertices[tess.edge_sources[k]].open:
			first_open = k
			break

	if first_open == -1:
		_wall_polylines.append(tess.loop.duplicate())
		return

	var current := PackedVector2Array()
	for offset in range(1, segment_count + 1):
		var k := (first_open + offset) % segment_count
		var is_wall := not vertices[tess.edge_sources[k]].open
		if is_wall:
			if current.is_empty():
				current.append(tess.loop[k])
			current.append(tess.loop[k + 1])
		elif not current.is_empty():
			_wall_polylines.append(current)
			current = PackedVector2Array()
	if not current.is_empty():
		_wall_polylines.append(current)


func _build_collision_shapes(tess: PlayfieldGeometry.TessellationResult) -> void:
	var surface_order: Array[PlayfieldSurface] = []
	var grouped_segments: Array[PackedVector2Array] = []

	for k in tess.edge_sources.size():
		var edge_index := tess.edge_sources[k]
		if vertices[edge_index].open:
			continue
		var surface := get_effective_surface(edge_index)
		var group_index := surface_order.find(surface)
		if group_index == -1:
			group_index = surface_order.size()
			surface_order.append(surface)
			grouped_segments.append(PackedVector2Array())
		grouped_segments[group_index].append(tess.loop[k])
		grouped_segments[group_index].append(tess.loop[k + 1])

	for group_index in surface_order.size():
		var shape := ConcavePolygonShape2D.new()
		shape.segments = grouped_segments[group_index]
		var owner_id := create_shape_owner(self)
		shape_owner_add_shape(owner_id, shape)
		_owner_surfaces[owner_id] = surface_order[group_index]
