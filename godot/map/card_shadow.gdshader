shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled, cull_disabled, world_vertex_coords;

uniform float paper_y;
uniform float rest_y;
uniform float mat_thickness;
uniform float corner;
uniform vec3 light_ray;

varying vec2 local_point;
varying flat vec2 half_size;
varying flat float lift;

void vertex() {
	// The shared plane matches the card face before padding. Measure in world
	// units so landscape fields and narrow orders have the same soft edge.
	vec3 center = MODEL_MATRIX[3].xyz;
	lift = max(center.y - rest_y, 0.0);
	vec3 across = normalize(MODEL_MATRIX[0].xyz);
	vec3 along = normalize(MODEL_MATRIX[2].xyz);
	vec3 delta = VERTEX - center;
	vec2 xy = vec2(dot(delta, across), dot(delta, along));
	half_size = abs(xy);
	local_point = xy + sign(xy) * (0.13 + 0.32 * min(lift, 1.5));
	vec3 projected = center + across * local_point.x + along * local_point.y;
	vec2 slope = light_ray.xz / max(-light_ray.y, 0.25);
	projected.xz += slope * (0.024 + 0.46 * (projected.y - rest_y));
	// Raised pieces can cross the hem. Keep their shadow visible on both surfaces.
	float receiver = paper_y + min(lift, mat_thickness);
	VERTEX = vec3(projected.x, receiver + 0.003, projected.z);
}

void fragment() {
	float radius = min(half_size.x, half_size.y) * 2.0 * corner;
	vec2 q = abs(local_point) - half_size + radius;
	float edge = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
	float contact = (1.0 - smoothstep(-0.018, 0.042, edge)) * exp(-lift * 13.0);
	float blur = 0.112 + 0.31 * lift;
	float diffuse = 1.0 - smoothstep(-0.03 - lift * 0.25, blur, edge);
	ALBEDO = vec3(0.045, 0.024, 0.012);
	ALPHA = (0.30 * contact + 0.36 * diffuse / (1.0 + lift)) * (1.0 - smoothstep(1.0, 1.5, lift));
}
