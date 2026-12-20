shader_type canvas_item;
render_mode unshaded;

instance uniform float spacing : hint_range(16.0, 128.0, 1.0) = 32.0;
uniform vec4 checker_color_a : source_color = vec4(0.22, 0.29, 0.35, 1.0);
uniform vec4 checker_color_b : source_color = vec4(0.2645, 0.34, 0.4018, 1.0);

varying vec2 playfield_position;

void vertex() {
	playfield_position = VERTEX;
}

void fragment() {
	vec2 cell = floor(playfield_position / spacing);
	float parity = mod(cell.x + cell.y, 2.0);
	vec4 checker_color = mix(checker_color_a, checker_color_b, parity);
	COLOR = vec4(checker_color.rgb, checker_color.a * COLOR.a);
}
