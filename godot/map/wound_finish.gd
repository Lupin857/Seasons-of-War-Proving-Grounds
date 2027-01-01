extends RefCounted

# Each face uses its own slice of the wood atlas. Build the relief once at
# four times the usual projected cube size and filter it down for distant cards.
const WOOD := preload("res://art/wound-wood.webp")
const SIDE := 64

static func material() -> ShaderMaterial:
	var grain := WOOD.get_image()
	if grain.is_compressed(): grain.decompress()
	grain.resize(3 * SIDE, 2 * SIDE, Image.INTERPOLATE_LANCZOS)
	var packed := Image.create(grain.get_width(), grain.get_height(), false, Image.FORMAT_RGBA8)
	for face in 6:
		var corner := Vector2i(face % 3, floori(face / 3.0)) * SIDE
		var height := grain.get_region(Rect2i(corner, Vector2i.ONE * SIDE))
		# The red channel stores fibre brightness. Clamp differences to this
		# face so a neighbouring face never produces a ridge on the bevel.
		for y in SIDE:
			for x in SIDE:
				var dx := height.get_pixel(maxi(0,x-1),y).r - height.get_pixel(mini(SIDE-1,x+1),y).r
				var dy := height.get_pixel(x,maxi(0,y-1)).r - height.get_pixel(x,mini(SIDE-1,y+1)).r
				var n := Vector3(dx * 1.25, dy * 1.25, 1).normalized() * 0.5 + Vector3.ONE * 0.5
				packed.set_pixel(corner.x+x,corner.y+y,Color(n.x,n.y,n.z,height.get_pixel(x,y).r))
	packed.generate_mipmaps()
	var finish := ShaderMaterial.new()
	finish.shader = preload("res://map/wound_finish.gdshader")
	finish.set_shader_parameter("relief",ImageTexture.create_from_image(packed))
	return finish
