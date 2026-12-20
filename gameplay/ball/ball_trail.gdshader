shader_type canvas_item;
render_mode unshaded;

uniform float edge_color_end : hint_range(0.05, 1.0, 0.01) = 0.75;

varying float trail_age;

void vertex() {
	trail_age = COLOR.a;
}

void fragment() {
	float edge = abs(clamp(UV.y, 0.0, 1.0) * 2.0 - 1.0);
	float edge_age = min(trail_age / edge_color_end, 1.0);
	float palette_position = mix(trail_age, edge_age, edge);
	COLOR = texture(TEXTURE, vec2(palette_position, 0.5));
}
