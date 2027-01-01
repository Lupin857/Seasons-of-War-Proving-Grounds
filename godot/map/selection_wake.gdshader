shader_type particles;
render_mode disable_force, disable_velocity;
#include "res://map/sand_edge.gdshaderinc"

uniform vec2 center;
uniform vec2 face;
#include "res://map/sand_flow.gdshaderinc"
#include "res://map/sand_cover.gdshaderinc"

uniform vec2 print_center;
uniform vec2 wake_center;
uniform vec2 wake_extent;
uniform vec2 wake_velocity;
uniform float wake_force = 1.0;
uniform float wake_curl = 1.0;
uniform float color_time = 0.525;
uniform vec4 top_edge;
uniform vec4 bottom_edge;
uniform vec2 travel;
uniform float emission;
uniform float gain = 1.0;
uniform float grain_size = 1.0;
uniform float grain_speed = 1.0;
uniform float grain_life = 2.0;
uniform float life_fraction = 1.0;
uniform vec4 prior_top;
uniform vec4 prior_bottom;
uniform float randomness = 0.35;
uniform float wind_gain = 1.0;
uniform bool mask_print;

// Respect all four projected corners, even during perspective tilt or a flip.
vec2 outward(vec2 a, vec2 b) {
	vec2 e = b - a;
	vec2 n = vec2(-e.y, e.x) / max(0.001, length(e));
	return n * sign(dot(n, a - print_center));
}

// Card-relative airflow: pressure ahead, outward deflection at the sides,
// and counter-rotating eddies drawing the trailing wisps back together.
vec2 card_flow(vec2 p) {
	float speed = length(wake_velocity);
	if (speed < 0.5 || wake_force <= 0.0) { return vec2(0.0); }
	vec2 forward = wake_velocity / speed;
	vec2 side = vec2(-forward.y,forward.x);
	vec2 offset = p - wake_center;
	float along = dot(offset, forward);
	// Sweep the footprint across this frame, including when changing direction.
	along += clamp(-along, 0.0, length(travel));
	vec2 q = vec2(along, dot(offset,side)) / max(wake_extent,vec2(1.0));
	if (abs(q.y) > 3.0 || abs(q.x) > 4.0) { return vec2(0.0); }
	float front = exp(-2.0*(q.x-0.9)*(q.x-0.9) - 0.72*q.y*q.y);
	float tail = exp(-0.8*(q.x+1.25)*(q.x+1.25) - 1.4*q.y*q.y);
	float flank = exp(-q.x*q.x - 2.4*(abs(q.y)-1.0)*(abs(q.y)-1.0));
	vec2 flow = vec2(0.48*front + 0.40*tail, q.y*(0.48*front + 0.25*flank - 0.35*tail));
	float beat = clock * flow_rate * swirl_drift * 5.0 + gust_seed.x;
	vec2 upper = vec2(-1.25 + 0.18*sin(beat), 0.91 + 0.12*cos(beat*1.2));
	vec2 lower = vec2(-1.3 + 0.19*cos(beat*0.82), -0.88 + 0.10*sin(beat));
	flow += wake_curl * (curl(q, vec4(upper,1.45,0.62), beat)
		+ curl(q, vec4(lower,1.38,-0.65), beat*0.85));
	return (forward * flow.x + side * flow.y) * speed * wake_force;
}

vec2 rim(float location, float fraction) {
	vec4 top = mix(prior_top, top_edge, fraction);
	vec4 bottom = mix(prior_bottom, bottom_edge, fraction);
	vec2 a = top.xy, b = top.zw, c = bottom.zw, d = bottom.xy;
	float w = length(b - a), h = length(d - a);
	float arc = location * 2.0 * (w + h);
	vec2 from = a, to = b;
	float u = arc / max(0.01,w);
	if (arc >= w + h + w) {
		from = d; to = a; u = (arc - w - h - w) / max(0.01,h);
	} else if (arc >= w + h) {
		from = c; to = d; u = (arc - w - h) / max(0.01,w);
	} else if (arc >= w) {
		from = b; to = c; u = (arc - w) / max(0.01,h);
	}
	vec2 edge = to - from;
	vec2 n = vec2(-edge.y,edge.x) / max(0.001,length(edge));
	vec2 middle = (a+b+c+d)*0.25;
	return mix(from,to,u) + n * sign(dot(n,from-middle)) * min(w,h) * 0.01;
}

