@tool
class_name Boundary
extends PlayfieldElement
## 閉じた輪郭から連続壁の衝突形状と盤面内側領域を構築する境界要素。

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
var _wall_polylines: Array[PackedVector2Array] = []
var _watched_resources: Array[Resource] = []


func _ready() -> void:
	if Engine.is_editor_hint():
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
		and what == NOTIFICATION_TRANSFORM_CHANGED
	):
		update_configuration_warnings()


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if not _fatal_error.is_empty():
		warnings.append(_fatal_error)
	if not _warning_message.is_empty():
		warnings.append(_warning_message)
	if is_inside_tree() and not PlayfieldGeometry.has_rigid_transform(global_transform):
		warnings.append("Scale or skew is not allowed.")
	return warnings


## 幾何検証を実行し、衝突形状・空間データ・描画用データを構築する。
func build() -> void:
	if Engine.is_editor_hint():
		_watch_resources()
	_rebuild(not Engine.is_editor_hint())


## 致命的な幾何エラーや非剛体変換がなく有効に構築されているかを返す。
func is_valid() -> bool:
	if not _built_valid:
		return false
	return not is_inside_tree() or PlayfieldGeometry.has_rigid_transform(global_transform)


## ローカル座標系の盤面内側ポリゴンを返す。
func get_interior_polygon() -> PackedVector2Array:
	return _interior_polygon.duplicate()


## ローカル座標系の境界外接矩形を返す。
func get_bounds() -> Rect2:
	return _bounds


## Visual やガイド描画が参照する、壁あり区間の連続ポリライン配列を返す。
func get_wall_polylines() -> Array[PackedVector2Array]:
	var copy: Array[PackedVector2Array] = []
	for line in _wall_polylines:
		copy.append(line.duplicate())
	return copy


## 未設定または範囲外の場合は default_surface を返す。
func get_effective_surface(edge_index: int) -> PlayfieldSurface:
	if edge_index < 0 or edge_index >= vertices.size() or vertices[edge_index] == null:
		return default_surface
	var override_surface := vertices[edge_index].surface
	return override_surface if override_surface != null else default_surface


## 両隣辺が壁ありの直線かつ同一の surface であり、角丸可能な角度を成すかを返す。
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


func _on_watched_resource_changed() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	_watch_resources()
	_rebuild(false)


func _get_body() -> ContactBody:
	return get_node_or_null("Body") as ContactBody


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
	var body := _get_body()
	if is_instance_valid(body):
		body.clear_shapes()
	_interior_polygon = PackedVector2Array()
	_bounds = Rect2()
	_wall_polylines.clear()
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
			_populate_built_data(tess)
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
	if (
		not Engine.is_editor_hint()
		and is_inside_tree()
		and not PlayfieldGeometry.has_rigid_transform(global_transform)
	):
		return "Scale or skew is not allowed."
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


func _populate_built_data(tess: PlayfieldGeometry.TessellationResult) -> void:
	_interior_polygon = PlayfieldGeometry.normalize_clockwise(tess.polygon)
	_bounds = PlayfieldGeometry.compute_bounds(_interior_polygon)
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
	var body := _get_body()
	if not is_instance_valid(body):
		return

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
		var surface := surface_order[group_index]
		var shape := ConcavePolygonShape2D.new()
		shape.segments = grouped_segments[group_index]
		var response := ContactResponse.new()
		response.mode = ContactResponse.Mode.BOUNCE
		response.restitution = surface.restitution
		response.min_normal_speed = surface.min_normal_speed
		body.register_shape(shape, response)
