// X blend with the original finish, Y sheen, Z abrasion, W pore depth.
global uniform vec4 oasis_wood_detail;

// Short height trace confined to recessed grain. Both pigment and normals
// use the resulting coordinate. The user can turn off all tracing at W=0.
vec2 walnut_uv(vec2 uv, vec3 eye, vec3 n, vec3 t, vec3 b) {
	vec2 pixels = vec2(textureSize(relief_map, 0));
	vec2 footprint = fwidth(uv)*pixels;
	float texel_span = max(footprint.x, footprint.y);
	float lod = log2(max(1., texel_span));
	float start = textureLod(relief_map, uv, lod).b;
	float mask = (1.-smoothstep(.35,.51,start))*(1.-smoothstep(1.4,3.,texel_span));
	if (mask <= .001) { return uv; }
	// B points toward decreasing V on the table.
	vec2 ray = vec2(-dot(eye,t),dot(eye,b))/max(.55,dot(eye,n));
	ray *= 2.2*oasis_wood_detail.x*oasis_wood_detail.w*height_strength/pixels;
	float gap = clamp((.54-start)*2.,0.,1.);
	float d = 0.;
	for (int i=0; i<4; i++) {
		float next = d+.25;
		float sample_h = textureLod(relief_map,uv+ray*next,lod).b;
		float next_gap = clamp((.54-sample_h)*2.,0.,1.)-next;
		if (next_gap <= 0.) {
			d += .25*gap/max(.0001,gap-next_gap);
			break;
		}
		d = next;
		gap = next_gap;
	}
	return uv+ray*(mask*d);
}

void walnut_finish(vec2 uv, vec3 detail, float glare_control, inout vec2 slope,
		inout vec3 pigment, inout float rough, inout float spec) {
	// Use the source grain and the photographed cross-grain tool marks.
	// Broader polish changes survive minification, hairline scuffs fade.
	float broad = textureLod(relief_map,uv,3.).b;
	float high = detail.b-broad;
	float pore = 1.-smoothstep(.29,.50,detail.b);
	float polished = smoothstep(.415,.59,broad)*(1.-pore);
	float scuff = smoothstep(.045,.19,high)*smoothstep(.015,.10,abs(detail.g-.5));
	scuff = min(1.,scuff*oasis_wood_detail.z);
	float blend = oasis_wood_detail.x;
	float sheen = sheen_strength*oasis_wood_detail.y;
	float satin = .635-.14*polished+.092*pore+.11*scuff;
	rough = mix(rough,clamp(satin,.43,.86),blend);
	// Concentrate the window response on intact varnish, keeping the
	// washed side's grain in view under the existing glare control.
	float reflectance = (.073+.098*polished)*(1.-.62*pore)*(1.-.38*scuff);
	spec = mix(spec, sheen*reflectance*2./(1.+glare_control),blend);
	pigment *= 1.+blend*(.16*high-.095*pore+.105*scuff);
	slope *= mix(vec2(1.),vec2(1.27,.77)+scuff*.47,blend);
}
