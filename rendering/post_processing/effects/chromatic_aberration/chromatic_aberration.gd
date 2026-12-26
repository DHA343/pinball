@tool
class_name ChromaticAberration
extends PostProcessEffect

enum Direction {
	HORIZONTAL,
	VERTICAL,
	RADIAL,
}

const EFFECT_SHADER: Shader = preload("./chromatic_aberration.gdshader")

@export var direction: Direction = Direction.HORIZONTAL:
	set(value):
		if direction == value:
			return

		direction = value
		emit_changed()

@export_range(0.0, 32.0, 0.1, "suffix:px") var amount: float = 2.0:
	set(value):
		if is_equal_approx(amount, value):
			return

		amount = value
		emit_changed()


func get_pass_shader(_pass_index: int) -> Shader:
	return EFFECT_SHADER


func apply_to_pass(material: ShaderMaterial, _pass_index: int) -> void:
	material.set_shader_parameter(&"direction", direction)
	material.set_shader_parameter(&"amount", amount)
