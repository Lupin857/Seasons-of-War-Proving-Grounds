shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec2 half_size;
uniform float phase;
uniform float strength = 0.0;
uniform float opacity = 0.0;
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
// Live Mirage settings: wind, turbulence, gold conversion seconds, cursor radius.
uniform vec4 air = vec4(1.0, 0.35, 0.525, 120.0);
uniform vec4 pointer_flow;
uniform vec2 view_size;

vec3 grains(float cell) {
	vec3 p = fract((cell + phase) * vec3(0.1031, 0.11369, 0.13787));
	p += dot(p, p.yzx + 19.19);
	return fract((p.xxy + p.yzz) * p.zyx);
}

// Project the Mirage eddies into the edge's tangent and normal. Each grain
// can drift into adjacent cells without being cut off at a cell boundary.
vec4 dust(float along, float edge, float time, vec2 flow, float pulse, float pixel, vec3 light) {
	vec4 result = vec4(0.0);
	float density = min(1.0,density_fx) * (0.68 + 0.29*strength + 0.44*pulse);
	float pitch = 6.8 / max(1.0,density_fx);
	float track = along / pitch;
	for (int i = -1; i <= 1; ++i) {
		float cell = floor(track) + float(i);
		vec3 seed = grains(cell);
		float cycle = time / (grain_life * (0.67 + 0.33*seed.y)) + seed.x;
		vec3 roll = grains(cell + floor(cycle)*71.0);
		float age = fract(cycle);
		float active_grain = clamp((density-roll.x)*9.0,0.0,1.0);
		float radius = grain_size * mix(0.27,0.56,seed.z) * mix(1.0,0.63,age);
		vec2 travel = flow * age * (0.55 + 0.45*roll.z);
		travel.x = clamp(travel.x + (seed.y-0.5)*2.0*age,-pitch*0.88,pitch*0.88);
		travel.y += 1.1 + age*(6.5 + 4.0*seed.z + strength*1.3 + pulse*3.2);
		vec2 offset = vec2((track - cell - 0.24 - roll.y*0.52)*pitch, edge) - travel;
		float width = pixel * 0.60;
		float alpha = 1.0 - smoothstep(radius-width,radius+width,length(offset));
		alpha *= active_grain * smoothstep(0.0,0.1,age) * (1.0-smoothstep(0.46,1.0,age));
		vec3 gold = mix(vec3(0.65,0.39,0.15), vec3(1.0,0.88,0.61), seed.z);
		float fade = smoothstep(0.0,max(0.001,air.z*(0.7+0.6*seed.y)),age*grain_life);
		if (alpha > result.a) { result = vec4(mix(light,gold,fade),alpha); }
	}
	return result;
}

void fragment() {
	vec2 pos = actionable ? (UV * 2.0 - 1.0) * (half_size + 25.0) : UV;
	vec2 q = abs(pos) - half_size;
	float corner = actionable ? 5.0 : 7.0;
	float d = length(max(q + corner, vec2(0.0))) + min(max(q.x, q.y) + corner, 0.0) - corner;
	float pixel = clamp(length(vec2(dFdx(d), dFdy(d))), 0.3, 2.0);
	mat2 local_axes = mat2(dFdx(pos), dFdy(pos)*sign(dFdy(SCREEN_UV.y)));
	if (d < -2.0 || d > 23.0) { discard; }
	float edge = d - 1.1;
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
	float clock = t * grain_speed;
	vec2 p = SCREEN_UV * view_size;
	vec2 field = p / max(1.0,view_size.y * 0.29);
	vec2 eddy = vec2(sin(field.y*15.0-clock*3.5),cos(field.x*17.0+clock*2.8))
		+ 0.36 * vec2(cos(field.y*35.0),sin(field.x*41.0));
	float influence = 1.0 - smoothstep(0.0,max(1.0,air.w),distance(p,pointer_flow.xy));
	vec2 wind = air.x * vec2(1.6*sin(clock*1.7),-5.5) + eddy * air.y*5.0 + pointer_flow.zw * influence*19.0;
	vec2 local = local_axes * wind / pixel;
	vec2 normal = q.x > q.y ? vec2(sign(pos.x),0.0) : vec2(0.0,sign(pos.y));
	vec2 flow = vec2(dot(local,vec2(-normal.y,normal.x)),dot(local,normal));
	flow = clamp(flow,vec2(-9.0,-5.0),vec2(9.0,11.0));
	vec4 sand = dust(along,edge,clock,flow,pulse,pixel,hot);
	float wisp = sin(along*0.097 + clock*2.2 + flow.x*0.14) + 0.5*sin(along*0.26 - clock*3.3);
	float stream = max(0.6,4.4 + flow.y*0.35 + wisp*1.7);
	sand.a += min(density_fx,1.0) * (0.06 + 0.07*strength) * exp(-abs(edge-stream)*0.5) * (0.52 + wisp*0.30);
	sand.rgb = mix(vec3(1.0,0.69,0.2),sand.rgb,smoothstep(0.12,0.35,sand.a));
	float glow_alpha = rim + halo*glow*(0.34 + 0.30*sweep + 0.38*pulse);
	vec3 color = mix(metal,hot,clamp(0.15 + sweep + strength*0.26 + pulse*0.55,0.0,1.0));
	ALBEDO = mix(color,sand.rgb,sand.a/max(0.001,sand.a + glow_alpha));
	ALPHA = clamp((glow_alpha + sand.a)*gain,0.0,1.0) * (1.0-smoothstep(18.0,23.0,d))
		* opacity;
}
