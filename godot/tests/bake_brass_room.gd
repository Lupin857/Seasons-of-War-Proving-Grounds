extends SceneTree
# Bake once with tools/test-map.ps1 -Rendered -Script res://tests/bake_brass_room.gd.
# View-space studio surrounding the table. The opening faces the left edge of
# the tray. Dark seams between the panels break up highlights on curved rims.
func radiance(d: Vector3) -> Color:
	var wood := Color(.22,.098,.038)*(.6+.3*cos(18.*d.x)+.1*sin(59.*d.y))
	if d.z < -.08: return wood
	var az := atan2(d.y,d.x)
	var fabric := Color(.16,.105,.065)*(.72+.25*cos(9.*az+1.4*d.z)+.13*sin(23.*az))
	var x := d.x/maxf(.04,d.z)
	var y := d.y/maxf(.04,d.z)
	if d.z > .22:
		# Sunlit opening with a central support, and a narrower skylight.
		if x > -.85+.14*y and x < -.14+.16*y and absf(y-.09)<.51 and absf(x+.47)>.032:
			return Color(2.9,2.68,2.27)*(.93+.27*y)
		if x > .34 and x < .46+.14*y and absf(y+.16)<.75: return Color(1.72,1.42,.98)
		if absf(y-.84)<.08 and absf(x)<1.2: return Color(1.32,1.18,1.02)
	return wood.lerp(fabric,smoothstep(-.08,.15,d.z))

func _initialize():
	var faces: Array[Image] = []
	for face in 6:
		var img := Image.create(256,256,false,Image.FORMAT_RGBAH)
		for row in 256:
			for col in 256:
				var u := (col+.5)/128.-1.
				var v := (row+.5)/128.-1.
				var dir:Vector3 = [Vector3(1,-v,-u),Vector3(-1,-v,u),Vector3(u,1,v),Vector3(u,-1,-v),Vector3(u,-v,1),Vector3(-u,-v,-1)][face]
				var c := radiance(dir.normalized())
				c.a = 1.
				img.set_pixel(col,row,c)
		img.generate_mipmaps()
		faces.append(img)
	var cube := Cubemap.new()
	if cube.create_from_images(faces)!=OK:
		quit(1)
		return
	var result := ResourceSaver.save(cube,"res://map/brass_room.res",ResourceSaver.FLAG_COMPRESS)
	print("Baked brass room ",result)
	quit(result)
