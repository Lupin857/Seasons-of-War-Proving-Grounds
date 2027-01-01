shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

#include "res://map/brass.gdshaderinc"
// Read the etched band as data. The photograph's lighting and white matte
// never become the base color or the shape of the tray.
uniform sampler2D engraving : filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec2 dimensions;
global uniform vec4 oasis_depth_tests;

float intensity(vec3 c) {
	return dot(c, vec3(0.3, 0.55, 0.15));
}

// Four shallow relief layers in the engraved border only. The floor's UV
// axes are local X and Z. The broad photographic tone stays fixed across
// this short ray, so stains and lighting don't turn into deep cavities.
float engraved_sample(vec2 uv, vec2 ray, vec2 dx, vec2 dy, float tone, float start) {
	float previous = start;
	float gap = smoothstep(.012,.135,tone-start);
	for (int i = 1; i <= 4; i++) {
		float z = float(i)*.25;
		float sample_value = intensity(textureGrad(engraving,uv-ray*z,dx,dy).rgb);
		float next_gap = smoothstep(.012,.135,tone-sample_value)-z;
		if (next_gap <= 0.) {
			return mix(previous,sample_value,gap/max(gap-next_gap,.00001));
		}
		previous = sample_value;
		gap = next_gap;
	}
	return previous;
}

void fragment() {
	// UV is a planar position in the tray's own units; UV2 follows the sweep.
	float inset = UV2.x;
	float rim = smoothstep(0.10, 0.21, UV2.y);
	vec2 well = UV / (dimensions - 0.60);
	vec2 pixels = well * vec2(1308.0, 612.0) + vec2(769.0, 388.0);
	vec2 inner = min(pixels - vec2(182.0, 146.0), vec2(1354.0, 621.0) - pixels);
	float band = (1.0 - smoothstep(-2.0, 4.0, min(inner.x, inner.y)))
		* smoothstep(0.29, 0.32, inset);
	vec2 coords = pixels / vec2(1536.0, 768.0);
	float detail = intensity(texture(engraving, coords).rgb);
	float local = intensity(textureLod(engraving, coords, 3.0).rgb);
	float depth_gain = clamp(oasis_depth_tests.x,0.,2.);
	if (depth_gain > 0.) {
		vec2 dx = dFdx(coords);
		vec2 dy = dFdy(coords);
		if (band > 0. && local-detail > .012) {
			vec3 eye = transpose(mat3(MODEL_MATRIX)) * (INV_VIEW_MATRIX * vec4(VIEW,0.)).xyz;
			vec2 slope = eye.xz / max(.5*length(eye),abs(eye.y));
			// .012 per step of the dial, well inside the .045 tray floor.
			vec2 ray = slope * (.012*depth_gain*band) * vec2(1308.,612.)
				/ ((dimensions-.60)*vec2(1536.,768.));
			detail = engraved_sample(coords,ray,dx,dy,local,detail);
		}
	}
	float cut = band * smoothstep(0.012, 0.135, local - detail);
	float glint = band * smoothstep(0.025, 0.13, detail - local);

	vec2 grain_uv = UV / 5.0 + 0.5;
	float blend = oasis_brass_env.x;
	// Stretch only the fine polish along the long axis. Keep the same
	// projection across the shell to avoid UV distortion at the bevel.
	float field = smoothstep(.265,.315,inset)*(1.-band);
	vec2 stroke_uv = mix(grain_uv,(grain_uv-.5)*vec2(.78,3.9)+.5,blend);
	vec3 metal = texture(brass, grain_uv).rgb;
	vec3 finish = texture(brass_detail,stroke_uv).rgb;
	float wear = intensity(metal);
	float channel = 1.0 - smoothstep(0.008, 0.064, abs(inset - 0.226));
	float groove = 1.0 - smoothstep(0.002, 0.009, abs(inset - 0.105));
	vec3 well_tint = mix(vec3(.35,.32,.29),vec3(.65,.62,.56),blend);
	vec3 base = mix(metal, vec3(0.50, 0.30, 0.13), 0.38) * well_tint;
	base = mix(base, vec3(0.55, 0.32, 0.11) * (0.72 + wear), rim * 0.76);
	base *= 1.0 - 0.45 * channel - 0.37 * groove;
	base *= 1.0 + mix(.62,.39,blend) * glint - mix(.81,.91,blend) * cut;

	float brush = mix(1.,.34+.16*field,blend);
	NORMAL = brushed_normal(NORMAL,VERTEX,stroke_uv,(finish.rg*2.0-1.0)*brush,.08*glint-.20*cut);
	ALBEDO = base;
	float recess = cut+.45*channel;
	float tarnish = clamp(recess+.45*groove,0.,1.);
	METALLIC = mix(clamp(.58+.16*finish.b+.14*rim-.28*cut,.25,.92),brass_alloy(tarnish),blend);
	// Let a soft reflection cross the well while keeping the rolled bead
	// slightly smoother. Avoid sharp pinpoints along its moving silhouette.
	float polish = mix(finish.b,.5,.56*blend);
	ROUGHNESS = brass_satin(mix(.57,.435,blend),polish,rim*(1.-.63*blend),recess);
	float floor_light = mix(.48,.58*oasis_brass_finish.w,blend);

	vec3 room = brass_reflection(NORMAL,VIEW,ROUGHNESS,rim*(1.-groove)*.58,blend);
	// Compress only the hot part of the reflected opening on the flat bed.
	room /= 1.+.25*blend*(1.-rim)*max(intensity(room)-.42,0.);
	RADIANCE = vec4(room * mix(floor_light,.95,rim),1.0);
	AO = 0.57 + 0.43 * smoothstep(0.16, 0.46, inset) + 0.42 * rim;
}
