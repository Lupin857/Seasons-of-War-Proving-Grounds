#include "res://map/wound_release.gdshaderinc"

// All parts are in the holder's local space, even after the pole falls.
float standard_release(vec3 p) {
	return wound_release((p - vec3(0.0,0.775,0.0)) / 1.55,vec3(0.12,1.0,0.0),0.5);
}
