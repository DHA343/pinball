@tool
@abstract class_name PostProcessEffect
extends Resource

@export var enabled: bool = true:
	set(value):
		if enabled == value:
			return

		enabled = value
		emit_changed()


func get_pass_count() -> int:
	return 1


@abstract func get_pass_shader(pass_index: int) -> Shader

@abstract func apply_to_pass(material: ShaderMaterial, pass_index: int) -> void


func is_pass_enabled(_pass_index: int) -> bool:
	return true


func create_pass_source(
	_pass_index: int,
	_context: PassSourceContext,
	_material: ShaderMaterial,
) -> Node:
	return null


func update_pass_source(_pass_index: int, _source: Node) -> void:
	pass
