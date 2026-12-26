@tool
class_name Vignette
extends PostProcessEffect

enum ShapeMode {
	SCREEN_ELLIPSE,
	PHYSICAL_CIRCLE,
}

const EFFECT_SHADER: Shader = preload("./vignette.gdshader")

@export_range(0.0, 1.0, 0.01) var strength: float = 0.18:
	set(value):
		if is_equal_approx(strength, value):
			return

		strength = value
		emit_changed()

@export_range(0.0, 1.0, 0.01) var radius: float = 0.58:
	set(value):
		if is_equal_approx(radius, value):
			return

		radius = value
		emit_changed()

@export_range(0.0, 1.0, 0.01) var softness: float = 0.35:
	set(value):
		if is_equal_approx(softness, value):
			return

		softness = value
		emit_changed()

@export_range(0.1, 4.0, 0.01) var falloff: float = 1.8:
	set(value):
		if is_equal_approx(falloff, value):
			return

		falloff = value
		emit_changed()

@export var shape_mode: ShapeMode = ShapeMode.SCREEN_ELLIPSE:
	set(value):
		if shape_mode == value:
			return

		shape_mode = value
		emit_changed()

@export_range(0.25, 0.75, 0.01) var center_x: float = 0.5:
	set(value):
		if is_equal_approx(center_x, value):
			return

		center_x = value
		emit_changed()

@export_range(0.25, 0.75, 0.01) var center_y: float = 0.48:
	set(value):
		if is_equal_approx(center_y, value):
			return

		center_y = value
		emit_changed()

@export var vignette_color: Color = Color(0.008, 0.004, 0.02, 1.0):
	set(value):
		if vignette_color == value:
			return

		vignette_color = value
		emit_changed()


func get_pass_shader(_pass_index: int) -> Shader:
	return EFFECT_SHADER


func apply_to_pass(material: ShaderMaterial, _pass_index: int) -> void:
	material.set_shader_parameter(&"strength", strength)
	material.set_shader_parameter(&"radius", radius)
	material.set_shader_parameter(&"softness", softness)
	material.set_shader_parameter(&"falloff", falloff)
	material.set_shader_parameter(&"shape_mode", shape_mode)
	material.set_shader_parameter(&"center_x", center_x)
	material.set_shader_parameter(&"center_y", center_y)
	material.set_shader_parameter(&"vignette_color", vignette_color)
