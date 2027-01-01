shader_type spatial;
#include "res://map/brass.gdshaderinc"

uniform sampler2D satin_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D alloy_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 slots[7];
uniform int occupied;
uniform float coin_scale = 1.;
// Local multipliers. At unity the material matches the approved sample.
uniform float bowl_hammering : hint_range(0., 2., .05) = 1.;
uniform float bowl_warmth : hint_range(.5, 1.5, .05) = 1.;
uniform float bowl_saturation : hint_range(0., 2., .05) = 1.;
uniform float bowl_brightness : hint_range(.25, 2., .05) = 1.;
uniform float bowl_reflections : hint_range(0., 2., .05) = 1.;
uniform float bowl_roughness : hint_range(.5, 2., .05) = 1.;
varying float h;

void vertex() {
	h = VERTEX.y;
}

void fragment() {
	// Diameter units. Three complete wraps about the rim meet at the rear seam.
	// Keep each tangent frame intact through the transition to the flat floor.
	vec2 flat_uv = UV + .5;
	vec2 turned = UV2 * vec2(3.,1.54);
	float wall = smoothstep(.286,.355,length(UV));
	float lip = smoothstep(.376,.396,h);
	// Arc runs from the underside to the well. The upper edge is open
	// to the room while the concave wall shades the lower interior.
	float well = smoothstep(.53,.57,UV2.y)*(1.-smoothstep(.07,.36,h));
	vec3 field = mix(texture(brass,flat_uv).rgb, texture(brass,turned).rgb, wall);
	float value = dot(field,vec3(.2126,.7152,.0722));
	vec3 alloy = mix(field,vec3(value),.265)*vec3(.71,.735,.66);
	alloy *= vec3(bowl_warmth,1.,2.-bowl_warmth);
	float neutral = dot(alloy,vec3(.2126,.7152,.0722));
	ALBEDO = clamp(mix(vec3(neutral),alloy,bowl_saturation)*bowl_brightness,0.,1.);
	ALBEDO *= 1. + .21*lip - .36*well;

	// Calibrate to the approved sample at saved F6 grain 1.15.
	vec2 relief = vec2(1.,-1.)*(.4875*bowl_hammering)*(1.-.88*lip)/(.72*1.15);
	vec2 face_slope = texture(brass_detail,flat_uv).rg*2.-1.;
	vec2 side_slope = texture(brass_detail,turned).rg*2.-1.;
	vec3 floor_n = brushed_normal(NORMAL,VERTEX,flat_uv,face_slope*relief,0.);
	vec3 wall_n = brushed_normal(NORMAL,VERTEX,turned,side_slope*relief,0.);
	NORMAL = normalize(mix(floor_n,wall_n,wall));

	METALLIC = mix(texture(alloy_map,flat_uv).r,texture(alloy_map,turned).r,wall);
	float rough = mix(texture(satin_map,flat_uv).r,texture(satin_map,turned).r,wall);
	// Broad rubbed patches follow the turned metal, with fine scratches
	// from the satin map. Keep the narrow lip highlight wide enough to sample.
	float rub = textureLod(brass,turned,5.).g;
	float polish = .5 + clamp((rub-.42)*3.,-.2,.2)*wall;
	float satin = mix(rough+.075*well,.335+.35*(rough-.32),lip);
	ROUGHNESS = clamp(brass_satin(satin,polish,0.,0.)*bowl_roughness,.1,1.);
	if (h < .070) {
		float dist = 1.;
		for (int i=0; i<occupied; i++) dist = min(dist,length(UV-slots[i]));
		ALBEDO *= mix(.09,1.,smoothstep(.083,.127,dist/coin_scale));
	}
	vec3 reflected = brass_reflection(NORMAL,VIEW,ROUGHNESS,lip,oasis_brass_env.x);
	RADIANCE = vec4(reflected*(1.-.19*well)*bowl_reflections,1.);
}
