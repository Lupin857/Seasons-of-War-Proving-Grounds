shader_type canvas_item;
render_mode unshaded;
#include "res://caravan_tab.gdshaderinc"
uniform float caravan_fold=0.0;
uniform float slice_top=0.0;
uniform float slice_height=1.0;
void fragment(){
	if(caravan_fold>0.0 && UV.y>slice_top+slice_height*caravan_tab_edge(UV.x,caravan_fold)){discard;}
}
