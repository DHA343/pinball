extends CanvasLayer

const Boundary = preload("res://gameplay/playfield/boundary/playfield_boundary.gd")

@export var playfield: Playfield

@export_group("Appearance")
@export var checker_material: ShaderMaterial
@export var outside_material: ShaderMaterial

var _boundary: Boundary

@onready var _outside: ColorRect = $Outside
@onready var _inside: Polygon2D = $Inside


func _ready() -> void:
	_inside.material = checker_material
	_outside.material = outside_material
	_outside.color = Color.WHITE
	if playfield != null:
		playfield.boundaries_changed.connect(_sync_boundary)
	_outside.resized.connect(_refresh)
	_sync_boundary()


func _exit_tree() -> void:
	if is_instance_valid(_boundary) and _boundary.area_changed.is_connected(_refresh):
		_boundary.area_changed.disconnect(_refresh)
	if is_instance_valid(playfield) and playfield.boundaries_changed.is_connected(_sync_boundary):
		playfield.boundaries_changed.disconnect(_sync_boundary)


func _sync_boundary() -> void:
	var next := playfield.get_boundary() as Boundary if playfield != null else null
	if next != _boundary:
		if is_instance_valid(_boundary) and _boundary.area_changed.is_connected(_refresh):
			_boundary.area_changed.disconnect(_refresh)
		_boundary = next
		if _boundary != null:
			_boundary.area_changed.connect(_refresh)
	_refresh()


func _refresh() -> void:
	if _boundary == null:
		_inside.polygon = PackedVector2Array()
		return
	var area := _boundary.play_area()
	_inside.transform = _boundary.global_transform
	_inside.polygon = area
	if area.is_empty():
		return
	var bounds := Rect2(_boundary.to_global(area[0]), Vector2.ZERO)
	for point in area:
		bounds = bounds.expand(_boundary.to_global(point))
	var view := _outside.get_rect()
	_outside.set_instance_shader_parameter("half_width", bounds.size.x * 0.5)
	_outside.set_instance_shader_parameter("view_left", view.position.x - bounds.get_center().x)
	_outside.set_instance_shader_parameter("view_width", view.size.x)
