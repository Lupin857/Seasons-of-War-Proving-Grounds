float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(hash(i), hash(i + vec2(1,0)), f.x),
		mix(hash(i + vec2(0,1)), hash(i + vec2(1,1)), f.x), f.y);
}


// Shared by the rigid print and the particle simulation, in span_px-relative coordinates.
uniform vec2 erosion_axis = vec2(0.0, 1.0);
uniform vec2 gust_seed;

// The shared contact material receives the pixel-scaled axis and seed per
// instance, while print and grain materials supply these as uniforms.
float release_front(vec2 q, vec2 axis, vec2 seed) {
	float along = dot(q, axis) / max(0.0001, abs(axis.x) + abs(axis.y));
	vec2 st = q + seed;
	float ripples = 0.21 * (noise(st * 4.3) - 0.5) + 0.09 * (noise(st * 13.7) - 0.5)
		+ 0.042 * (noise(st * 41.0) - 0.5);
	return clamp(0.5 + 0.90 * along + ripples, 0.026, 0.974);
}

float release_time(vec2 q, vec2 span_px) {
	return release_front(q, erosion_axis * span_px, gust_seed);
}

float revealed(vec2 p, vec2 span_px, float exposure_fraction) {
	if (exposure_fraction >= 1.0) { return 1.0; }
	float r = span_px.x * 0.05;
	vec2 d = abs(p) - span_px * 0.5 + r;
	float edge_dist = length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0) - r;
	float field = 0.51 * noise(p * 0.071) + 0.18 * hash(floor(p * 0.72))
		+ 0.31 * clamp(1.0 + edge_dist * 4.0 / span_px.x, 0.0, 1.0);
	return smoothstep(-0.11, 0.11, exposure_fraction * 1.25 - 0.12 - field);
}
