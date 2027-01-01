extends RefCounted

# Presentation settings shared by table meshes, hand controllers and F6.
const Presets = preload("res://map/tabletop_defaults.gd")
static var SELECTION: Dictionary = Presets.tabs["Selection FX"]
static var MOTION: Dictionary = Presets.tabs["Card Motion"]
static var values := SELECTION.merged(MOTION)

static func return_seconds(card: Node3D) -> float:
	var ms: float = values.order_cancel_ms if card.has_meta("planning_order") else values.return_ms
	return maxf(ms,card.get_meta("return_floor_ms",0.0))*0.001
