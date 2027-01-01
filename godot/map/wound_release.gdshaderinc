// Both the volume and its departing grains use cube space [-0.5,0.5].
// Keep the field independent of the camera, projection and particle count.
float wound_hash(vec3 p) {
	vec3 q = fract(p * vec3(0.1031,0.1030,0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float wound_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = smoothstep(vec3(0.0),vec3(1.0),fract(p));
	vec4 low = vec4(wound_hash(i), wound_hash(i + vec3(1,0,0)),
		wound_hash(i + vec3(0,1,0)), wound_hash(i + vec3(1,1,0)));
	i.z += 1.0;
	vec4 high = vec4(wound_hash(i), wound_hash(i + vec3(1,0,0)),
		wound_hash(i + vec3(0,1,0)), wound_hash(i + vec3(1,1,0)));
	vec4 plane = mix(low,high,f.z);
	vec2 row = mix(plane.xz,plane.yw,f.x);
	return mix(row.x,row.y,f.y);
}

// The physical mesh has a 0.05 bevel along each edge and corner.
bool wound_inside(vec3 p) {
	vec3 bevel = max(abs(p) - vec3(0.45), vec3(0.0));
	return dot(bevel,vec3(1.0)) <= 0.0501;
}

float wound_release(vec3 p, vec3 axis, float phase) {
	vec3 cell = p + vec3(6.3,3.2,7.9) * phase;
	float rough = 0.24 * (wound_noise(cell * 3.1) - 0.5)
		+ 0.085 * (wound_noise(cell * 9.0) - 0.5);
	float sweep = dot(p,axis) / dot(abs(axis),vec3(1.0));
	return clamp(0.46 + 0.08 * phase - 0.96 * sweep + rough,0.012,0.988);
}
