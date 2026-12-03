extends RefCounted

const Shape = preload("res://card_shape.gd")
const RATIO := Shape.SIZE.y/Shape.SIZE.x
const CROP_RATIO := 728.0/750.0
const FOLD_TIME := .30

static func width(viewport_size: Vector2) -> float:
	if viewport_size.x<=640 and viewport_size.y>viewport_size.x:
		# Three market cards across; four cropped market rows between the seats.
		return floorf(maxf(45,minf((viewport_size.x-32)/3,(viewport_size.y-200)/(4*CROP_RATIO+.45))))
	# The overview camera frames this span at the center of the physical Shop.
	var visible_world_height := maxf(9.525,15.24*viewport_size.y/maxf(1,viewport_size.x))
	return Shape.SIZE.x*viewport_size.y/visible_world_height
