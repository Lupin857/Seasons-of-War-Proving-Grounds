extends RefCounted

# Table coordinates are independent of camera tilt, zoom and display size.
const Stock = preload("res://card_stock.gd")
const TileStock = preload("res://map/tile_stock.gd")
const SIZE := Vector2(1600, 900)
const CARD_RATIO := Stock.Shape.PRINT_RATIO
# World units are authoritative for physical cards. UNIT below is only
# the footprint used by the authored layout and UI spacing.
const WORLD_CARD := Vector2(1.162, 1.162 / CARD_RATIO)
const UNIT := Vector2(158.0 * CARD_RATIO, 158.0)
const FIELD := Vector2(UNIT.x * 2.0, UNIT.y)
const HAND_SCALE := 1.54
const SUPPORT_GAP := 12.0
const MAT := Vector2(1380, UNIT.y + 32)
const GEAR_X := 501.0
const SUPPORT_X := 875.0
const BASE_ORDER_X := 1255.0
const BOWL_X := 1399.0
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
	return Vector2(373 if fresh else 223, base(seat).y)

static func support(seat: int, index: int, count: int) -> Vector2:
	return Vector2(SUPPORT_X + (UNIT.x + SUPPORT_GAP) * (index - (count - 1) * 0.5), base(seat).y)

static func army(seat: int, site: int, index: int, count: int) -> Vector2:
	var delta := index - (count - 1) * 0.5
	# Leave a channel for the neighboring order fan even at five units.
	var step := minf(84.0, 144.0 / maxi(count - 1, 1))
	return field(site) + Vector2(delta * step - 22, (ARMY_OFFSET if seat == 0 else -ARMY_OFFSET))

# Stack indices count up from the first order. Later orders fan outward
# without changing the corner, position or angle of any earlier print.
static func stack(site: int, index: int, corner := 1, lane := 1) -> Vector2:
	if site < 3:
		return field(site) + Vector2(146 + 6.4 * index, 25 * corner + 14 * lane * index)
	# Four orders fit between the support row and Water bowl. Mirror the
	# vertical spread so the outermost card stays clear of each screen edge.
	var side := 1 if site == 3 else -1
	return Vector2(BASE_ORDER_X, base(site - 3).y + side * (7 * index - 12))

static func stack_angle(site: int, index: int, corner := 1) -> float:
	if site < 3: return deg_to_rad(corner * (-11.0 + 2.7 * index))
	return deg_to_rad((1 if site == 3 else -1) * (4.5 - 3.0 * index))

# Anchor the local fan to the window edge, independent of the paper's crop.
static func hand_offset(camera: Dictionary, key: String, height: float) -> float:
	return height * float(camera.get(key, 0.0)) * 0.01

static func hand_center(viewport: Vector2, card_height: float) -> Vector2:
	return Vector2(viewport.x * 0.5, viewport.y - card_height * 0.67)
