// x displacement, y maximum samples, z crease selectivity, w crease shading.
// Only the unprinted blue height channel drives visibility. Callers sample
// paper, ink and normals at the same hit point. The support mesh stays put.
global uniform vec4 oasis_paper_detail;

vec2 paper_uv(vec2 uv, vec2 paper_size, vec3 eye, vec3 normal_dir,
		vec3 tangent_dir, vec3 bitangent_dir) {
	float amount = oasis_paper_detail.x * height_strength;
	if (amount <= 0.) { return uv; }
	vec2 margin = min(uv,1.-uv);
	// Protect the cutout and the curling reverse side during the opening.
	float facing = dot(eye,normal_dir);
	float fade = smoothstep(.065,.092,min(margin.x,margin.y))
		* smoothstep(.38,.67,facing);
	if (fade <= 0.) { return uv; }
	// At mip 2 the largest tenth of height variations on the parchment
	// deviate from the neutral plane by approximately 0.10 or more.
	float broad = abs(textureLod(relief_map,uv,2.).b-.5);
	float threshold = .067 * oasis_paper_detail.z;
	float weight = smoothstep(threshold,threshold+.085,broad);
	if (weight <= 0.) { return uv; }
	vec2 dir = vec2(dot(eye,tangent_dir),-dot(eye,bitangent_dir));
	vec2 ray = dir / facing * (.038 * amount * weight * fade) / paper_size;
	float steps = clamp(floor(oasis_paper_detail.y+.5),3.,10.);
	// Cast through a slab centered on the paper plane. Blue 0.5 gives
	// zero shift regardless of angle, unlike a ray starting at the print.
	float delta = 1./steps;
	float last = 1.-textureLod(relief_map,uv+.5*ray,1.).b;
	for (int i=1; i<=10; i++) {
		float depth = float(i)*delta;
		vec2 pos = uv+(.5-depth)*ray;
		float gap = 1.-textureLod(relief_map,pos,1.).b-depth;
		if (gap <= 0. || float(i)>=steps) {
			return pos + ray * delta * clamp(-gap/max(last-gap,.00001),0.,1.);
		}
		last = gap;
	}
	return uv;
}
