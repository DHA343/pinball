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
	# 初回と request_ready() 後は Wall._ready() が構築する。通常の再追加ではここで復元する。
	if is_node_ready():
		_rebuild()


func _exit_tree() -> void:
	if _source and _source.changed.is_connected(refresh_validity):
		_source.changed.disconnect(refresh_validity)
	_source = null
	if _field:
		_field.boundaries_changed.disconnect(_refresh)
		_field.unregister_boundary(self)
		_field = null
	_clear_collision()
	_area.clear()


func _notification(what: int) -> void:
	if (
		Engine.is_editor_hint()
		and what == NOTIFICATION_TRANSFORM_CHANGED
		and is_node_ready()
		and is_inside_tree()
	):
		_refresh_validity(false)


func refresh_validity() -> void:
	_refresh_validity(true)


func _refresh_validity(emit_edited: bool) -> void:
	_mirror_valid = _check_mirror()
	if is_inside_tree() and _problem() != problem:
		_refresh()
		if emit_edited:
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
	if not Engine.is_editor_hint():
		return true
	var half: Variant = get_meta(Symmetry.HALF, null)
	var source := Symmetry.half_outline(half)
	if _source != source:
		if _source and _source.changed.is_connected(refresh_validity):
			_source.changed.disconnect(refresh_validity)
		_source = source
		if source:
			source.changed.connect(refresh_validity)
	if not has_meta(Symmetry.HALF):
		return true
	return Symmetry.valid_boundary_mirror(half, outline)


func _problem() -> String:
	if not _field or get_parent() != _field:
		return "Boundary は Playfield の直下に置く"
	if _field.get_boundary() != self:
		return "Boundary が複数ある。1つだけ残す"
	if top_level or not transform.is_equal_approx(Transform2D.IDENTITY):
		return "Boundary の Transform をリセットする"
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
			var removed: Flipper = flippers[i]
			flippers.erase(i)
			if removed.get_parent() == self:
				remove_child(removed)
			removed.queue_free()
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
	if index < 0 or not problem.is_empty():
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
	return _area.duplicate() if is_inside_tree() and problem.is_empty() else PackedVector2Array()


## 本番盤面で使う直線の通路。端点と外向き法線はワールド座標で返す。
func passage() -> Dictionary:
	if not is_inside_tree() or not problem.is_empty() or not contour or not outline:
		return {}
	for i in outline.sections.size():
		if (
			outline.kind(i) != Outline.Kind.PASSAGE
			or absf(outline.bulges[i]) >= Outline.ARC_EPSILON
		):
			continue
		var a := to_global(outline.points[i])
		var b := to_global(outline.points[(i + 1) % outline.points.size()])
		var normal := (b - a).orthogonal().normalized()
		return {"a": a, "b": b, "normal": normal if contour.clockwise else -normal}
	return {}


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
