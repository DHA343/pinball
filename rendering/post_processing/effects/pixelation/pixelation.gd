@tool
class_name Pixelation
extends PostProcessEffect

const EFFECT_SHADER: Shader = preload("./pixelation.gdshader")

@export_range(1, 32, 1, "suffix:px") var pixel_size: int = 4:
	set(value):
		if pixel_size == value:
			return

		pixel_size = value
		emit_changed()

@export var reference_resolution: Vector2 = Vector2(1920.0, 1080.0):
	set(value):
		var safe_resolution := Vector2(maxf(value.x, 1.0), maxf(value.y, 1.0))
		if reference_resolution == safe_resolution:
			return

		reference_resolution = safe_resolution
		emit_changed()


func get_pass_shader(_pass_index: int) -> Shader:
	return EFFECT_SHADER


func apply_to_pass(material: ShaderMaterial, _pass_index: int) -> void:
	material.set_shader_parameter(&"pixel_size", pixel_size)
	material.set_shader_parameter(&"reference_resolution", reference_resolution)
