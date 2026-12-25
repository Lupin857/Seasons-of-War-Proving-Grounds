extends Control

# Full-screen receiver shared by order, purchase and sale drags. The logical
# polygon stays independent of the glow and the physical depth of the stack.
var screen: Control
var expected: Dictionary
var sale_area: Rect2
var deck_cost: int

func setup(host: Control, payload: Dictionary, deck := Rect2(), cost := 0) -> void:
	screen = host
	expected = payload
	sale_area = deck
	deck_cost = cost
	if cost > 0: accessibility_name = "Sell to the %d Water deck for 1 Water" % cost
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	aim()

func destination(data) -> int:
	if not data is Dictionary or screen.drop_surface != self: return -1
	for key in expected:
		if data.get(key) != expected[key]: return -1
	for location in screen.drag_guides:
		var polygon: PackedVector2Array = screen.drag_guides[location].polygon
		if Geometry2D.is_point_in_polygon(screen.pointer, polygon) and screen._legal_drop(location, data, deck_cost):
			return location
	return -1

func aim() -> void:
	var target := destination(expected)
	screen.hovered_destination = target
	for location in screen.drag_guides:
		screen.drag_guides[location].set_targeted(location == target)
	if screen.on_map:
		var center := Vector2.INF
		if target >= 0:
			var quad: PackedVector2Array = screen.drag_guides[target].polygon
			center = (quad[0] + quad[2]) * 0.5
		screen.table.map_drag_target = center

func _can_drop_data(_point: Vector2, data: Variant) -> bool:
	return destination(data) >= 0

func _drop_data(_point: Vector2, data: Variant) -> void:
	var location := destination(data)
	if location < 0: return
	if deck_cost > 0:
		screen._sell(data.id, sale_area, deck_cost)
	else:
		screen._drop(location, data)
