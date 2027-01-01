// Shared mapped ink. Compact descriptors are written only to exposed faces.
global uniform vec4 oasis_battle_finish; // intensity, cloud, polish, length
global uniform vec4 oasis_battle_detail; // chip scale, corner lift, oil, duration
instance uniform vec4 battle_finish = vec4(0.); // rub, polish, strokes, chips
instance uniform vec4 scratch_a = vec4(0.);
instance uniform vec4 scratch_b = vec4(0.);
instance uniform vec4 scratch_c = vec4(0.);
instance uniform vec4 chips_a = vec4(0.);
instance uniform vec4 chips_b = vec4(0.);
instance uniform vec4 pickup_oil = vec4(0.);

// x: reflective groove. y: exposed print. z: micro-roughness. w: fibre.
vec4 battle_marks(vec2 uv, vec2 size, float pixel, float dist, float fine,
		float patches, vec2 seed, float threads) {
	vec4 result = vec4(0.);
	float close_up = 1.-smoothstep(.003,.009,pixel);
	if (battle_finish.x > 0.) {
		// Two scales of feathered rub patches. Coating damage accumulates
		// gradually from the same seed rather than shifting between battles.
		vec2 q = (uv-.5)*vec2(1.6,1.1);
		float center = 1.-smoothstep(.08,.78,length(q));
		float cloud = stock_noise(uv*size*6.+seed);
		float region = smoothstep(.25,.78,cloud*.72+patches*.28)*(.24+.76*center);
		float matte = region*battle_finish.x*oasis_battle_finish.y;
		float gloss = smoothstep(.52,.82,1.-cloud*.8+fine*.15)*battle_finish.y*oasis_battle_finish.z;
		result.z = clamp(matte-gloss,-.75,.82);
		result.x = threads*matte*close_up*oasis_scratches.x*1.6;
	}
	if (close_up > 0.) {
		for (int i=0; i<min(12,int(battle_finish.z)); i++) {
			int bits = int(i<4?scratch_a[i%4]:(i<8?scratch_b[i%4]:scratch_c[i%4]));
			vec2 delta = (uv-vec2(float(bits&63),float((bits>>6)&63))/63.)*size;
			float half_len = (.04+.025*float((bits>>17)&7))*oasis_battle_finish.w;
			if (half_len<=0. || dot(delta,delta)>half_len*half_len) { continue; }
			float angle = float((bits>>12)&31)*.09817477;
			vec2 axis = vec2(cos(angle),sin(angle));
			float along = dot(delta,axis)/half_len;
			float across = dot(delta,vec2(-axis.y,axis.x));
			float pressure = .25+.25*float((bits>>20)&3);
			float wave = sin(8.*along+float(bits&15))*sin(3.*along+angle);
			float taper = (1.-smoothstep(.58,1.,abs(along)));
			float flow = mix(1.,smoothstep(-.66,.2,wave),float(bits%5!=0));
			float width = (.00013+.00042*pressure)*taper;
			float line = 1.-smoothstep(width-.52*pixel,width+.52*pixel,abs(across+.00032*wave));
			line *= min(1.,2.*width/pixel)*flow*pressure*close_up;
			result.x = max(result.x,line);
			int visibility = bits>>22;
			result.y = max(result.y,line*(visibility==3?.38:(visibility==2?.11:0.)));
		}
	}
	if (dist < .055 && oasis_battle_detail.x > 0.) {
		for (int i=0; i<min(8,int(battle_finish.w)); i++) {
			int bits = int(i<4?chips_a[i%4]:chips_b[i%4]);
			int side = bits&3;
			vec2 edge_uv = (side%2==0)?uv:uv.yx;
			float across = (side==0 || side==3)?edge_uv.y:1.-edge_uv.y;
			if (across > .09) { continue; }
			float along = abs(edge_uv.x-float((bits>>2)&1023)/1023.);
			float radius = float((bits>>12)&63)*.001*oasis_battle_detail.x;
			float impact = float(bits>>18)/63.;
			float edge = 1.-smoothstep(.2,1.,along/max(.0001,radius));
			float depth = edge*(.001+.010*impact)*(.25+.9*fine+.45*patches);
			float chip = 1.-smoothstep(depth-.6*pixel,depth+.6*pixel+.0006,dist);
			result.w = max(result.w,chip*min(1.,depth/pixel)*(.38+.48*fine));
		}
	}
	return result*oasis_battle_finish.x*oasis_wear.w;
}
