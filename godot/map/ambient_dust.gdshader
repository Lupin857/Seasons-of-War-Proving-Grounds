shader_type canvas_item;
render_mode unshaded;

uniform vec2 bounds;
uniform float clock;
uniform float opacity;
uniform float diameter;
varying float mote_alpha;

void vertex() {
	float id = float(INSTANCE_ID) + 1.;
	float depth = fract(id*.618034);
	float phase = id * 2.399963;
	float unit = bounds.y / 1080.;
	float t = clock * (.55 + depth);
	vec2 pos = INSTANCE_CUSTOM.xy*bounds;
	vec2 border = min(pos,bounds-pos);
	float fade = smoothstep(0.,45.*unit,min(border.x,border.y));
	mote_alpha = opacity * fade * (.73+.27*sin(.62*t+phase));
	VERTEX = pos + (UV-.5) * (5.5+5.*depth) * diameter * unit;
}

void fragment() {
	vec2 p = (UV-.5)*2.;
	float d = dot(p,p);
	float feather = .65*exp(-9.*d) + .35*pow(max(0.,1.-d),3.);
	COLOR = vec4(1.,.92,.72,mote_alpha*feather);
}
