shader_type canvas_item;
render_mode unshaded;

#include "res://map/sand_edge.gdshaderinc"

uniform bool outgoing = false;
uniform float progress = 1.0;
uniform vec2 span = vec2(152.0, 40.0);
// The bell and engraving share a canvas above the 3D table. Only the pixels
// covered by the carried sheet should be behind it, including partial drags.
uniform vec2 viewport_span = vec2(0.0);
uniform vec4 top_edge;
uniform vec4 bottom_edge;
varying vec2 point;

float edge_distance(vec2 p, vec2 a, vec2 b) {
	vec2 edge = b - a;
	return dot(p - a, vec2(-edge.y, edge.x)) / max(0.001, length(edge));
}

void vertex() {
	point = VERTEX / span;
}

void fragment() {
	if (viewport_span.x > 0.0) {
		vec2 p = SCREEN_UV * viewport_span;
		vec2 a = top_edge.xy, b = top_edge.zw, c = bottom_edge.xy, d = bottom_edge.zw;
		float side = sign(edge_distance(c, a, b));
		float dx = min(side * edge_distance(p, b, c), side * edge_distance(p, d, a));
		float dy = min(side * edge_distance(p, a, b), side * edge_distance(p, c, d));
		float radius = length(b - a) * 0.05;
		vec2 q = vec2(radius) - vec2(dx, dy);
		float outside = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
		if (side != 0.0) COLOR.a *= smoothstep(-0.7, 0.7, outside);
	}
	if (progress < 1.0) {
		// Clear the old verb and noun together, so halves of two actions
		// cannot momentarily form a misleading command on the plate.
		vec2 cell = floor(point * vec2(152.0, 40.0));
		float grain = hash(cell);
		float front = point.x * 0.16 + 0.15 * noise(cell * 0.13) + grain * 0.19;
		float t = progress - front - (outgoing ? 0.0 : 0.43);
		float coverage = smoothstep(-0.025, 0.025, t);
		COLOR.a *= outgoing ? 1.0 - coverage : coverage;
		float sand = 1.0 - smoothstep(0.0, 0.09, abs(t));
		COLOR.rgb = mix(COLOR.rgb, vec3(1.0, 0.82, 0.47), sand * (0.5 + grain * 0.5));
	}
}
