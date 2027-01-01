extends RefCounted

# Each copy gets a separate sheet, including identical shields and gear.
# Keep their printed order the same before and after the bell.
const Draft = preload("res://mobilize_draft.gd")
const Layout = preload("res://map_lab/layout.gd")
const PITCH := Layout.TileStock.CARD_THICKNESS + 0.004

static func sheets(entry: Dictionary, blocked_shields := 0) -> Array:
	var result := Draft.Gear.items(entry).duplicate()
	for key in Draft.TOKENS:
		var count := int(entry.get(key,0)) + (blocked_shields if key == "sh" else 0)
		for copy in count: result.append(key)
	return result

# One constant step per sheet in the owner's local axes. Each card keeps
# the same facing and physical size, including while its owner is moving.
static func tucked(owner: Transform3D, depth: int, settings: Dictionary) -> Transform3D:
	var step := Vector2(settings.attachment_left,settings.attachment_up) * 0.01 * Layout.Stock.FACE_SIZE
	return owner.translated_local(Vector3(-step.x,-PITCH,-step.y) * depth)