void start() {
	vec2 id = vec2(float(NUMBER), float(INDEX)) + gust_seed;
	// Most idle slots are unused. Reject them before sampling erosion noise.
	ACTIVE = hash(id) < emission;
	if (ACTIVE) {
		// Vary the release along the perimeter with Mirage's erosion noise.
		// Only the birth position follows the print. Wind owns all later motion.
		float arc = hash(id + 72.0);
		float beat = clock * flow_rate * swirl_drift;
		vec2 ring = vec2(cos(TAU*arc), sin(TAU*arc));
		float erosion = release_time(ring*0.36 + vec2(0.12*sin(beat),0.13*cos(beat)), vec2(1.0));
		float fold = sin(TAU * (erosion * 3.0 - beat * 0.33));
		arc = fract(arc + 0.022 * fold * swirl_pulse);
		vec2 birth = rim(arc, hash(id + 51.0));
		ACTIVE = !covered(birth);
		if (ACTIVE) {
			CUSTOM = vec4(clock, hash(id + 18.0), hash(id + 41.0), hash(id + 34.0));
			TRANSFORM[3].xy = birth;
			// Capture the lifespan at birth so picking up a card never revives old
			// specks, and dropping it cannot abruptly shorten an existing trail.
			VELOCITY = vec3(ambient_flow(birth, CUSTOM.z, clock, wind_gain), life_fraction);
			COLOR = vec4(1.0, 0.92, 0.65, 0.0);
		}
	}
}

void process() {
	float age = max(0.0, clock - CUSTOM.x);
	float life = grain_life * VELOCITY.z * max(0.025, 1.0 - randomness * CUSTOM.y);
	float t = age / max(0.001,life);
	if (t >= 1.0) { ACTIVE = false; }
	if (ACTIVE) {
		float dt = min(DELTA, age) * grain_speed;
		vec2 pos = TRANSFORM[3].xy;
		VELOCITY.xy = drift(pos, VELOCITY.xy, CUSTOM.z, dt, clock, wind_gain);
		VELOCITY.xy += card_flow(pos) * (1.0 - exp(-dt * 6.0));
		TRANSFORM[3].xy += VELOCITY.xy * dt;
		// Fade with age. A gust changes a grain's path, never its diameter.
		float size = grain_size * mix(1.16, 1.34, CUSTOM.w);
		TRANSFORM[0].x = size;
		TRANSFORM[1].y = size;
		COLOR.rgb = mix(vec3(1.0, 0.95, 0.73), sand_gold(CUSTOM.z), smoothstep(0.0,max(0.001,color_time*(0.7+0.6*CUSTOM.y)),age));
		COLOR.a = (1.0 - smoothstep(0.25, 1.0, t)) * min(0.85,gain * 0.59);
		// Keep drifting grains off the print when the card doubles back.
		if (mask_print) {
			vec2 p = TRANSFORM[3].xy;
			vec2 a = top_edge.xy;
			vec2 b = top_edge.zw;
			vec2 c = bottom_edge.zw;
			vec2 d = bottom_edge.xy;
			float distance_out = max(max(dot(p-a,outward(a,b)),dot(p-b,outward(b,c))),
				max(dot(p-c,outward(c,d)),dot(p-d,outward(d,a))));
			// Keep the rim legible even where a current runs along the edge.
			COLOR.a *= smoothstep(0.0, max(4.0,face.y*0.045), distance_out);
		}
		if (covered(TRANSFORM[3].xy)) { COLOR.a = 0.0; }
	}
}
