extends SceneTree
## Offline material bake. Run via tools/test-map.ps1 -Script res://tests/bake_brass.gd
## RG encodes the outward tangent normal along increasing U/V. B is polish.
func _initialize() -> void:
	var src := Image.load_from_file("res://art/map/table/brass.png")
	var w := src.get_width()
	var h := src.get_height()
	var dst := Image.create(w,h,false,Image.FORMAT_RGB8)
	var heights := PackedFloat32Array()
	heights.resize(w*h)
	for y in h:
		for x in w:
			heights[y*w+x] = src.get_pixel(x,y).get_luminance()
	for y in h:
		for x in w:
			var i := y*w+x
			var dx := heights[y*w+(x+w-1)%w]-heights[y*w+(x+1)%w]
			var dy := heights[((y+h-1)%h)*w+x]-heights[((y+1)%h)*w+x]
			var n := Vector3(dx*1.6,dy*1.6,1).normalized()
			var polish := smoothstep(.42,.77,heights[i])
			dst.set_pixel(x,y,Color(.5+.5*n.x,.5+.5*n.y,polish))
	quit(dst.save_png("res://art/map/table/brass-detail.png"))
