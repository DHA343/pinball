@tool
class_name PlayfieldBackground
extends Node2D
## Playfield が公開する内側ポリゴン群と境界外接矩形を参照して盤面内外の背景を描画する。

const OUTSIDE_MARGIN: float = 2400.0

@export var playfield: Playfield:
	set(value):
		if playfield == value:
			return
		playfield = value
		if is_node_ready():
			refresh()

@export_group("Appearance")
@export var checker_material: ShaderMaterial:
	set(value):
		if checker_material == value:
			return
		checker_material = value
		if is_node_ready():
			for poly_node in _inside_polygons:
				poly_node.material = checker_material

@export var outside_material: ShaderMaterial:
	set(value):
		if outside_material == value:
			return
		outside_material = value
		if is_node_ready():
			_outside.material = outside_material

var _inside_polygons: Array[Polygon2D] = []

@onready var _outside: Polygon2D = $Outside
@onready var _inside: Node2D = $Inside


func _ready() -> void:
	_outside.material = outside_material
	_outside.color = Color.WHITE
	if Engine.is_editor_hint() and playfield != null:
		refresh.call_deferred()


## 指定した構築済み Playfield の空間データを読み取って背景表示を更新する。
func refresh(target_field: Playfield = playfield) -> void:
	if playfield != target_field:
		playfield = target_field
		return
	if not is_node_ready():
		return
	_outside.material = outside_material
	if playfield == null:
		_clear_inside_polygons()
		_outside.polygon = PackedVector2Array()
		return

	var interiors := playfield.get_interior_polygons()
	_sync_inside_polygons(interiors)
	_update_outside(playfield.get_boundary_bounds())


func _sync_inside_polygons(world_polygons: Array[PackedVector2Array]) -> void:
	var valid_count := 0
	for world_poly in world_polygons:
		var poly_node: Polygon2D
		if valid_count < _inside_polygons.size():
			poly_node = _inside_polygons[valid_count]
		else:
			poly_node = Polygon2D.new()
			poly_node.antialiased = true
			_inside.add_child(poly_node)
			_inside_polygons.append(poly_node)
		poly_node.material = checker_material
		var local_poly := PackedVector2Array()
		local_poly.resize(world_poly.size())
		for i in world_poly.size():
			local_poly[i] = _inside.to_local(world_poly[i])
		poly_node.polygon = local_poly
		poly_node.visible = true
		valid_count += 1

	for i in range(valid_count, _inside_polygons.size()):
		_inside_polygons[i].polygon = PackedVector2Array()
		_inside_polygons[i].visible = false


func _clear_inside_polygons() -> void:
	for poly_node in _inside_polygons:
		poly_node.polygon = PackedVector2Array()
		poly_node.visible = false


func _update_outside(world_bounds: Rect2) -> void:
	if not world_bounds.has_area():
		_outside.polygon = PackedVector2Array()
		return

	var local_bounds := Rect2(_outside.to_local(world_bounds.position), Vector2.ZERO)
	local_bounds = local_bounds.expand(
		_outside.to_local(Vector2(world_bounds.end.x, world_bounds.position.y))
	)
	local_bounds = local_bounds.expand(_outside.to_local(world_bounds.end))
	local_bounds = local_bounds.expand(
		_outside.to_local(Vector2(world_bounds.position.x, world_bounds.end.y))
	)
	var cover := local_bounds.grow(OUTSIDE_MARGIN)
	_outside.polygon = PackedVector2Array(
		[
			cover.position,
			Vector2(cover.end.x, cover.position.y),
			cover.end,
			Vector2(cover.position.x, cover.end.y),
		]
	)
	_outside.set_instance_shader_parameter("center_x", local_bounds.get_center().x)
	_outside.set_instance_shader_parameter("half_width", local_bounds.size.x * 0.5)
