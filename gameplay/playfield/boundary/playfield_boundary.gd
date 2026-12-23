@tool
extends "res://gameplay/playfield/walls/wall.gd"

signal area_changed

const Contour = preload("res://gameplay/playfield/boundary/boundary_contour.gd")
const Symmetry = preload("res://gameplay/playfield/playfield_symmetry.gd")
const Flipper = preload("res://gameplay/playfield/flippers/flipper.gd")

var flippers: Dictionary[int, Flipper]
var problem := ""
var contour: Contour
var _source: Outline
var _wall_line: PackedVector2Array
var _coefficients: PackedFloat64Array
var _field: Playfield
var _owners: Dictionary[int, float]
var _area: PackedVector2Array
var _mirror_valid := true
var _candidate: Outline
var _prepared: Contour


func _init() -> void:
	closed = true


func _always_closed() -> bool:
	return true


func _enter_tree() -> void:
	_field = get_playfield()
	if _field:
		_field.register_boundary(self)
		_field.boundaries_changed.connect(_refresh)
	set_notify_transform(true)
	# 初回と request_ready() 後は Wall._ready() が構築する。通常の再追加ではここで復元する。
	if is_node_ready():
		_rebuild()


func _exit_tree() -> void:
	if _field:
		_field.boundaries_changed.disconnect(_refresh)
		_field.unregister_boundary(self)
		_field = null
	_clear_collision()
	_area.clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and is_node_ready() and is_inside_tree():
		refresh_validity()


func refresh_validity() -> void:
	_mirror_valid = _check_mirror()
	if is_inside_tree() and _problem() != problem:
		_refresh()
		edited.emit()


func _restitution_changed() -> void:
	if is_inside_tree():
		_refresh()


func _prepare_collision() -> void:
	# 生成物はこの StaticBody2D の ShapeOwner に集約する。
	pass


## 編集で検証した輪郭を、そのまま確定・プレビューの衝突生成に使う。
func prepare(shape: Outline) -> String:
	_candidate = shape.copy() if shape else null
	_prepared = Contour.new(shape, contour)
	return _prepared.error


func _rebuild() -> void:
	if not is_inside_tree():
		return
	_mirror_valid = _check_mirror()
	if outline and _candidate and _candidate.matches(outline):
		contour = _prepared
	else:
		contour = Contour.new(outline, contour)
	_candidate = null
	_prepared = null
	line = contour.line
	_refresh()


func mirror_readable() -> bool:
	return _mirror_valid


func apply_shape(shape: Outline, half: Variant) -> void:
	set_meta(Symmetry.HALF, half)
	if outline == shape:
		refresh_validity()
		edited.emit()
	else:
		outline = shape


func _check_mirror() -> bool:
	var half: Variant = get_meta(Symmetry.HALF, {})
	var source: Outline
	if half is Dictionary:
		source = half.get("outline") as Outline if half.get("outline") is Outline else null
	if _source != source:
		if _source:
			_source.changed.disconnect(refresh_validity)
		_source = source
		if source:
			source.changed.connect(refresh_validity)
	if not has_meta(Symmetry.HALF):
		return true
	if not source or not outline or not half.has_all(["begin", "end", "first", "last"]):
		return false
	if (
		not half.first is bool
		or not half.last is bool
		or not Contour.data_error(source, 2).is_empty()
	):
		return false
	if half.has("begin_section") and not half.begin_section is Dictionary:
		return false
	if (
		not half.first
		and (
			not half.get("begin_section") is Dictionary or not half.begin_section.get("kind") is int
		)
	):
		return false
	for key in ["begin", "end"]:
		var bulge: Variant = half[key]
		if typeof(bulge) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(bulge) or absf(bulge) > 1:
			return false
	if (
		(half.first and absf(source.points[0].x) > Symmetry.AXIS_EPSILON)
		or (half.last and absf(source.points[-1].x) > Symmetry.AXIS_EPSILON)
	):
		return false
	if not Symmetry.valid_half(half, true, Transform2D.IDENTITY):
		return false
	var expected := Symmetry.compose(half, true, Transform2D.IDENTITY)
	return _matches(expected)


func _matches(expected: Outline) -> bool:
	var n := expected.points.size()
	if (
		outline.points.size() != n
		or outline.radii.size() != n
		or outline.bulges.size() != n
		or outline.sections.size() != n
	):
		return false
	for i in n:
		if (
			expected.points[i].distance_to(outline.points[i]) > Contour.EPSILON
			or not is_equal_approx(expected.radii[i], outline.radii[i])
			or not is_equal_approx(expected.bulges[i], outline.bulges[i])
			or not _same_settings(expected.sections[i], outline.sections[i])
		):
			return false
	return true


