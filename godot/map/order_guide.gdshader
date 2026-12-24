shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec2 half_size;
uniform float phase;
uniform float strength = 0.0;
uniform bool actionable = false;
uniform float execution = -1.0;
uniform float rim_px = 1.4;
uniform float glow = 1.0;
uniform float density_fx = 1.0;
uniform float grain_size = 1.0;
uniform float grain_speed = 1.0;
uniform float grain_life = 0.7;
uniform float glint_speed = 1.0;
uniform float hover_gain = 1.5;
uniform float burst = 1.0;
vec3 grains(float cell) {
	vec3 p = fract((cell + phase) * vec3(0.1031, 0.11369, 0.13787));
	p += dot(p, p.yzx + 19.19);
	return fract((p.xxy + p.yzz) * p.zyx);
}

float dust(float along, float edge, float time, float gap, float pulse) {
	float track = (along - time * 8.0) / gap;
	vec3 seed = grains(floor(track));
	float age = fract(time / max(grain_life,0.05) + seed.x);
	float radius = grain_size * (0.55 + seed.z * 0.65 + strength * 0.25);
	float drift = age * age * (6.0 + strength * 4.0 + pulse * 8.0) + seed.y * 3.8;
	vec2 delta = vec2((fract(track) - 0.32 - seed.z * 0.36) * gap, edge - drift);
	float shape = 1.0 - smoothstep(radius - 0.48, radius + 0.62, length(delta));
	return shape * smoothstep(0.0, 0.17, age) * (1.0 - smoothstep(0.58, 1.0, age));
}

void fragment() {
	vec2 pos = actionable ? (UV * 2.0 - 1.0) * (half_size + 25.0) : UV;
	vec2 q = abs(pos) - half_size;
	float corner = actionable ? 5.0 : 7.0;
	float d = length(max(q + corner, vec2(0.0))) + min(max(q.x, q.y) + corner, 0.0) - corner;
	float pixel = clamp(length(vec2(dFdx(d), dFdy(d))), 0.3, 2.0);
	if (d < -2.0 || d > 23.0) { discard; }
	float edge = d - 1.1;
	// Clockwise arc length, beginning at the top left.
	float w = half_size.x, h = half_size.y;
	float along = q.x > q.y ? (pos.x > 0.0 ? 2.0*w + h + pos.y : 4.0*w + 3.0*h - pos.y)
		: (pos.y > 0.0 ? 3.0*w + 2.0*h - pos.x : pos.x + w);
	float path = along / (4.0*(w+h));
	float t = TIME + phase;
	float pulse = burst * smoothstep(0.22,0.34,execution) * (1.0-smoothstep(0.38,0.85,execution));
	float travel = execution < 0.0 ? t * 0.24 * glint_speed : execution * 3.4;
	float sweep = pow(0.5 + 0.5*cos(TAU*(path-travel)), 12.0);
	float gain = max(0.0,1.0 + strength*(hover_gain-1.0));
	float line = 1.0 - smoothstep(-0.54,0.54,abs(edge)/pixel - rim_px*0.5);
	float halo = exp(-abs(edge)*0.38);
	float rim = line * (0.74 + 0.26 * sweep);
	vec3 metal = actionable ? vec3(1.0,0.46,0.045) : vec3(0.018,0.78,0.69);
	vec3 hot = actionable ? vec3(1.4,1.05,0.48) : vec3(0.50,1.25,1.10);
	float gap = 25.0 / max(0.05,density_fx*(gain+pulse));
	float glint = dust(along, edge, t * grain_speed, gap, pulse) * min(1.0, density_fx*5.0);
	ALBEDO = mix(metal,hot,clamp(0.15 + sweep + glint + strength*0.26 + pulse*0.55,0.0,1.0));
	ALPHA = clamp((rim + glint + halo*glow*(0.34 + 0.30*sweep + 0.38*pulse))*gain,0.0,1.0)
		* (1.0 - smoothstep(0.42,0.94,execution));
}
