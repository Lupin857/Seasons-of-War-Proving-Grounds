extends RefCounted

# Keep the preview inward, but avoid flipping back and forth among cards
# immediately around the middle of the screen.
const CENTER_BUFFER := 0.04
var side := 0
var next_side := 0

func beside(area: Rect2, bounds: Vector2, ratio: float, gap: float) -> Rect2:
	var margin := minf(12, bounds.x * 0.02)
	var left := area.position.x - margin
	var right := bounds.x - margin - area.end.x
	var room := maxf(left, right)
	var height := minf(bounds.y * 0.34, maxf(1, room) / ratio)
	var size := Vector2(height * ratio, height)
	var spacing := clampf(gap, 0, maxf(0, room - size.x))
	var preferred := right if side == 1 else left
	next_side = side
	var offset := area.get_center().x - bounds.x * 0.5
	if side == 0 or preferred < size.x + spacing - 0.01 or absf(offset) > bounds.x * CENTER_BUFFER:
		next_side = 1 if right >= left else -1
	var x := area.end.x + spacing if next_side == 1 else area.position.x - spacing - size.x
	var y := clampf(area.get_center().y - height * 0.5, margin, bounds.y - margin - height)
	return Rect2(Vector2(x, y), size)
