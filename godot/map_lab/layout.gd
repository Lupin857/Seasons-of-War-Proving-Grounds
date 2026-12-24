extends RefCounted

# Table coordinates are independent of camera tilt, zoom and display size.
const Stock = preload("res://card_stock.gd")
const TileStock = preload("res://map/tile_stock.gd")
const SIZE := Vector2(1600, 900)
const UNIT := Stock.FACE_SIZE * (158.0 / Stock.FACE_SIZE.y)
const FIELD := Vector2(UNIT.x * 2.0, UNIT.y)
const HAND_SCALE := 1.54
const SUPPORT_GAP := 12.0
const CARD_RATIO := UNIT.x / UNIT.y
const MAT := Vector2(744, UNIT.y + 16)
const FIELD_Y := 439.0
const ARMY_OFFSET := 152.0
const PAPER_Y := 0.025
const MAT_THICKNESS := 0.022
const CONTACT_Y := PAPER_Y + TileStock.CARD_THICKNESS - TileStock.FACE_Y + 0.001

static func layer(index: int) -> float:
	return CONTACT_Y + index * (TileStock.CARD_THICKNESS + 0.001)

static func world(p: Vector2, height := 0.0) -> Vector3:
	var at := (p - SIZE * 0.5) / 100.0
	return Vector3(at.x, height, at.y)

static func rect(center: Vector2, dimensions: Vector2) -> Rect2:
	return Rect2(center - dimensions * 0.5, dimensions)

static func field(index: int) -> Vector2:
	return Vector2(800 + (index - 1) * 400, FIELD_Y)

static func base(seat: int) -> Vector2:
	# Leave room for the exposed titles of the local planning hand.
	return Vector2(800, 753 if seat == 0 else 118)

static func location(index: int) -> Rect2:
	if index < 3: return rect(field(index), FIELD)
	return rect(base(index - 3), MAT)

static func pile(seat: int, fresh: bool) -> Vector2:
	return Vector2(295 if fresh else 158, base(seat).y if seat == 0 else 143)

static func support(seat: int, index: int, count: int) -> Vector2:
	return base(seat) + Vector2((UNIT.x + SUPPORT_GAP) * (index - (count - 1) * 0.5), 0)

static func army(seat: int, site: int, index: int, count: int) -> Vector2:
	var delta := index - (count - 1) * 0.5
	# Leave a channel for the neighboring order fan even at five units.
	var step := minf(84.0, 144.0 / maxi(count - 1, 1))
	return field(site) + Vector2(delta * step - 22, (ARMY_OFFSET if seat == 0 else -ARMY_OFFSET))

# Depth counts down from the exposed order. Keep its inner corner on the
# battlefield while spreading the older cards into the open lane beside it.
static func stack(site: int, depth: int, corner := 1, lane := 1) -> Vector2:
	var below := maxi(0, depth)
	if site < 3:
		return field(site) + Vector2(162 + 6.4 * below, 25 * corner + 14 * lane * below)
	# Four orders fit between the fresh pile and five supports. Mirror the
	# vertical spread so the outermost card stays clear of each screen edge.
	var side := 1 if site == 3 else -1
	return Vector2(location(site).position.x - 7, base(site - 3).y + side * (6 - 15 * below))

static func stack_angle(site: int, depth: int, corner := 1) -> float:
	var below := maxi(0, depth)
	if site < 3: return deg_to_rad(corner * (-11.0 + 2.7 * below))
	return deg_to_rad((1 if site == 3 else -1) * (-4.5 + 3.0 * below))

# Anchor the local fan to the window edge, independent of the paper's crop.
static func hand_center(viewport: Vector2, card_height: float) -> Vector2:
	return Vector2(viewport.x * 0.5, viewport.y - card_height * 0.60)
