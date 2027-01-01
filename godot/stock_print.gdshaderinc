#include "res://caravan_tab.gdshaderinc"
#include "res://map/tent_light.gdshaderinc"
uniform sampler2D linen : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform vec2 oasis_linen_detail; // distance strength, threads per unit multiplier
global uniform float oasis_satin;
global uniform vec4 oasis_wear;
global uniform vec4 oasis_scratches;
global uniform vec3 oasis_surface_marks; // smudge tint, dent depth, dirt opacity
global uniform vec2 oasis_scratch_detail;
global uniform vec4 oasis_finish;
global uniform vec3 oasis_polish; // Stock gloss, wear diagnostic, preview sweep gain.
// New finish blend, opening width, filtered light, intensity.
global uniform vec4 oasis_card_window;
// Opening offset, rotation in degrees, and resting strength relative to pickup.
global uniform vec3 oasis_card_direction;
uniform sampler2D wear_marks : filter_linear_mipmap_anisotropic, repeat_enable;
instance uniform vec4 wear_fold = vec4(0.);
instance uniform float studio_reverse = 0.;
instance uniform float wear_seed = -1.;

// Smooth value noise in print coordinates, stable while the card is carried.
float stock_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float stock_noise(vec2 p) {
	vec2 a = floor(p), b = smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(stock_hash(a),stock_hash(a+vec2(1,0)),b.x),
		mix(stock_hash(a+vec2(0,1)),stock_hash(a+vec2(1,1)),b.x),b.y);
}
// Only the lifted copy or preview gets full satin independent of its tilt.
instance uniform float held_satin = 0.0;
// Only Mirage supplies normalized tilt. A zero flag preserves table and studio stock.
instance uniform vec3 preview_satin = vec3(0.);
// Direction toward the key light, scaled by the requested diffuse recovery.
uniform float caravan_fold=0.0;
uniform sampler2D print_art : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// Keep mip filtering while sampling the small lettering at table distance.
uniform float footprint_scale : hint_range(0.5, 1.0) = 0.96;
uniform float print_contrast : hint_range(0.0, 0.5) = 0.08;
uniform vec4 print_tint : source_color = vec4(1.0);
uniform float paper_value : hint_range(0.0, 1.0) = 0.81;

#include "res://map/water_cost.gdshaderinc"
#include "res://map/battle_finish.gdshaderinc"

