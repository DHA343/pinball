shader_type canvas_item;
render_mode unshaded;

uniform sampler2D gradient_texture : source_color, filter_linear, repeat_disable;
uniform float fade_length : hint_range(1.0, 800.0, 1.0) = 380.0;
instance uniform float center_x;
instance uniform float half_width;

varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	float gradient_position = clamp((abs(local_pos.x - center_x) - half_width) / fade_length, 0.0, 1.0);
	COLOR = texture(gradient_texture, vec2(gradient_position, 0.5));
}
