shader_type canvas_item;
render_mode unshaded;

void fragment() {
	COLOR.a *= 1.0 - smoothstep(0.24, 0.50, length(UV - 0.5));
}