func _same_settings(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for key in a:
		if not b.has(key):
			return false
		if a[key] is float and b[key] is float:
			if not is_equal_approx(a[key], b[key]):
				return false
		elif a[key] is Dictionary and b[key] is Dictionary and key == "flipper":
			if not _same_settings(a[key], b[key]):
				return false
		elif a[key] != b[key]:
			return false
	return true


func _problem() -> String:
	if not _field or get_parent() != _field:
		return "Boundary は Playfield の直下に置く"
	if _field.get_boundary() != self:
		return "Boundary が複数ある。1つだけ残す"
	if top_level or not transform.is_equal_approx(Transform2D.IDENTITY):
		return "Boundary の Reset Transformする"
	var basis := _field.global_transform
	if (
		not basis.is_finite()
		or not basis.x.is_normalized()
		or not basis.y.is_equal_approx(Vector2(-basis.x.y, basis.x.x))
	):
		return "Playfield または親の拡大縮小・せん断を修正する"
	if not is_finite(restitution) or restitution < 0 or restitution > 1:
		return "基本反発係数が不正"
	if not _mirror_valid:
		return "内部ミラーの編集元と外周の対応が不正"
	if not contour:
		return "外周が未設定"
	return contour.error


func _refresh() -> void:
	if not contour:
		return
	problem = _problem()
	if problem.is_empty():
		if _wall_line != line:
			_area = line.slice(0, line.size() - 1)
		_build_collision()
	else:
		_clear_collision()
		_area = PackedVector2Array()
	_sync_flippers()
	queue_redraw()
	if Engine.is_editor_hint():
		update_configuration_warnings()
	area_changed.emit()


func _sync_flippers() -> void:
	for i in flippers.keys():
		if (
			not problem.is_empty()
			or i >= outline.sections.size()
			or outline.kind(i) != Outline.Kind.FLIPPER
		):
			flippers[i].free()
			flippers.erase(i)
	if not problem.is_empty():
		return
	for i in outline.sections.size():
		if outline.kind(i) != Outline.Kind.FLIPPER:
			continue
		var settings: Dictionary = outline.sections[i].flipper
		var a := outline.points[i]
		var b := outline.points[(i + 1) % outline.points.size()]
		var reverse: bool = settings.root_at_end
		var item := flippers.get(i) as Flipper
		if not item:
			item = Flipper.new()
			flippers[i] = item
		item.configure(
			b if reverse else a, a if reverse else b, contour.clockwise != reverse, settings
		)
		if not item.get_parent():
			add_child(item, false, Node.INTERNAL_MODE_BACK)


func _clear_collision() -> void:
	_wall_line = PackedVector2Array()
	_coefficients = PackedFloat64Array()
	for id in _owners:
		remove_shape_owner(id)
	_owners.clear()


func _build_collision() -> void:
	var values := PackedFloat64Array()
	for section in outline.sections:
		values.append(
			section.get("restitution", restitution) if section.kind == Outline.Kind.WALL else -1.0
		)
	if _wall_line == line and _coefficients == values:
		return
	_clear_collision()
	_wall_line = line
	_coefficients = values
	var groups: Dictionary[float, PackedVector2Array]
	for i in contour.sources.size():
		var edge := contour.sources[i]
		if outline.kind(edge) != Outline.Kind.WALL:
			continue
		var coefficient := values[edge]
		if not groups.has(coefficient):
			groups[coefficient] = PackedVector2Array()
		groups[coefficient].append(line[i])
		groups[coefficient].append(line[i + 1])
	for coefficient in groups:
		var shape := ConcavePolygonShape2D.new()
		shape.segments = groups[coefficient]
		var id := create_shape_owner(self)
		shape_owner_add_shape(id, shape)
		_owners[id] = coefficient


func restitution_for_shape(index: int) -> float:
	if index < 0 or not _problem().is_empty():
		return -1.0
	for id in _owners:
		if shape_owner_get_shape_index(id, 0) == index:
			return _owners[id]
	return -1.0


func on_ball_contact(
	ball: Ball,
	normal: Vector2,
	_point: Vector2,
	_incoming_speed: float,
	shape_index: int,
) -> void:
	var boundary_restitution := restitution_for_shape(shape_index)
	(
		ball
		. bounce(
			normal,
			boundary_restitution if boundary_restitution >= 0.0 else DEFAULT_RESTITUTION,
		)
	)


func play_area() -> PackedVector2Array:
	return _area.duplicate() if _problem().is_empty() else PackedVector2Array()


## 本番盤面で使う直線の通路。端点と外向き法線はワールド座標で返す。
func passage() -> Dictionary:
	if not _problem().is_empty():
		return {}
	for i in outline.sections.size():
		if outline.kind(i) != Outline.Kind.PASSAGE or outline.bulges[i] != 0.0:
			continue
		var a := to_global(outline.points[i])
		var b := to_global(outline.points[(i + 1) % outline.points.size()])
		var normal := (b - a).orthogonal().normalized()
		return {"a": a, "b": b, "normal": normal if contour.clockwise else -normal}
	return {}


func contains_point(point: Vector2) -> bool:
	return _problem().is_empty() and Geometry2D.is_point_in_polygon(point, _area)


func section_for_segment(index: int) -> int:
	if not _problem().is_empty() or index < 0 or index >= contour.sources.size():
		return -1
	return contour.sources[index]


func _get_configuration_warnings() -> PackedStringArray:
	return PackedStringArray([problem]) if not problem.is_empty() else PackedStringArray()


func _draw() -> void:
	if not problem.is_empty() or not contour:
		return
	if not Engine.is_editor_hint() and get_tree().debug_collisions_hint:
		for id in _owners:
			var shape := shape_owner_get_shape(id, 0) as ConcavePolygonShape2D
			draw_multiline(shape.segments, Color("#66dff0"), line_width + 2.0)
	if Engine.is_editor_hint() and editor_outline:
		return
	for i in contour.sources.size():
		if outline.kind(contour.sources[i]) == Outline.Kind.WALL:
			draw_line(line[i], line[i + 1], line_color, line_width, true)
