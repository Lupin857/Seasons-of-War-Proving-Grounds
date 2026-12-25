uniform float gust_speed;
uniform float turbulence;
uniform vec4 swirl_a;
uniform vec4 swirl_b;
uniform float flow_rate;
uniform float flow_scale;
uniform float clock;
uniform vec2 cursor;
uniform vec2 previous;
uniform vec2 breeze;
uniform float radius;
uniform bool tabletop_flow = false;
// Mirage keeps its original motion. Selection can hold a steady current
// without changing grain travel speed or damping the mouse response.
uniform float swirl_pulse = 1.0;
uniform float swirl_drift = 1.0;

vec3 sand_gold(float variation) {
	return mix(vec3(0.65, 0.39, 0.15), vec3(1.0, 0.88, 0.61), variation);
}

vec2 curl(vec2 flow, vec4 swirl, float beat) {
	vec2 offset = (flow - swirl.xy) * swirl.z;
	float strength = swirl.w * (1.0 + 0.48 * swirl_pulse * sin(beat));
	return vec2(-offset.y, offset.x) * exp(-dot(offset, offset)) * strength;
}

float cursor_influence(vec2 p) {
	// Distance to the swept segment also catches fast flicks between frames.
	vec2 path = cursor - previous;
	vec2 nearest = previous + path * clamp(dot(p - previous, path) / max(dot(path, path), 0.001), 0.0, 1.0);
	return 1.0 - smoothstep(0.0, radius, length(p - nearest));
}

vec2 ambient_flow(vec2 p, float variation, float time, float wind_strength) {
	vec2 position_uv = (p - center) / face.y;
	float beat = time * flow_rate * swirl_drift;
	vec2 phase = position_uv * flow_scale + gust_seed;
	vec2 eddy = vec2(sin(phase.y * 15.0 - beat * 3.5), cos(phase.x * 17.0 + beat * 2.8));
	eddy += 0.36 * vec2(cos(phase.y * 35.0), sin(phase.x * 41.0));
	// Let one side of the cloud lift while the other briefly settles.
	vec2 flow = position_uv + vec2(-erosion_axis.x * 0.2, 0.27) * time * swirl_drift;
	eddy += curl(flow, swirl_a, beat * 5.0 + gust_seed.x);
	eddy += curl(flow, swirl_b, beat * 3.8 + gust_seed.y);
	vec2 air = vec2(erosion_axis.x * gust_speed * 0.38, -face.y * 0.31)
		+ eddy * face.y * 0.68 * turbulence;
	if (tabletop_flow) {
		// The preview rises as it vanishes. On the table, let neighbouring
		// patches turn together without a permanent vertical current.
		float angle = gust_seed.y + 1.35*beat + 2.1*sin(phase.x*5.0 + beat)
			+ 1.8*cos(phase.y*5.7 - beat*0.8);
		air = vec2(cos(angle),sin(angle)) * gust_speed * 0.37
			+ eddy * face.y * 0.68 * turbulence;
	}
	return air * wind_strength * (0.68 + 0.64 * variation);
}

vec2 drift(vec2 p, vec2 velocity, float variation, float dt, float time, float wind_strength) {
	velocity = mix(velocity, ambient_flow(p, variation, time, wind_strength), 1.0 - exp(-dt * 6.0));
	velocity += breeze * cursor_influence(p) * (1.0 - exp(-dt * 5.0));
	return velocity;
}
