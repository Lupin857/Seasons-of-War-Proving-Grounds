shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec2 half_size;
uniform float corner = 7.0;
uniform float phase;
uniform float strength = 0.0;
uniform float opacity = 0.0;
uniform bool actionable = false;
uniform float execution = -1.0;
uniform float rim_px = 1.4;
uniform float glow = 1.0;
uniform float glint_speed = 1.0;
uniform float hover_gain = 1.5;
uniform float burst = 1.0;

void fragment() {
	vec2 pos = actionable ? (UV * 2.0 - 1.0) * (half_size + 25.0) : UV;
	vec2 q = abs(pos) - half_size;
	float d = length(max(q + corner, vec2(0.0))) + min(max(q.x, q.y) + corner, 0.0) - corner;
	float pixel = clamp(length(vec2(dFdx(d), dFdy(d))), 0.3, 2.0);
	if (d < -2.0 || d > 23.0) { discard; }
	float edge = d;
	// Clockwise arc length, beginning at the top left.
	float w = half_size.x, h = half_size.y;
	float along = q.x > q.y ? (pos.x > 0.0 ? 2.0*w + h + pos.y : 4.0*w + 3.0*h - pos.y)
		: (pos.y > 0.0 ? 3.0*w + 2.0*h - pos.x : pos.x + w);
	float path = along / (4.0*(w+h));
	float t = TIME + phase;
	float pulse = burst * smoothstep(0.22,0.34,execution) * (1.0-smoothstep(0.38,0.85,execution));
	float travel = execution < 0.0 ? t * 0.24 * glint_speed : min(execution,0.35) * 3.4 + max(0.0,execution-0.35)*0.24*glint_speed;
	float sweep = pow(0.5 + 0.5*cos(TAU*(path-travel)), 12.0);
	float gain = max(0.0,1.0 + strength*(hover_gain-1.0));
	float line = 1.0 - smoothstep(-0.54,0.54,abs(edge)/pixel - rim_px*0.5);
	float halo = exp(-abs(edge)*0.38);
	float rim = line * (0.74 + 0.26 * sweep);
	vec3 metal = vec3(1.0,0.46,0.045);
	vec3 hot = vec3(1.4,1.05,0.48);
	float glow_alpha = rim + halo*glow*(0.34 + 0.30*sweep + 0.38*pulse);
	vec3 color = mix(metal,hot,clamp(0.15 + sweep + strength*0.26 + pulse*0.55,0.0,1.0));
	ALBEDO = color;
	ALPHA = clamp(glow_alpha*gain,0.0,1.0) * (1.0-smoothstep(18.0,23.0,d))
		* opacity;
}
