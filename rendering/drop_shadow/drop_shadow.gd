@tool
class_name DropShadow
extends Node2D

@export_group("Shadow")
@export var size: Vector2 = Vector2(42.0, 16.0):
	set(value):
		size = Vector2(maxf(value.x, 0.0), maxf(value.y, 0.0))
		if is_node_ready():
			_update_geometry()

@export_range(0.0, 1.0, 0.01) var softness: float = 0.35:
	set(value):
		softness = clampf(value, 0.0, 1.0)
		if is_node_ready():
			_update_shader_parameters()

@export var color: Color = Color(0.0, 0.0, 0.0, 0.35):
	set(value):
		color = value
		if is_node_ready():
			_update_shader_parameters()

@onready var _shape: MeshInstance2D = $Shape


func _ready() -> void:
	_update_geometry()
	_update_shader_parameters()


func _update_geometry() -> void:
	(_shape.mesh as QuadMesh).size = size


func _update_shader_parameters() -> void:
	_shape.set_instance_shader_parameter(&"softness", softness)
	_shape.set_instance_shader_parameter(&"shadow_color", color)
