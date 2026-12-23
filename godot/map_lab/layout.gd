extends RefCounted

# Table coordinates are independent of camera tilt, zoom and display size.
const Stock = preload("res://card_stock.gd")
const SIZE := Vector2(1600, 900)
const UNIT := Stock.FACE_SIZE * (114.0 / Stock.FACE_SIZE.y)
const FIELD := Vector2(310, 217)
const CARD_RATIO := UNIT.x / UNIT.y
const MAT := Vector2(744, 155)
const PAPER_Y := 0.025
const CONTACT_Y := PAPER_Y + Stock.CARD_THICKNESS * 0.5 + 0.001

static func layer(index: int) -> float:
	return CONTACT_Y + index * (Stock.CARD_THICKNESS + 0.001)

static func world(p: Vector2, height := 0.0) -> Vector3:
	var at := (p - SIZE * 0.5) / 100.0
	return Vector3(at.x, height, at.y)

static func rect(center: Vector2, dimensions: Vector2) -> Rect2:
	return Rect2(center - dimensions * 0.5, dimensions)

static func field(index: int) -> Vector2:
	return Vector2(800 + (index - 1) * 400, 450)

static func base(seat: int) -> Vector2:
	return Vector2(800, 775 if seat == 0 else 125)

static func location(index: int) -> Rect2:
	return rect(field(index), FIELD) if index < 3 else rect(base(index - 3), MAT)

static func pile(seat: int, fresh: bool) -> Vector2:
	return Vector2(293 if fresh else 174, 775 if seat == 0 else 170)

static func support(seat: int, index: int, count: int) -> Vector2:
	var step := minf(94.0, 340.0 / maxi(count - 1, 1))
	return base(seat) + Vector2(141 + step * (index - (count - 1) * 0.5), 0)

static func army(seat: int, site: int, index: int, count: int) -> Vector2:
	var delta := index - (count - 1) * 0.5
	var step := minf(73.0, 205.0 / maxi(count - 1, 1))
	return field(site) + Vector2(delta * step - 22, (176 if seat == 0 else -176) + delta * delta * 1.8)

static func stack(site: int, depth: int) -> Vector2:
	var at := location(site)
	var corner := at.end + Vector2(45, -26) if site < 3 else at.position + Vector2(52, 78)
	# Keep the rule strip clear, even when both players use the same site.
	return corner + Vector2(0, -9.0 * depth)

static func hand(index: int) -> Vector2:
	return Vector2(1344 + (index - 1) * 103, 755 + abs(index - 1) * 6)
