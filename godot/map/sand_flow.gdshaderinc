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

vec2 curl(vec2 flow, vec4 swirl, float beat) {
	vec2 offset = (flow - swirl.xy) * swirl.z;
	float strength = swirl.w * (1.0 + 0.48 * sin(beat));
	return vec2(-offset.y, offset.x) * exp(-dot(offset, offset)) * strength;
}

vec2 drift(vec2 p, vec2 velocity, float variation, float dt, float time) {
	vec2 position_uv = (p - center) / face.y;
	float beat = time * flow_rate;
	vec2 phase = position_uv * flow_scale + gust_seed;
	vec2 eddy = vec2(sin(phase.y * 15.0 - beat * 3.5), cos(phase.x * 17.0 + beat * 2.8));
	eddy += 0.36 * vec2(cos(phase.y * 35.0), sin(phase.x * 41.0));
	// Let one side of the cloud lift while the other briefly settles.
	vec2 flow = position_uv + vec2(-erosion_axis.x * 0.2, 0.27) * time;
	eddy += curl(flow, swirl_a, beat * 5.0 + gust_seed.x);
	eddy += curl(flow, swirl_b, beat * 3.8 + gust_seed.y);
	vec2 air = vec2(erosion_axis.x * gust_speed * 0.38, -face.y * 0.31)
		+ eddy * face.y * 0.68 * turbulence;
	velocity = mix(velocity, air * (0.68 + 0.64 * variation), 1.0 - exp(-dt * 6.0));
	// Distance to the swept segment also catches fast flicks between frames.
	vec2 path = cursor - previous;
	vec2 nearest = previous + path * clamp(dot(p - previous, path) / max(dot(path, path), 0.001), 0.0, 1.0);
	float local = 1.0 - smoothstep(0.0, radius, length(p - nearest));
	velocity += breeze * local * (1.0 - exp(-dt * 5.0));
	return velocity;
}
