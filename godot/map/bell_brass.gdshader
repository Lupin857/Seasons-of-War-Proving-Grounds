shader_type spatial;
#include "res://map/brass.gdshaderinc"

uniform sampler2D satin_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D alloy_map : filter_linear_mipmap_anisotropic, repeat_enable;
instance uniform int bell_part = 0; // BellShell, BellPlate, Striker
varying vec3 local_position;

void vertex() {
	local_position = VERTEX;
}

void fragment() {
	// Rev 2 has diameter 2. On the turned UVs the second multiplier is
	// meridian length / diameter. Complete wraps keep the back seam closed.
	float h = local_position.y;
	float r = length(local_position.xz);
	vec2 repeats = vec2(3., 1.262191);
	float wall = smoothstep(.47, .66, r);
	float hammer = .48;
	float rim = smoothstep(.76, .80, r);
	float cavity = 1. - smoothstep(.435, .458, UV2.y);
	// A dark ferrule and a satin shoulder leave the brightest reflection
	// on the pressable head when viewed from above the board.
	float seat = 1. - smoothstep(.196, .29, r);
	cavity = max(cavity, seat * mix(.88, .59, smoothstep(1.109, 1.132, h)));
	float shoulder = smoothstep(.78, .98, h);
	float satin = .042 + .098*shoulder;
	float burnish = (.66 + .34*smoothstep(.417,.57,h)) * (1.-.31*shoulder);
	if (bell_part == 1) {
		satin = .042;
		repeats = vec2(3., 1.627912);
		wall = smoothstep(.68, .89, r);
		hammer = .24;
		rim = smoothstep(.975, .998, r) + smoothstep(.222, .25, h) * smoothstep(.88, .9, r);
		// Inner well sees little of the room. Attenuate reflected light as
		// well as ambient diffuse, leaving the exposed shoulder bright.
		cavity = 1. - smoothstep(.795, .905, r);
		cavity = max(cavity, .76 * (1. - smoothstep(.003, .025, abs(h-.088))));
		// Keep a dark shoulder between the two narrow polished mouldings.
		// Brass bounced from the well reaches the exposed tapered support.
		float support = (1.-smoothstep(.57,.696,r)) * (1.-smoothstep(.28,.42,h));
		cavity *= 1.-.38*support;
		burnish = mix(.33, .83, rim) + .30*support;
	} else if (bell_part == 2) {
		satin = .042;
		repeats = vec2(1., .518475);
		wall = 1. - smoothstep(1.585, 1.656, h);
		hammer = .14;
		rim = smoothstep(.218, .238, r);
		cavity = .48 * (1. - smoothstep(.002, .034, abs(h-1.445)));
		// The edge of the turned step is less worn than the bright cap.
		float step_edge = 1.-smoothstep(.004,.028,abs(r-.204));
		burnish = mix(.44, 1.14, smoothstep(1.53, 1.595, h)) * (1.-.72*step_edge);
	}
	vec2 face_uv = UV + .5;
	vec2 side_uv = UV2 * repeats;
	vec3 field = mix(texture(brass,face_uv).rgb,texture(brass,side_uv).rgb,wall);
	float luma = dot(field,vec3(.2126,.7152,.0722));
	vec3 alloy = mix(field,vec3(luma),.37)*vec3(.66,.63,.60);
	ALBEDO = alloy * burnish * (1. - .35*cavity);
	// The shell blocks the key and fills together in this isolated stage.
	// A view-independent contact term also holds up at button resolution.
	AO = 1. - .965*cavity;
	AO_LIGHT_AFFECT = .98;
	METALLIC = mix(texture(alloy_map,face_uv).r,texture(alloy_map,side_uv).r,wall);
	float rough = mix(texture(satin_map,face_uv).r,texture(satin_map,side_uv).r,wall);
	ROUGHNESS = brass_satin(rough+satin,.51,.4*rim,.65*cavity);
	// Reconstruct each projection independently as for the water bowl.
	vec2 relief = vec2(1.,-1.)*hammer*(1.-.72*rim)/(.72*1.15);
	vec2 face_slope = texture(brass_detail,face_uv).rg*2.-1.;
	vec2 side_slope = texture(brass_detail,side_uv).rg*2.-1.;
	vec3 face_n = brushed_normal(NORMAL,VERTEX,face_uv,face_slope*relief,0.);
	vec3 side_n = brushed_normal(NORMAL,VERTEX,side_uv,side_slope*relief,0.);
	NORMAL = normalize(mix(face_n,side_n,wall));
	vec3 room = brass_reflection(NORMAL,VIEW,ROUGHNESS,rim,oasis_brass_env.x);
	RADIANCE = vec4(room*(1.-.67*cavity),1.);
}
