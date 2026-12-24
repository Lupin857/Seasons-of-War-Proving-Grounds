shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
uniform sampler2D brass : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 slots[7];
uniform int occupied;
varying float h;
void vertex() { h = VERTEX.y; }
void fragment(){
	float r = length(UV);
	float a = atan(UV.y, UV.x);
	vec3 texture_color = texture(brass,UV * .45 + .5).rgb;
	float rim = smoothstep(.195,.232,h);
	float wall = smoothstep(.065,.09,h)*(1.0-smoothstep(.18,.208,h));
	float diamonds = abs(fract(a * 6.36620) - .5) + abs((h-.136)*6.3);
	float cut = (1.0-smoothstep(.035,.084,abs(diamonds-.43))) * wall;
	cut += (1.0-smoothstep(.002,.005,abs(r-.455))) * rim;
	float glint = pow(max(0.0,cos(a*88.0)),3.0)*rim;
	vec3 metal = mix(texture_color, vec3(.45,.27,.10),.35);
	metal *= mix(.32,.92,rim);
	metal *= 1.0 - .71*cut + .31*glint;
	metal *= mix(1.0,.59,smoothstep(.29,.37,r)*(1.0-smoothstep(.07,.178,h)));
	if(h < .070) {
		float dist = 1.0;
		for(int i=0; i<occupied; i++) dist = min(dist,length(UV-slots[i]));
		metal *= mix(.09,1.0,smoothstep(.083,.127,dist));
	}
	ALBEDO = metal;
	METALLIC = .65;
	ROUGHNESS = .49-.16*rim + .2*cut;
}
