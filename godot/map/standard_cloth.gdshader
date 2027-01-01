shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform sampler2D weave : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D print_face : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D weave_relief : filter_linear_mipmap_anisotropic, repeat_disable;
uniform float normal_strength : hint_range(0.,3.) = 1.;
uniform float height_strength : hint_range(0.,3.) = 1.;
#include "res://map/standard_panel.gdshaderinc"
#include "res://map/standard_release.gdshaderinc"
instance uniform float sand_loss = 0.0;
varying vec3 holder_point;
uniform float cloth_thickness = .005;

void vertex() {
	if (UV2.x >= 0.) {
		vec2 q = UV;
		VERTEX += sheet(q) - vec3((q.x-.5)*.45,-UV2.y,0.);
		vec3 down = sheet(q+vec2(0,.025))-sheet(q-vec2(0,.025));
		vec3 right = sheet(q+vec2(.028,0))-sheet(q-vec2(.028,0));
		NORMAL = normalize(cross(down,right));
		VERTEX += NORMAL*(COLOR.r-.5)*cloth_thickness;
	} else {
		int pin = int(round(UV2.y));
		vec3 motion = panel[pin]-vec3((float(pin)-8.)*.028125,0.,0.);
		float arm = abs(UV.y*2.-1.);
		VERTEX += motion*(.48*smoothstep(.75,.875,arm)+.52*smoothstep(.875,1.,arm));
		// Keep the inner strap against the brass at every thickness.
		VERTEX += NORMAL*COLOR.r*cloth_thickness*.8;
	}
	holder_point = VERTEX;
}

// Derive a fabric frame from the deformed face, including the loop backs.
// The textile bake's green channel points toward decreasing V.
vec3 fibre_normal(vec3 n, vec3 pos, vec2 uv, vec2 slope, float height) {
	vec3 x = cross(dFdy(pos),n);
	vec3 y = cross(n,dFdx(pos));
	float det = dot(x,dFdx(pos));
	vec3 u = x*dFdx(uv.x) + y*dFdy(uv.x);
	vec3 v = x*dFdx(uv.y) + y*dFdy(uv.y);
	u *= inversesqrt(max(dot(u,u),1e-18));
	v *= inversesqrt(max(dot(v,v),1e-18));
	vec3 relief = (x*dFdx(height)+y*dFdy(height))/max(abs(det),1e-10);
	relief /= max(1.,length(relief)/.45);
	return normalize(n + sign(det)*(normal_strength*(slope.x*u-slope.y*v) - relief));
}

void fragment() {
	if (sand_loss > 0.0 && sand_loss >= standard_release(holder_point)) { discard; }
	// Use the crescent/star and sun from the top-right of the actual order backs.
	float length_down = UV2.y;
	vec2 mark_uv = vec2(UV.x-.5,(length_down-.255)/.67)*144.0;
	vec3 gold = texture(print_face,(vec2(651.5,99.5)+mark_uv)/vec2(750.,1050.)).rgb;
	float mark = step(0.,UV2.x)*smoothstep(.10,.42,gold.g) * (1.0-smoothstep(44.,51.,length(mark_uv)));
	float tab = 1.-step(0.,UV2.x);
	vec2 cloth_uv = mix(vec2(.32+UV.x*.10,.11+length_down),
		vec2(.35+.008*UV.x,.2+.19*UV.y),tab);
	vec3 cloth = texture(weave,cloth_uv).rgb;
	vec3 grain = texture(weave_relief,cloth_uv).rgb;
	float border = min(min(UV.x,1.-UV.x),1.45*min(UV.y,1.-UV.y));
	float seam = 1.0-smoothstep(.016,.027+fwidth(border)*.35,border);
	if (tab > .5) {
		// A sewn join near the hem, with a shaded return behind the rod.
		seam = .55*(1.-smoothstep(.002,.006,abs(UV.y-.985)));
		cloth *= (.54+.61*smoothstep(.25,.52,UV.y)) *
			(1.-.46*smoothstep(.63,.89,UV.y)) * (.7+.3*sin(UV.x*3.14159));
	}
	// Keep the folds visible under the embroidery. Fade individual strands
	// once they would flicker at the actual on-board size.
	float phase = 78.*UV.x+120.*length_down;
	float thread = cos(phase)*(1.-smoothstep(1.4,3.1,fwidth(phase)));
	float embroidery = max(seam*.82,mark);
	float height = height_strength*((grain.b-.5)*.0018 + embroidery*(.0017+.00024*thread));
	if (dot(NORMAL,VIEW)<0.0) NORMAL = -NORMAL;
	NORMAL = fibre_normal(NORMAL,VERTEX,cloth_uv,(grain.rg*2.-1.)*(1.-.65*embroidery),height);
	ALBEDO = mix(cloth*1.52+.005,vec3(.92,.57,.215)*(.96+.04*thread),embroidery);
	ROUGHNESS = clamp(.91-.26*embroidery-.15*(grain.b-.5),.54,.98);
	SPECULAR = .19+.15*embroidery;
}