void fragment() {
#ifdef MAP_ORDER_EROSION
	// Erase the bevel and both faces together, without changing other copies.
	if (order_loss > release_time(sheet,span)) { discard; }
#endif
	// Blend by projected print size before applying the selected thread count.
	// A tighter weave should change the mip level, not the strength control.
	float aspect = 0.723 * length(MODEL_MATRIX[0].xyz) / max(length(MODEL_MATRIX[2].xyz), 0.001);
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	vec2 pitch = vec2(aspect, 1.0) * 7.0;
	float density = max(length(dx * pitch), length(dy * pitch)) * 16.0;
	float distant = smoothstep(.24,.48,density);
	float relief = mix(.22 * oasis_finish.w, .16 * oasis_linen_detail.x, distant);
	pitch *= oasis_linen_detail.y;
	vec2 footprint = pitch * (1. + .45 * distant);
	vec2 slopes = textureGrad(linen, UV * pitch, dx * footprint, dy * footprint).rg * 2.0 - 1.0;
	vec3 weave = relief * (TANGENT * slopes.x + BINORMAL * slopes.y);
	// Only the direct light sees individual threads. The satin window tracks the sheet.
	vec3 sheet_normal = NORMAL;
	NORMAL = normalize(sheet_normal + weave);
	if (caravan_fold>0.0 && UV.y>caravan_tab_edge(UV.x,caravan_fold)) {discard;}
	vec2 gx = dx * footprint_scale;
	vec2 gy = dy * footprint_scale;
	vec3 ink = textureGrad(print_art, UV, gx, gy).rgb;
	vec3 surround = 0.25 * (
		textureGrad(print_art, UV + dx, gx, gy).rgb +
		textureGrad(print_art, UV - dx, gx, gy).rgb +
		textureGrad(print_art, UV + dy, gx, gy).rgb +
		textureGrad(print_art, UV - dy, gx, gy).rgb);
	vec3 print_color = clamp(ink + clamp((ink - surround) * print_contrast, vec3(-0.02), vec3(0.02)), vec3(0.0), vec3(1.0));

	ALBEDO = stamp_price(print_color,UV) * print_tint.rgb * (OUTPUT_IS_SRGB ? paper_value : pow(paper_value, 2.2));

	ALBEDO *= tent_light((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz,.32);
#ifdef MAP_INSPECTOR
	// Local occlusion between neighbouring sheets in the fan.
	ALBEDO *= fan_transmission(UV);
#endif

	// Tilt increases the direct sun response independently of the window.
	vec3 world_normal = (INV_VIEW_MATRIX * vec4(sheet_normal, 0.0)).xyz;
	float satin = smoothstep(0.04, 0.23, length(world_normal.xz));
	ROUGHNESS = mix(0.86, 0.57, satin);
	SPECULAR = mix(0.06, 0.19, satin);

	// Preserve the earlier finish for the F6 comparison.
	float sheen = 0.;
	if (oasis_card_window.x < 1.) {
		vec3 reflected = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, sheet_normal), 0.0)).xyz;
		float across = dot(reflected, normalize(vec3(1.0, 0.0, -0.32))) - 0.067;
		sheen = exp(-145.0 * across * across) * smoothstep(0.4, 0.85, reflected.y);
		if (held_satin > 0.0) {
			float travel = across * 3.4;
			float center = 0.47 * travel * inversesqrt(1.0 + travel * travel);
			float band = dot(UV - 0.5, vec2(1.0, 0.43)) - center;
			float softbox = 0.12 + 1.04 * exp(-26.0 * band * band);
			sheen = mix(sheen, softbox, held_satin);
		}
	}
	if (oasis_card_window.x > 0.) {
		// Reference the camera axis so sliding a flat card across the table
		// doesn't turn its finish on and off. Tilt steers a single soft patch.
		vec3 ray = (INV_VIEW_MATRIX * vec4(reflect(vec3(0.,0.,-1.), sheet_normal), 0.)).xyz;
		vec2 delta = ray.xz + INV_VIEW_MATRIX[2].xz;
		float turn = radians(oasis_card_direction.y) - .31;
		vec2 axis = vec2(cos(turn), sin(turn));
		vec2 cross_axis = vec2(-axis.y,axis.x);
		vec2 swing = vec2(dot(delta,axis)-oasis_card_direction.x,dot(delta,cross_axis))*3.4;
		vec2 center = vec2(.43,.26)*swing*inversesqrt(1.+swing*swing);
		if (preview_satin.z > .5) {
			// A few degrees of inspection tilt span the whole print. Keep the
			// soft window's orientation, width, halo and intensity shared.
			vec2 travel = .54 * preview_satin.xy;
			center = vec2(dot(travel,axis)-oasis_card_direction.x,dot(travel,cross_axis));
		}
		vec2 patch_uv = vec2(dot(UV-.5,axis),dot(UV-.5,cross_axis))-center;
		vec2 spread = vec2(.29*max(.4,oasis_card_window.y),.48);
		vec2 q = patch_uv/spread;
		float d2 = dot(q,q);
		float opening = .86*exp(-d2) + .20*oasis_card_window.z*exp(-.42*d2);
		float response = mix(oasis_card_direction.z,1.,max(held_satin,satin));
		float window_light = opening*response*smoothstep(.12,.76,ray.y);
		sheen = mix(sheen,window_light*oasis_card_window.w,oasis_card_window.x);
	}
	// Only exposed fronts may carry individual marks. Reverse prints must
	// remain indistinguishable, even when a face becomes visible mid-flip.
	vec3 wear = vec3(0.);
	vec3 mark_mask = vec3(0.);
	bool reverse_side = dot(world_normal, MODEL_MATRIX[1].xyz) < 0.;
	if (wear_seed >= 0. && (!reverse_side || studio_reverse > .5)) {
		vec2 sheet_uv = reverse_side ? vec2(1.-UV.x,UV.y) : UV;
		float amount = wear_seed < .15 ? .05 : (wear_seed < .55 ? .27 : (wear_seed < .90 ? .52 : (wear_seed < .99 ? .80 : 1.)));
		if (aspect > 1.2) { amount = min(1.,amount+.18); }
		// Print-space size is fixed across world scale, tilt and Mirage zoom.
		vec2 print_size = vec2(aspect > 1.2 ? 1.446 : .723,1.);
		vec2 p = UV*print_size;
		vec2 edge = min(UV,1.-UV)*print_size;
		float pixel = max(.0001,max(length(dx*print_size),length(dy*print_size)));
		vec2 seed = vec2(41.3,87.7)*wear_seed;
		vec3 gain = oasis_wear.xyz*amount*oasis_wear.w;
		if (reverse_side) { seed += vec2(12.5,8.8); }
		float fine = stock_noise(p*186.+seed);
		float patches = stock_noise(p*32.+seed);
		// Follow the actual rounded print cut, including the inset bevel.
		float radius = .03615;
		vec2 q = radius-edge;
		float dist = max(0.,radius-(aspect > 1.2 ? .0028 : .00045)-length(max(q,vec2(0.)))-min(max(q.x,q.y),0.));
		float corner_id = dot(step(vec2(.5),sheet_uv),vec2(1.,2.));
		float primary = float(corner_id == mod(floor((wear_seed*65535.+.5)/32.),4.));
		float corner = (1.-smoothstep(.033,.115,length(edge))) *
			(.12+.48*stock_hash(seed+corner_id)+.63*primary);
		float fray = smoothstep(.66,.94,patches*.73+fine*.39);
		float nick = smoothstep(.79,.98,stock_noise(p*71.+seed)*.71+fine*.42);
		float depth = (.002+.006*fray+.003*nick)*corner+.002*fray+.003*nick;
		float fiber = 1.-smoothstep(depth-.5*pixel,depth+.5*pixel+.0007,dist);
		fiber *= clamp(corner*(.6+fine)+fray*.72+nick,0.,1.)*(.51+.49*fine);
		// Fade isolated chips as the print shrinks below preview size.
		// Long creases have their own coverage filter below.
		fiber *= 1.-smoothstep(.002,.0045,pixel);

		// Sample a continuous field. One handling history determines pressure
		// and orientation, another adds occasional cross-grain abrasion.
		vec2 offset = vec2(stock_hash(seed),stock_hash(seed+3.7));
		float angle = stock_hash(seed+4.6)*6.28318;
		vec2 axis = vec2(cos(angle),sin(angle));
		mat2 spin = mat2(axis,vec2(-axis.y,axis.x));
		float scale = mix(.46,.96,stock_hash(seed+7.));
		vec2 m = spin*p*scale;
		vec2 mx = spin*(dx*print_size)*scale;
		vec2 my = spin*(dy*print_size)*scale;
		vec4 marks = textureGrad(wear_marks,m+offset,mx,my);
		float grit = stock_hash(seed+8.);
		vec4 extra = textureGrad(wear_marks,m.yx*.76-offset,mx.yx*.76,my.yx*.76);
		marks = max(marks,extra*smoothstep(.48,.93,grit));
		float force = marks.r*(.77+.22*amount+.28*grit);
		float hair = smoothstep(.22,.4,force);
		float surface = smoothstep(.48,.68,force);
		float deep = smoothstep(.78,.97,force);
		float scratch = marks.r*dot(vec4(1.-hair,hair-surface,surface-deep,deep),oasis_scratches);
		float ink_loss = scratch*(.045*surface+.32*deep);
		float stock_age = amount*oasis_wear.w;
		float dent = marks.g*min(4.,stock_age*oasis_surface_marks.y);
		float speck = marks.a*stock_age*oasis_surface_marks.z;
		float handling = .18+.82*(1.-smoothstep(.015,.19,dist));
		float thumb = (.24+.76*handling)*marks.b*(.65+.55*patches);
		float stain = thumb*stock_age*oasis_surface_marks.x;
		// Structural folds span a full chord. The distance field continues
		// through the cut so no mark ends in the middle of a face.
		vec2 chord = (wear_fold.zw-wear_fold.xy)*print_size;
		vec2 perpendicular = vec2(-chord.y,chord.x)/max(.0001,length(chord));
		float lateral = dot((sheet_uv-wear_fold.xy)*print_size,perpendicular);
		float crease = step(.001,length(chord))*(1.-smoothstep(.0003,.0015+pixel,abs(lateral)));
		crease *= min(1.,.0015/pixel)*(.35+.65*fine);
		fiber = max(fiber,crease*.68);
		// Recover relief from the local mask gradient in screen space.
		float depression = scratch*.048*min(gain.x,1.5)*oasis_scratch_detail.y + dent*.88;

		vec2 grad = vec2(dFdx(depression),dFdy(depression));
		float readable = aspect > 1.2 ? .7 : (.45+.55*smoothstep(.08,.15,UV.y))*(1.-.7*smoothstep(.55,.65,UV.y));
		wear = clamp(vec3(scratch*readable,thumb*readable,fiber)*gain,0.,1.);
		float polish = clamp(dot(wear,vec3(.65,.55,1.)),0.,1.);
		vec2 ridge = perpendicular*sign(lateral)*crease*.09*min(gain.z,1.);
		if (reverse_side) { ridge.y *= -1.; }
		vec3 normal_delta = vec3(grad.x,-grad.y,0.)*readable + TANGENT*ridge.x+BINORMAL*ridge.y;
		NORMAL = normalize(NORMAL-weave*polish+normal_delta);
		// Pits retain the print colour. The recessed centre catches less light.
		float cavity = min(dent*sqrt(readable),1.);
		ALBEDO *= 1.-.38*cavity;
		ALBEDO *= 1.-vec3(.14,.18,.22)*min(stain*readable,1.);
		vec3 soil = vec3(.09,.039,.012)*(.65+.55*fine);
		ALBEDO = mix(ALBEDO,soil,min(.94,speck*.94*sqrt(readable)));
		mark_mask = clamp(vec3(max(stain*readable,wear.y),cavity,speck),0.,1.);
		// Broken coating scatters diffuse light even outside the highlight.
		// Zero restores the previous ink loss. Keep micro-abrasions faint.
		float scuff = scratch*(.022+.065*hair+.09*surface)*oasis_scratch_detail.x;
		ALBEDO = mix(ALBEDO,vec3(.78,.72,.61),clamp((ink_loss+scuff)*readable*gain.x,0.,.6));
		ALBEDO = mix(ALBEDO,vec3(.86,.82,.73)*(.86+.14*fine),wear.z*.94);
		ROUGHNESS = clamp(ROUGHNESS + dot(wear,vec3(.10,-.31,.15)),.25,1.);
		// The clear finish flashes in the existing window reflection.
		sheen *= 1.+wear.x*(1.2+5.8*smoothstep(.34,.95,sheen));
		// Oily patches polish the linen and concentrate the window reflection.
		sheen *= 1.+wear.y*(3.6*smoothstep(.04,.65,sheen)-.52);
		if (!reverse_side && oasis_battle_finish.x > 0.) {
			if (any(greaterThan(battle_finish,vec4(0.)))) {
				vec4 added = battle_marks(UV,print_size,pixel,dist,fine,patches,seed,extra.r);
				float rub = clamp(added.z*readable,-.72,.86);
				float groove = min(1.,added.x*readable*oasis_wear.x);
				float chip = clamp(added.w*oasis_wear.z,0.,1.);
				// Hairlines flash in the reflected window. Only the selected
				// fraction of the strokes scatter light away from the window.
				float exposed = added.y*readable*oasis_scratch_detail.x*oasis_wear.x;
				ALBEDO = mix(ALBEDO,vec3(.66,.63,.56),clamp(chip+exposed+.026*max(0.,rub),0.,.89));
				ROUGHNESS = clamp(ROUGHNESS+.32*rub+.16*chip,.18,1.);
				sheen *= 1.-.82*rub+groove*(1.5+6.*smoothstep(.12,.85,sheen))*oasis_scratch_detail.y;
				wear.x = max(wear.x,groove+.15*abs(rub));
				wear.z = max(wear.z,chip);
			}
			if (pickup_oil.z > 0.) {
				vec2 grip = (UV-pickup_oil.xy)*print_size*vec2(10.,7.);
				float oil = (1.-smoothstep(.14,1.,length(grip)+.25*patches))*pickup_oil.z;
				oil *= oasis_battle_detail.z*oasis_wear.y*oasis_wear.w*oasis_battle_finish.x;
				sheen *= 1.+oil*(.6+.48*fine);
				ROUGHNESS = max(.24,ROUGHNESS-.23*oil);
				mark_mask.x = max(mark_mask.x,oil);
			}
		}
	}
	// Lift the soft finish after wear so scratches retain their flash thresholds.
	sheen *= 1. + .25 * oasis_card_window.x;
	SPECULAR = clamp(SPECULAR*oasis_polish.x,0.,1.);
	// Mirage's separate viewport already follows the pointer through tilt.
	if (preview_satin.z > .5) {
		sheen *= oasis_polish.z;
	}
	EMISSION = vec3(1.0, 0.94, 0.83) * oasis_satin * oasis_polish.x * sheen * (OUTPUT_IS_SRGB ? 0.042 : 0.014);
	if (oasis_polish.y > .5) {
		ALBEDO = vec3(.016);
		EMISSION = vec3(wear.x*3.,0.,wear.z*1.5) + vec3(0.,.65,0.)*mark_mask.x
			+ vec3(0.,1.6,2.)*mark_mask.y + vec3(2.,.64,.04)*mark_mask.z;
	}
#ifdef MAP_ORDER_EROSION
	if (upper_face < 0.99) {
		ALBEDO = vec3(0.075,0.043,0.025);
		ROUGHNESS = 0.91;
		SPECULAR = 0.045;
		EMISSION = vec3(0.0);
	}
#endif
}
