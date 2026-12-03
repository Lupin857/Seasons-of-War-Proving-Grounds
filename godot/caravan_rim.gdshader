shader_type spatial;
render_mode diffuse_lambert;
#include "res://caravan_tab.gdshaderinc"
uniform float caravan_fold=0.0;
varying vec2 card_uv;
void vertex(){
	card_uv=vec2(VERTEX.x/1.29+0.5,VERTEX.z/1.784+0.5);
}
void fragment(){
	if(card_uv.y>caravan_tab_edge(card_uv.x,caravan_fold)){discard;}
	ALBEDO=vec3(0.082,0.051,0.021);
	ROUGHNESS=1.0;
}
