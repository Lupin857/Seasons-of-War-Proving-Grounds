// Lower edge of the printed type tab, copied from the browser's 750 x 728 crop.
// Coordinates are fractions of the original full 750 x 1037 print.
float caravan_tab_edge(float x, float progress) {
	float corner = sqrt(clamp(min(x,1.0-x)/0.04267,0.0,1.0));
	float bottom = mix(0.89354,0.9375,corner*(2.0-corner));
	float tab = min(clamp((x-0.35267)/0.03466,0.0,1.0),clamp((0.68733-x)/0.02866,0.0,1.0));
	return mix(1.10,(bottom+tab*0.05426)*(728.0/1037.0),progress);
}
