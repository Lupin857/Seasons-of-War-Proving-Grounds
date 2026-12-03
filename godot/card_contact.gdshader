shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

#include "res://caravan_tab.gdshaderinc"
uniform float caravan_fold=0.0;
uniform vec2 footprint = vec2(1.29, 1.784);
uniform float radius = 0.0645;
uniform float lift = 0.0;
uniform float strength = 1.0;
uniform float softness = 1.0;

void fragment() {
	vec2 p = (UV - 0.5) * (footprint + vec2(0.72));
	vec2 q = abs(p) - (footprint * 0.5 - vec2(radius));
	float distance_to_edge = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;

	if (caravan_fold>0.0) {
		float edge = (caravan_tab_edge(p.x/footprint.x+0.5,caravan_fold)-0.5)*footprint.y;
		distance_to_edge = max(distance_to_edge,p.y-edge);
	}

	// A small inner band anchors the card. The penumbra grows as it leaves the cloth.
	float contact = 1.0 - smoothstep(-0.045, 0.060 + lift * 0.07, distance_to_edge);
	float penumbra = 1.0 - smoothstep(-0.02, (0.17 + lift * 0.20) * softness, distance_to_edge);
	float fade = 1.0 - smoothstep(0.015, 0.64, lift);
	ALBEDO = vec3(0.10, 0.062, 0.037);
	ALPHA = (contact * 0.30 + penumbra * 0.31) * fade * strength;
}
