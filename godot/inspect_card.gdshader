shader_type canvas_item;
render_mode unshaded;

// UV covers the drawn texture, including when the inspector fits it into a larger panel.
uniform float corner_width_fraction = 0.05;

void fragment() {
	vec2 size = 1.0 / TEXTURE_PIXEL_SIZE;
	float radius = size.x * corner_width_fraction;
	vec2 point = abs((UV - vec2(0.5)) * size) - (size * 0.5 - vec2(radius));
	float edge = length(max(point, vec2(0.0))) + min(max(point.x, point.y), 0.0) - radius;
	float feather = max(fwidth(edge), 0.01);
	COLOR.a *= 1.0 - smoothstep(-feather * 0.5, feather * 0.5, edge);
}
