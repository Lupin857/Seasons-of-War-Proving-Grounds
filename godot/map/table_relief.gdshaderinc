// Heights are in table units. Paper stays flat underneath the cards and
// their contact decals; the largest curls are on the two open side margins.
float paper_curl(vec2 uv) {
	vec2 edge = min(uv, 1.0 - uv);
	float side = 1.0 - smoothstep(0.017, 0.054, edge.x);
	float end = 1.0 - smoothstep(0.0, 0.052, edge.y);
	float free_end = smoothstep(0.26, 0.38, abs(uv.x - 0.5));
	float along = uv.y * 23.0 + uv.x * 5.0;
	float ripple = 0.072 + 0.034 * sin(along) + 0.021 * sin(along * 2.7);
	return side * ripple + end * free_end * (0.061 + 0.033 * cos(uv.x * 59.0) + 0.048 * side);
}

float cloth_profile(vec2 uv) {
	vec2 edge = min(uv, 1.0 - uv);
	float binding = min(edge.y, edge.x * 4.25);
	// Round the stitched seam and let the unbound tassels touch the map.
	float thread = sin(uv.x * 211.0 + uv.y * 17.0);
	float selvage = 1.0 - smoothstep(0.0, 0.019, abs(binding - 0.038));
	float fringe = 1.0 - smoothstep(0.009, 0.032, binding);
	return (0.011 + 0.002 * thread) * selvage - fringe * (0.016 + 0.003 * thread);
}
