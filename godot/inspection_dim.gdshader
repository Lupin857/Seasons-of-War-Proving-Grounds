shader_type canvas_item;

// Keep the original 3D print lit through the inspector's dimming layer.
uniform vec2 corners[4];
varying vec2 point;

void vertex() {
	point = VERTEX;
}

float inset(vec2 a, vec2 b) {
	vec2 edge = normalize(b - a);
	return dot(point - a, vec2(-edge.y, edge.x));
}

void fragment() {
	vec2 margins = vec2(min(inset(corners[3], corners[0]), inset(corners[1], corners[2])),
	                    min(inset(corners[0], corners[1]), inset(corners[2], corners[3])));
	vec2 radius = 0.05 * vec2(distance(corners[0], corners[1]), distance(corners[0], corners[3]));
	vec2 delta = 1.0 - margins / max(radius, vec2(0.01));
	float edge = length(max(delta, vec2(0.0))) - 1.0;
	float aa = max(fwidth(edge), 0.001);
	COLOR.a *= smoothstep(-aa, aa, edge);
}
