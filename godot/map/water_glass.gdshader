shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
varying float level;
void vertex(){ level = VERTEX.y; }
void fragment(){
	vec2 p = UV / .102;
	float r = length(p);
	// Frosted water drop stamped into the upper face.
	float d = length(p - vec2(0,.11)) - .31;
	if(p.y < -.04) d = abs(p.x)*.88 - (p.y+.55)*.46;
	float drop = 1.0-smoothstep(-.014,.014,d);
	float facet = 1.0-smoothstep(.02,.08, abs(r-.73));
	float fresnel = pow(1.0-max(0.,dot(NORMAL, VIEW)),2.0);
	vec3 glass = mix(vec3(.002,.019,.090),vec3(.004,.094,.212),smoothstep(.03,.96,r));
	glass *= mix(.15,1.0,smoothstep(.010,.037,level));
	ALBEDO = mix(glass,vec3(.148,.32,.41),drop*.91);
	EMISSION = vec3(.014,.19,.38)*(.34*facet+.38*fresnel+.01);
	ROUGHNESS = .26+.18*drop;
	SPECULAR = .32;
	ALPHA = .93+.07*max(drop,facet);
}
