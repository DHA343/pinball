extends CanvasLayer

const Boundary = preload("res://gameplay/playfield/boundary/playfield_boundary.gd")

@export var boundary: Boundary

@export_group("Appearance")
@export var checker_material: ShaderMaterial
@export var outside_material: ShaderMaterial

@onready var _outside: ColorRect = $Outside
@onready var _inside: Polygon2D = $Inside


func _ready() -> void:
	_inside.material = checker_material
	_outside.material = outside_material
	_outside.color = Color.WHITE
	boundary.area_changed.connect(_refresh)
	_outside.resized.connect(_refresh)
	_refresh()


func _refresh() -> void:
	var area := boundary.play_area()
	_inside.transform = boundary.global_transform
	_inside.polygon = area
	if area.is_empty():
		return
	var bounds := Rect2(boundary.to_global(area[0]), Vector2.ZERO)
	for point in area:
		bounds = bounds.expand(boundary.to_global(point))
	var view := _outside.get_rect()
	_outside.set_instance_shader_parameter("half_width", bounds.size.x * 0.5)
	_outside.set_instance_shader_parameter("view_left", view.position.x - bounds.get_center().x)
	_outside.set_instance_shader_parameter("view_width", view.size.x)
