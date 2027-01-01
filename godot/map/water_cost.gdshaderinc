// Only the blue enamel inside Map cost medallions receives the watermark.
// The printed price and outline are neutral and remain untouched.
uniform sampler2D water_stamp : filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool has_water_price = false;

vec3 stamp_price(vec3 ink, vec2 uv) {
	if (!has_water_price) return ink;
	vec2 offset = uv*vec2(750.0,1037.0)-vec2(679.0,966.0);
	vec2 stamp = .5+offset/155.0;
	vec2 gx = dFdx(stamp), gy = dFdy(stamp);
	if (dot(offset,offset) > 49.0*49.0) return ink;
	float blue = smoothstep(.024,.068,ink.b-max(ink.r,ink.g));
	float waves = textureGrad(water_stamp,stamp,gx,gy).r;
	vec3 field = mix(vec3(.038,.069,.122),vec3(.19,.25,.35),waves);
	if (OUTPUT_IS_SRGB) field = pow(field,vec3(1.0/2.2));
	return mix(ink,field,blue*.78);
}
