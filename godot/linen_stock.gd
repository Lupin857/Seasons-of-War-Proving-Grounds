extends RefCounted

# One seamless tile shared by every print. Alternating raised crossings imitate
# the linen emboss on paper. Slight thread drift breaks up the regular grid.
const SIZE := 128
const THREADS := 16
static var tile: ImageTexture

static func normal_map() -> Texture2D:
	if tile: return tile
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y in SIZE:
		for x in SIZE:
			var u := TAU * x / SIZE
			var v := TAU * y / SIZE
			var warp := u * THREADS + 0.33 * sin(v * 3 + sin(u * 5))
			var weft := v * THREADS + 0.28 * sin(u * 4 + cos(v * 3))
			var over := 0.5 + 0.38 * cos(warp * 0.5) * cos(weft * 0.5)
			# Broader bundles of four fibres remain visible when the finer
			# crossings merge in the mip chain. Both periods tile seamlessly.
			var across := sin(warp) * over + 0.14 * sin(0.25 * warp + 0.38 * cos(v * 2))
			var along := sin(weft) * (1.0 - over) + 0.14 * sin(0.25 * weft + 0.44 * cos(u * 3))
			var normal := Vector3(across, along, 1.0).normalized()
			image.set_pixel(x, y, Color(normal.x * 0.5 + 0.5, normal.y * 0.5 + 0.5, normal.z * 0.5 + 0.5))
	image.generate_mipmaps()
	tile = ImageTexture.create_from_image(image)
	return tile
