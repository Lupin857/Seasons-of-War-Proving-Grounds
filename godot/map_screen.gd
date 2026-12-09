extends Control

signal exited

const Rules = preload("res://map_rules.gd")
const Rival = preload("res://map_rival.gd")
const Moves = preload("res://map_moves.gd")
const Editor = preload("res://mobilize_screen.gd")
const Draft = preload("res://mobilize_draft.gd")
const Playback = preload("res://battle_screen.gd")
const Hud = preload("res://game_hud_style.gd")
const Fan = preload("res://shop_fan.gd")
const Board = preload("res://map_board.gd")
const Inspector = preload("res://card_inspector.gd")
const Motion = preload("res://game_motion.gd")
const FIELD_RATIO := 10.0 / 7.0
const UNIT_RATIO := 5.0 / 7.0
const RECOVERING_TINT := Color("#9da4ae")
const COLORS := [Color("#6cb9fc"), Color("#f57871"), Color("#ebc56f"), Color("#80c888")]

var rules: Rules
var rival := Rival.new()
var content: Control
var modal: Control
var choice := ""
var choice_index := -1
var selected := []
var pending_ai := false
var placing_order := false
var resolving_motion := false
var hand_meshes := [[], []]
var board: Board
var table: Node3D
var dock_rect := Rect2()
var location_rects := {}
var unit_areas := {}
var unit_visuals := {}
var shop_sources := {}
var shop_decks := {}
var offer_captions := []
var order_tops := {}
var card_height := 100.0
var score_label: Label
var animated_score_round := -1
var drag_mesh: Node3D
var drag_action := ""
var drag_guides := {}
var order_drop_surface: Control
var hovered_destination := -1
var pointer := Vector2.ZERO
var board_fan: Node3D
var inspect: ColorRect
var field_cards := {}
var rendered_size := Vector2.ZERO
var focus_panel: Control
var focused_field := -1
var exit_label := "Exit to Bazaar"
var card_hits: Array[Button] = []
var base_badges := {}
var order_cue := {}
var map_glossary: Dictionary

class PhysicalHit extends Button:
	var card: MeshInstance3D
	var front_card: Callable

	func _has_point(point: Vector2) -> bool:
		return front_card.call(get_global_transform_with_canvas() * point) == self

func open(goal: int, bazaar: Node3D = null, rival_level: = "novice") -> void :
	if not is_instance_valid(board):
		table = bazaar
		board = Board.new()
		board.setup(table)
		resized.connect(_resize_board)
	rules = Rules.new(goal)
	rival = Rival.new(rival_level)
	map_glossary = rules.inspection_glossary()
	animated_score_round = -1
	order_cue.clear()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	render()

func _resize_board() -> void :
	_refresh_resized_board.call_deferred()

func _refresh_resized_board() -> void:
	if not rules or placing_order or resolving_motion or not drag_action.is_empty(): return
	if is_instance_valid(inspect) or is_instance_valid(modal) or rules.phase in ["formation", "battle"]: return
	if rendered_size != get_viewport_rect().size: render()

func _exit_tree() -> void :
	if is_instance_valid(table):
		table.end_map_drag(false)
		table._show_hover(null)
	if is_instance_valid(board): board.queue_free()

func _notification(what: int) -> void :
	if what == NOTIFICATION_DRAG_END and is_instance_valid(table): _end_drag()

func clear(preserve_fan: = false) -> void :
	_end_drag(false)
	table._show_hover(null)
	_close_focus_panel()
	_close_inspector()
	if not preserve_fan and is_instance_valid(board_fan):
		board_fan.close(false)
		board_fan = null
	if is_instance_valid(content):
		remove_child(content)
		content.queue_free()
	content = null
	if is_instance_valid(modal):
		remove_child(modal)
		modal.queue_free()
	modal = null
	card_hits.clear()

func render(prepare_motion: = false, preserve_fan: = false) -> void :
	if placing_order or (resolving_motion and not prepare_motion): return
	if rules.phase == "formation":
		_formation()
		return
	if preserve_fan and is_instance_valid(board_fan): board_fan.reparent(board)
	clear(preserve_fan)
	table._reset_zoom()
	board.reset()
	if preserve_fan and is_instance_valid(board_fan): board_fan.reparent(board.root)
	content = Control.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var viewport := get_viewport_rect().size
	rendered_size = viewport
	var margin := 16.0 if viewport.x > 700.0 else 8.0
	var wide := viewport.x > 700.0
	var head_y := 50.0
	var gap := 12.0 if wide else 5.0
	var field_span := (viewport.x - 2.0 * margin) * (0.83 if wide else 1.0)
	var cell := (field_span - 2.0 * gap) / 3.0
	card_height = maxf(24.0, minf((cell - 12.0) / FIELD_RATIO, (viewport.y - 226.0) / 4.0))
	var hand_height := card_height + 46.0
	var rival_card_height := card_height * 0.68
	var rival_base_height := rival_card_height + 46.0
	var hand_bottom := viewport.y - 44.0 - hand_height
	var field_top := head_y + rival_base_height + 4.0
	var field_height := maxf(35.0, hand_bottom - field_top - 4.0)
	var base_width := (viewport.x - 2.0 * margin) * (0.245 if wide else 0.31)
	var hand_width := viewport.x - 2.0 * margin - base_width - gap
	var far_hand := Rect2(margin + base_width + gap, -rival_card_height * 0.68, hand_width, rival_card_height)
	var near_hand := Rect2(margin, hand_bottom, hand_width, hand_height)
	location_rects = {}
	unit_areas.clear()
	unit_visuals.clear()
	shop_sources.clear()
	shop_decks.clear()
	offer_captions.clear()
	order_tops.clear()
	base_badges.clear()
	field_cards.clear()
	hand_meshes = [[], []]
	location_rects[Rules.BASES[1]] = Rect2(margin, head_y, base_width, rival_base_height)
	location_rects[Rules.BASES[0]] = Rect2(near_hand.end.x + gap, hand_bottom, base_width, hand_height)
	for location in 3:
		location_rects[location] = Rect2(Vector2((viewport.x - field_span) * 0.5 + location * (cell + gap), field_top), Vector2(cell, field_height))
	var top_bar := HBoxContainer.new()
	_at_rect(content, top_bar, Rect2(margin, 9, viewport.x - 2 * margin, 41))
	var menu := button(top_bar, "Game", _menu)
	Hud.apply(menu, "surface", not wide)
	var title := label(top_bar, "Round %d  ·  First to %d VP" % [rules.round_number, rules.target], 18 if wide else 14)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM if rules.phase == "planning" else VERTICAL_ALIGNMENT_CENTER
	_ink(title)
	score_label = label(top_bar, _score_text(rules.scores), 18 if wide else 13)
	score_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_ink(score_label)
	for location in [4, 0, 1, 2, 3]: _location(location, location_rects[location])
	dock_rect = near_hand
	if wide:
		var centered_width := viewport.x * 0.5
		var left_edge := (viewport.x - centered_width) * 0.5
		var rival_width := centered_width * 0.70
		far_hand = Rect2((viewport.x - rival_width) * 0.5, far_hand.position.y, rival_width, far_hand.size.y)
		near_hand = Rect2(left_edge, near_hand.position.y, centered_width, near_hand.size.y)
	if rules.phase == "planning":
		var player_card_height := card_height * 1.10
		near_hand.position.y = viewport.y - 49.0 - player_card_height
		near_hand.size.y = player_card_height
		_order_hand(1, far_hand, rival_card_height)
		_order_hand(0, near_hand, player_card_height)
	_decision_panel(near_hand)
	if not order_cue.is_empty(): _show_location_cue(order_cue)
	if rules.active == 0:
		match rules.phase:
			"move", "produce_move":
				var panel := PanelContainer.new()
				panel.add_theme_stylebox_override("panel", _style(Color("#221f18ef"), Color("#9d8155"), 10))
				var decision := dock_rect
				decision.size = Vector2(minf(dock_rect.size.x - 8, 505.0), 108.0)
				if rules.phase == "move":
					var field_at: Rect2 = location_rects[rules.order.at]
					decision.position.x = clampf(field_at.get_center().x - decision.size.x * 0.5, dock_rect.position.x, dock_rect.end.x - decision.size.x)
				_at_rect(content, panel, decision)
				var actions := VBoxContainer.new()
				panel.add_child(actions)
				_move_controls(actions)
			"shop": _shop_tray()
			"draft": _draft_sheet()
			"ready": _ready_sheet()
			"dealer": _dealer_sheet()
	if not prepare_motion: _continue_map()

func _score_text(values: Array) -> String:
	return "You %d  ·  Rival %d VP" % values

func _orders_placed() -> int:
	var left := 0
	for count in rules.players[0].orders.values(): left += int(count)
	return Rules.ACTIONS.size() * 2 - left

func _decision_panel(hand: Rect2) -> void :
	if rules.phase in ["move", "produce_move", "shop", "score"]: return
	var compact := size.x < 700
	var width := minf(hand.size.x, 460.0)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _style(Color("#211e18e4"), Color.TRANSPARENT, 5))
	var y := get_viewport_rect().size.y - 31.0 if rules.phase == "planning" else hand.position.y + 32
	_at_rect(content, panel, Rect2(hand.get_center().x - width * 0.5, y, width, 30))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)
	var heading := "Planning" if rules.phase == "planning" else ("Opening draft" if rules.phase == "draft" else "Resolve orders")
	var title := label(row, heading, 13 if compact else 16)
	title.add_theme_color_override("font_color", Hud.BRASS)
	if rules.phase == "planning":
		var progress := label(row, "●".repeat(_orders_placed()) + "○".repeat(Rules.ORDERS_PER_ROUND - _orders_placed()), 12 if compact else 14)
		progress.add_theme_color_override("font_color", COLORS[0])
		progress.tooltip_text = "%d of %d orders placed" % [_orders_placed(), Rules.ORDERS_PER_ROUND]
	var hint := label(row, "Drag an order" if rules.phase == "planning" and rules.active == 0 else ("Rival is planning" if rules.phase == "planning" else _instruction()), 12 if compact else 14)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.clip_text = true
	hint.tooltip_text = _instruction()
func _continue_map() -> void :
	if rules.phase == "score":
		focused_field = -1
		_score()
	else:
		if focused_field >= 0: _show_focus()
		if rules.active == 1: _schedule_ai()

func _instruction() -> String:
	if rules.phase == "score": return "Round %d scoring" % rules.round_number
	if rules.phase == "planning":
		var progress := "%d/%d orders placed" % [_orders_placed(), Rules.ORDERS_PER_ROUND]
		return progress + "  ·  " + ("Drag an order onto a destination." if rules.active == 0 else "Rival is planning…")
	if rules.active == 1: return "Rival is drafting…" if rules.phase == "draft" else "Rival is resolving an order…"
	match rules.phase:
		"draft": return "Pick a Tier 1 unit."
		"resolve": return "Choose an exposed order to resolve."
		"move": return "Drag units to %s, then confirm." % rules.location_name(rules.order.at)
		"ready": return "Ready defeated units at your base."
		"dealer": return "Scrap Dealer · Buy the gear or pass."
		"produce_move":
			var parts := []
			if not rules.pipe_moves.is_empty(): parts.append("Pipewalker · Step to an adjacent location")
			if rules.produce_moves > 0: parts.append("Pack Beasts · %d move%s between locations you control" % [rules.produce_moves, "" if rules.produce_moves == 1 else "s"])
			return "  ·  ".join(parts)
		"shop": return "Choose a unit tier. The Support row is open in every Shop." if rules.shop_tier == 0 else "Drag a purchase onto %s." % rules.location_name(rules.order.at)
	return ""

func _location(location: int, rect: Rect2) -> void :
	var owner := rules.control(location)
	var highlight: bool = rules.active == 0 and ((rules.phase == "produce_move" and owner == 0) or (rules.phase in ["move", "shop"] and rules.order.at == location)
		or (rules.phase == "planning" and not choice.is_empty() and rules.legal_order(0, choice, location)))
	var target := Control.new()
	target.mouse_filter = Control.MOUSE_FILTER_STOP
	_at_rect(content, target, rect)
	_location_receiver(target, location)
	if location < 3:
		var field: Dictionary = rules.fields[location]
		var field_rect := _field_footprint(location)
		var card := board.place_card(field_rect, field.art)
		field_cards[location] = {"mesh": card, "rect": field_rect}
		var open_field := _physical_hit(content, field_rect, card, func():
			if rules.active == 0 and rules.phase == "planning" and not choice.is_empty(): _location_click(location)
			elif rules.active == 0 and (rules.phase == "produce_move" and not selected.is_empty() or rules.phase == "resolve" and location in rules.exposed(0)): _location_click(location)
			else: _inspect_battlefield(location))
		open_field.accessibility_name = field.name
		open_field.tooltip_text = field.name + "\n" + field.effect
		if location == Rules.CENTER:
			open_field.tooltip_text += "\nCenter: +%d VP for its holder." % Rules.CENTER_BONUS
			var bonus := label(content, "Center +%d VP" % Rules.CENTER_BONUS, 11 if field_rect.size.x < 120 else 13)
			bonus.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bonus.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_ink(bonus)
			_at_rect(content, bonus, Rect2(field_rect.position.x, field_rect.position.y - 18, field_rect.size.x, 18))
		_location_receiver(open_field, location)
	else:
		var heading_rect := Rect2(rect.position + Vector2(4, 3), Vector2(rect.size.x - 8, 29))
		var heading := _base_heading(owner, rules.players[owner].water)
		var head := _plate_button(content, heading, heading_rect, _location_click.bind(location))
		base_badges[owner] = head
		head.add_theme_font_size_override("font_size", 16 if rect.size.x > 240 else 11)
		_location_receiver(head, location)
		var holdings := _plate_button(content, "Holdings", Rect2(rect.position.x + 4, rect.end.y - 25, minf(78, rect.size.x - 8), 22), _holdings.bind(owner))
		holdings.add_theme_font_size_override("font_size", 11)
	if highlight:
		var tint := Polygon2D.new()
		tint.polygon = _order_target_quad(location)
		tint.color = Color("#f3dfa526")
		content.add_child(tint)
	var units := rules.at(0, location) + rules.at(1, location)
	var ready_units := units.size()
	if location >= 3: units += rules.players[owner].recover
	var unit_rect: Rect2
	if location < 3:
		unit_rect = _field_unit_area(location)
	else:
		unit_rect = Rect2(rect.position + Vector2(5, 27), Vector2(maxf(24, rect.size.x - 10), minf(card_height, rect.size.y - 46)))
	unit_areas[location] = unit_rect
	_units(units, ready_units, unit_rect, location)
	_orders(location)

func _base_heading(seat: int, water: int) -> String:
	var drifters := int(rules.players[seat].get("drifters", 0))
	var hand := "  ·  %d Drifter%s" % [drifters, "" if drifters == 1 else "s"] if drifters > 0 else ""
	return "%s  ·  %d water%s" % [rules.location_name(Rules.BASES[seat]), water, hand]

func _show_location_cue(cue: Dictionary) -> void :
	var site: Rect2 = location_rects[cue.at]
	var viewport := get_viewport_rect().size
	var chip := PanelContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_theme_stylebox_override("panel", _style(Color("#211e18f5"), COLORS[cue.seat].darkened(0.26), 6))
	var title := label(chip, cue.text, 13 if viewport.x > 700 else 11)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var width := minf(viewport.x - 16, title.get_minimum_size().x + 20)
	var co := Vector2(clampf(site.get_center().x - width * 0.5, 8, viewport.x - width - 8), maxf(42, site.position.y - 32))
	_at_rect(content, chip, Rect2(co, Vector2(width, 28)))
	chip.z_index = 3
	order_cue = {}
	var fade := Motion.tween(chip)
	chip.modulate.a = 0.0
	chip.position.y += 6.0
	fade.tween_property(chip, "modulate:a", 1.0, 0.16)
	fade.parallel().tween_property(chip, "position:y", co.y, 0.16)
	fade.tween_interval(1.65)
	fade.tween_property(chip, "modulate:a", 0.0, 0.24)
	fade.tween_callback(chip.queue_free)

func _field_footprint(location: int) -> Rect2:
	var cell: Rect2 = location_rects[location]
	var top := maxf(0, (cell.size.y - 2.0 * card_height - 25.0) * 0.5)
	return _fit_card(Rect2(cell.position + Vector2(6, top), Vector2(cell.size.x - 12, card_height)), FIELD_RATIO)

func _field_unit_area(location: int) -> Rect2:
	var cell: Rect2 = location_rects[location]
	return Rect2(cell.position.x + 5, _field_footprint(location).end.y + 27, cell.size.x - 10, card_height)

func _orders(location: int) -> void :
	var stack: Array = rules.stacks[location]
	if stack.is_empty(): return
	var top_index := stack.size() - 1
	var top: Dictionary = stack.back()
	var available: bool = top.seat == 0 and rules.active == 0 and rules.phase == "resolve"
	for index in stack.size():
		var order_token: Dictionary = stack[index]
		var at := _order_slot(location, index)
		var height := 0.42 + index * 0.035
		var mesh := board.place_card(at, "oasis-back", height, COLORS[order_token.seat])
		var hit := _physical_hit(content, at, mesh, _location_click.bind(location) if index == top_index else func(): pass)
		hit.tooltip_text = "%s's facedown order" % Rules.SEATS[order_token.seat]
		_location_receiver(hit, location)
		if index == top_index:
			order_tops[location] = {"mesh": mesh, "rect": at, "height": height}
			if available:
				hit.tooltip_text = "Resolve the exposed order at " + rules.location_name(location)
			var text := "%s · %d" % ["Resolve" if available else Rules.SEATS[top.seat], stack.size()]
			var badge_rect := Rect2(at.position.x - 8, at.end.y - 18, maxf(60.0, at.size.x + 16), 22)
			var badge := _plate_button(content, text, badge_rect, _location_click.bind(location))
			badge.tooltip_text = hit.tooltip_text if available else "%s on top · %d orders queued" % [Rules.SEATS[top.seat], stack.size()]
			badge.add_theme_font_size_override("font_size", 10)
			badge.add_theme_color_override("font_color", Hud.BRASS if available else COLORS[top.seat].lightened(0.2))
			_location_receiver(badge, location)

func _units(units: Array, ready_count: int, rect: Rect2, location: int) -> void :
	if units.is_empty(): return
	var group := Node3D.new()
	board.root.add_child(group)
	var slots := _unit_slots(rect, units.size())
	var staged := _move_preview_slots(selected) if rules.phase == "move" and rules.active == 0 else {}
	for index in units.size():
		var unit: Dictionary = units[index]
		var card: Dictionary = rules.cards[unit.name]
		var home_slot: Rect2 = slots[index]
		var rest: Rect2 = staged.get(unit.id, home_slot)
		var home_height := 0.16 + index * 0.027
		var height := 0.57 + selected.find(unit.id) * 0.026 if staged.has(unit.id) else home_height
		var ready := index < ready_count
		var mesh := board.place_card(rest, card.art, height, Color.WHITE if ready else RECOVERING_TINT, Vector2.ZERO, group)
		var item := _physical_hit(content, rest, mesh, _unit_click.bind(unit, location))
		item.accessibility_name = unit.name
		var overlays: Array[Control] = [item]
		var recovery := " · Recovering" if index >= ready_count else ""
		item.tooltip_text = unit.name + recovery + (" · " + unit.gear if not unit.gear.is_empty() else "")
		unit_visuals[unit.id] = {"rect": rest, "at": location, "ready": ready, "height": height, "mesh": mesh, "overlays": overlays, "art": card.art,
			"home_rect": home_slot, "home_height": home_height}
		var selling := rules.phase == "shop" and location == Rules.BASES[0]
		_hover_card(item, mesh)
		_drag(item, {"kind": "sale" if selling else "unit", "id": unit.id}, mesh, location)

func _unit_slots(area: Rect2, count: int) -> Array:
	var width := minf(area.size.x, minf(area.size.y, card_height) * UNIT_RATIO)
	var advance := minf(width * 0.83, (area.size.x - width) / maxi(1, count - 1))
	var start := area.get_center().x - (width + advance * (count - 1)) / 2
	var slots := []
	for index in count:
		slots.append(Rect2(start + advance * index, area.position.y, width, width / UNIT_RATIO))
	return slots

func _fit_card(rect: Rect2, aspect: float) -> Rect2:
	var width := minf(rect.size.x, rect.size.y * aspect)
	var size_card := Vector2(width, width / aspect)
	return Rect2(rect.get_center() - size_card * 0.5, size_card)

func _order_slot(location: int, index: int) -> Rect2:
	var area: Rect2 = location_rects[location]
	var width := clampf(minf(area.size.x * 0.2, area.size.y * 0.3), 27.0, 54.0)
	var x := area.end.x - width - 7 - index * minf(5.0, width * 0.11)
	var y := area.position.y + (31 if location >= 3 else 6) + index * 3.0
	if location < 3:
		var field := _field_footprint(location)
		x = maxf(area.position.x, x)
		y = maxf(field.position.y + 5.0, y)
	return Rect2(x, y, width, width / UNIT_RATIO)

func _at_rect(parent: Control, node: Control, rect: Rect2) -> void :
	if node.get_parent() == null: parent.add_child(node)
	node.position = rect.position
	node.size = rect.size

func _ink(node: Label) -> void :
	node.add_theme_color_override("font_color", Color("#fff0d8"))
	node.add_theme_color_override("font_outline_color", Color("#27201b"))
	node.add_theme_constant_override("outline_size", 6)

func _plate_button(parent: Control, text: String, rect: Rect2, action: Callable) -> Button:
	var item := Button.new()
	item.text = text
	item.clip_text = true
	_at_rect(parent, item, rect)
	Hud.apply(item, "surface", true)
	item.custom_minimum_size = Vector2.ZERO
	item.size = rect.size
	item.pressed.connect(action)
	return item

func _hit(parent: Control, rect: Rect2, action: Callable) -> Button:
	var item := Button.new()
	_at_rect(parent, item, rect)
	item.flat = true
	item.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	item.pressed.connect(action)
	return item

func _physical_hit(parent: Control, rect: Rect2, mesh: MeshInstance3D, action: Callable) -> Button:
	var item := PhysicalHit.new()
	item.card = mesh
	item.front_card = _front_card
	item.flat = true
	item.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_at_rect(parent, item, rect)
	item.pressed.connect(action)
	card_hits.append(item)
	return item

func _front_card(point: Vector2) -> Button:
	var front: Button
	var closest := INF
	for item in card_hits:
		if not is_instance_valid(item) or not item.is_visible_in_tree() or not is_instance_valid(item.card) or not item.card.is_visible_in_tree(): continue
		if item.card == drag_mesh: continue
		var depth: float = table._card_hit_depth(item.card, point)
		if item.card == table.hovered_card: depth = minf(depth, table._card_hit_depth(item.card, point, true))
		if depth < closest:
			front = item
			closest = depth
	return front

func _can_drop(location: int, drag) -> bool:
	if not drag is Dictionary or rules.active != 0 or placing_order or resolving_motion: return false
	if drag.kind == "order":
		return location == _order_drop_location(drag)
	if drag.kind == "purchase": return rules.phase == "shop" and location == rules.order.at and rules.buys > 0
	if drag.kind == "unit" and rules.phase == "produce_move": return rules.can_produce_shift(drag.id, location)
	return drag.kind == "unit" and rules.phase == "move" and location == rules.order.at and _eligible(drag.id) and drag.id not in selected and selected.size() < Rules.CAP

func _drop(location: int, drag: Dictionary) -> void :
	if drag.kind == "order": _place(drag.action, location, int(drag.get("hand_index", -1)))
	elif drag.kind == "purchase": _buy(drag.index)
	elif rules.phase == "produce_move":
		_shift_producer(drag.id, location)
	elif drag.id not in selected and selected.size() < Rules.CAP:
		_stage_move(selected + [drag.id])

func _eligible(id: int) -> bool:
	return rules.origins(0, rules.order.at).any( func(unit): return unit.id == id)

func _unit_click(unit: Dictionary, location: int) -> void :
	if placing_order: return
	if rules.phase == "produce_move" and rules.active == 0 and unit in rules.players[0].units:
		selected = [] if unit.id in selected else [unit.id]
		render()
	elif rules.phase == "move" and rules.active == 0 and _eligible(unit.id):
		if unit.id in selected:
			var remaining := selected.duplicate()
			remaining.erase(unit.id)
			_stage_move(remaining)
		elif selected.size() < Rules.CAP: _stage_move(selected + [unit.id])
	else:
		var owner := rules.control(location)
		var roster: Array = rules.players[owner].recover if owner >= 0 and unit in rules.players[owner].recover else rules.at(0, location) + rules.at(1, location)
		var sources: Array[Node3D] = []
		for member in roster:
			var visual: Dictionary = unit_visuals.get(member.id, {})
			if is_instance_valid(visual.get("mesh")): sources.append(visual.mesh)
		_pile(rules.location_name(location), roster.map( func(card): return card.name), sources)

func _location_click(location: int) -> void :
	if rules.active != 0 or placing_order or resolving_motion: return
	match rules.phase:
		"produce_move":
			if not selected.is_empty(): _shift_producer(selected[0], location)
		"planning":
			if not choice.is_empty(): _place(choice, location)
		"resolve":
			_reveal_order(location)

func _reveal_order(location: int) -> void :
	if resolving_motion or rules.phase != "resolve" or location not in rules.exposed(rules.active): return
	var seat := rules.active
	var token: Dictionary = rules.stacks[location].back()
	var rest: Dictionary = order_tops.get(location, {})
	resolving_motion = true
	if not rest.is_empty() and focused_field < 0 and not Motion.skip_visuals():
		var blocker := _block_motion_input()
		var viewport := get_viewport_rect().size
		var shown_height := clampf(viewport.y * 0.4, card_height, 290.0)
		var shown_size := Vector2(shown_height * UNIT_RATIO, shown_height)
		var shown := Rect2(viewport * Vector2(0.5, 0.46) - shown_size * 0.5, shown_size)
		rest.mesh.hide()
		var card := board.place_card(rest.rect, rules.data.orders[token.action], rest.height)
		board.tint_face(card, 1, COLORS[seat])
		card.rotation.z = PI
		var enter := Motion.tween(self)
		board.fly_card(enter, card, shown, 0.95, 0.29, 0.62, 0.0, Vector3(0, 0, PI))
		await enter.finished
		await board.turn_card(card, Quaternion.IDENTITY)
		var dismiss := Motion.tween(self)
		dismiss.tween_interval(1.0)
		board.fly_card(dismiss, card, rest.rect, rest.height + 0.09, 0.27, 0.18)
		await dismiss.finished
		blocker.queue_free()
		card.queue_free()
	var water: int = rules.players[seat].water
	var field_water: Array = rules.water_fields(seat) if token.action == "Produce" else []
	rules.reveal(location)
	var destination: int = rules.order.at if token.action == "Shop" else location
	var title: String = "%s · %s" % [token.action, rules.location_name(destination)]
	if token.action == "Shop" and destination != location: title = "Forward Shop lost · " + rules.location_name(destination)
	order_cue = {"at": destination, "seat": seat, "text": title}
	selected.clear()
	if token.action == "Produce":
		render(true)
		await _animate_production(seat, water, field_water)
		resolving_motion = false
		_continue_map()
		return
	resolving_motion = false
	render()

func _animate_production(seat: int, before: int, field_water: Array) -> void :
	var updated: int = rules.players[seat].water
	var base: Button = base_badges[seat]
	var base_center := base.get_global_rect().get_center()
	base.text = _base_heading(seat, before)
	for location in field_water:
		var source: Rect2 = field_cards[location].rect
		await _fly_resource("+1 water", source.get_center(), base_center, Color("#8dd8ff"))
		before += 1
		base.text = _base_heading(seat, before)
	if updated > before:
		await _fly_resource("+%d water" % (updated - before), base_center + Vector2(0, 58), base_center, Color("#8dd8ff"))
	base.text = _base_heading(seat, updated)

func _fly_resource(words: String, start: Vector2, end: Vector2, accent: Color) -> void :
	if Motion.skip_visuals(): return
	var chip := label(self, words, 22)
	chip.add_theme_font_override("font", Hud.TYPE)
	_ink(chip)
	chip.modulate = accent
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.z_index = 4
	var offset := chip.get_minimum_size() * 0.5
	chip.position = start - offset
	var tween := Motion.tween(chip)
	tween.tween_interval(0.15)
	tween.tween_property(chip, "position", end - offset, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.parallel().tween_property(chip, "modulate:a", 0.0, 0.18).set_delay(0.27)
	await tween.finished
	chip.queue_free()
func _place(action: String, location: int, hand_index: = -1) -> void :
	if placing_order or rules.phase != "planning" or rules.active != 0: return
	if not rules.legal_order(0, action, location) or int(rules.players[0].orders[action]) <= 0: return
	var selected_index := hand_index if hand_index >= 0 else choice_index
	_animate_order(action, location, 0, selected_index)

func _animate_order(action: String, location: int, seat: int, index: = -1) -> void :
	if placing_order or rules.phase != "planning" or rules.active != seat: return
	placing_order = true
	_end_drag(false)
	var hand: Array = hand_meshes[seat]
	var entry: Dictionary = {}
	if index >= 0 and index < hand.size() and hand[index].action == action: entry = hand[index]
	else:
		for item in hand:
			if seat == 1 or item.action == action: entry = item
	var card: MeshInstance3D = entry.get("mesh")
	if is_instance_valid(card) and focused_field < 0:
		table._show_hover(null)
		table._stop_card_motion(card)
		var depth: int = rules.stacks[location].size()
		await board.fly_order(card, _order_slot(location, depth), 0.42 + depth * 0.035, seat == 0, COLORS[seat])
	if not is_inside_tree(): return
	rules.place(action, location)
	var remaining_poses: Array[Transform3D] = []
	if rules.phase != "planning":
		await _withdraw_order_hands(card)
	elif not Motion.skip_visuals():
		for other in hand:
			if other.mesh != card: remaining_poses.append(other.mesh.transform)
	choice = ""
	choice_index = -1
	placing_order = false
	if remaining_poses.is_empty():
		render()
		return
	resolving_motion = true
	render(true)
	var slide := Motion.tween(self).set_parallel(true)
	for slot in mini(remaining_poses.size(), hand_meshes[seat].size()):
		var piece: MeshInstance3D = hand_meshes[seat][slot].mesh
		var destination := piece.transform
		piece.transform = remaining_poses[slot]
		slide.tween_property(piece, "transform", destination, 0.18).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await slide.finished
	resolving_motion = false
	_continue_map()

func _withdraw_order_hands(played: Node3D) -> void :
	if Motion.skip_visuals(): return
	var motion := Motion.tween(self).set_parallel(true)
	var viewport := get_viewport_rect().size
	for seat in 2:
		for index in hand_meshes[seat].size():
			var entry: Dictionary = hand_meshes[seat][index]
			var card: MeshInstance3D = entry.mesh
			if card == played: continue
			table._stop_card_motion(card)
			var destination: Rect2 = entry.rect
			destination.position.y = viewport.y + 16.0 if seat == 0 else - destination.size.y - 18.0
			board.fly_card(motion, card, destination, card.position.y, 0.34, 0.08, index * 0.025, card.rotation, false)
	await motion.finished

func _move_controls(parent: Control) -> void :
	if rules.phase == "produce_move":
		label(parent, "Pack Beasts", 16).add_theme_color_override("font_color", Hud.BRASS)
		label(parent, "Move a unit between locations you control.", 13).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		Hud.apply(button(parent, "Finish Produce", _finish_order), "primary", true)
		return
	var destination: int = rules.order.at
	var rival_count := rules.at(1, destination).size()
	var heading := ("Mobilize to " if rival_count == 0 else "Attack at ") + rules.location_name(destination)
	label(parent, heading, 17).add_theme_color_override("font_color", Hud.BRASS)
	var summary: String
	if rival_count > 0:
		summary = "%d attackers · %d defenders" % [selected.size(), rival_count]
	elif selected.is_empty():
		summary = "Choose or drag units from a linked location."
	else:
		var total := selected.size() + rules.at(0, destination).size()
		summary = "%d staged · %d/%d at destination" % [selected.size(), total, Rules.CAP]
		if total > Rules.CAP: summary += " · Choose who stays"
	label(parent, summary, 13).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if rival_count > 0:
		var terrain := label(parent, rules.fields[destination].effect, 12)
		terrain.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		terrain.modulate = Color("#d8c5a5")
	var row := FlowContainer.new()
	parent.add_child(row)
	var confirm := button(row, "Confirm attack" if rival_count > 0 else "Confirm move", _confirm_move)
	Hud.apply(confirm, "primary", true)
	confirm.disabled = selected.is_empty()
	var clear_selection := button(row, "Clear", _stage_move.bind([]))
	Hud.apply(clear_selection, "secondary", true)
	clear_selection.disabled = selected.is_empty()
	Hud.apply(button(row, "Skip this order", _finish_order), "secondary", true)

func _confirm_move() -> void :
	var destination: int = rules.order.at
	var candidates := rules.at(0, destination) + rules.origins(0, destination).filter( func(unit): return unit.id in selected)
	if candidates.size() > Rules.CAP:
		_choose_units("Choose five to stay at " + rules.location_name(destination), candidates,
			"Send the others back to base to recover.", _resolve_move, _stage_move.bind([]))
	else: _resolve_move()

func _move_preview_slots(ids: Array) -> Dictionary:
	var area := _field_unit_area(rules.order.at)
	area.position.y -= card_height * 0.64
	var positions := _unit_slots(area, ids.size())
	var slots := {}
	for index in ids.size(): slots[ids[index]] = positions[index]
	return slots

func _stage_move(ids: Array) -> void :
	if resolving_motion or rules.phase != "move": return
	_end_drag(false)
	table._show_hover(null)
	if is_instance_valid(modal):
		remove_child(modal)
		modal.queue_free()
		modal = null
	var affected := selected.duplicate()
	for id in ids:
		if id not in affected: affected.append(id)
	selected = ids.duplicate()
	if not affected.is_empty() and not Motion.skip_visuals():
		resolving_motion = true
		var blocker := _block_motion_input()
		var slots := _move_preview_slots(selected)
		var flight := Motion.tween(self).set_parallel(true)
		for index in affected.size():
			var id = affected[index]
			var entry: Dictionary = unit_visuals[id]
			for overlay in entry.overlays: overlay.hide()
			table._stop_card_motion(entry.mesh)
			var destination: Rect2 = slots.get(id, entry.home_rect)
			var height: float = 0.57 + selected.find(id) * 0.026 if slots.has(id) else entry.home_height
			board.fly_card(flight, entry.mesh, destination, height, 0.38, 0.4, minf(index * 0.022, 0.09))
		await flight.finished
		blocker.queue_free()
		resolving_motion = false
	render()

func _resolve_move(keep: Array = []) -> void :
	if resolving_motion: return
	var previous := unit_visuals.duplicate()
	if rules.move(selected, keep):
		selected.clear()
		_present_unit_changes(previous)

func _shift_producer(id: int, location: int) -> void :
	var previous := unit_visuals.duplicate()
	if is_instance_valid(drag_mesh):
		previous[id] = previous[id].duplicate()
		previous[id].pose = drag_mesh.global_transform
	if rules.produce_shift(id, location):
		_end_drag(false)
		selected.clear()
		_present_unit_changes(previous)

func _present_unit_changes(previous: Dictionary, purchase: Dictionary = {}, preserve_fan: = false, departing: Dictionary = {}) -> void :
	if rules.phase == "formation":
		await _animate_attack_departure(previous)
		render()
		return
	resolving_motion = true
	render(true, preserve_fan)
	var flights := [] if departing.is_empty() else [departing]
	for id in unit_visuals:
		var landing: Dictionary = unit_visuals[id]
		var origin: Dictionary = previous.get(id, purchase)
		if not origin.has("rect"): continue
		var same_place: bool = origin.get("at", -1) == landing.at and origin.get("ready") == landing.ready
		if same_place and origin.rect.is_equal_approx(landing.rect) and is_equal_approx(origin.height, landing.height): continue
		if origin.has("ready") and not origin.ready and landing.ready:
			var recovering: Rect2 = origin.rect
			recovering.position += Vector2(0, 18 if landing.at == Rules.BASES[0] else -18)
			origin = origin.duplicate()
			origin.rect = recovering
		_set_unit_visible(landing, false)
		flights.append({"start": origin, "landing": landing, "slide": same_place})
	if purchase.has("name") and rules.cards[purchase.name].kind != "unit" and purchase.has("rect"):
		var area: Rect2 = location_rects[purchase.at]
		var landing := Rect2(area.position.x + 12, area.end.y - 34, 28, 28 / UNIT_RATIO)
		flights.append({"start": purchase, "landing": {"rect": landing, "height": 0.24, "art": rules.cards[purchase.name].art}})
	await _fly_units(flights)
	for flight in flights: _set_unit_visible(flight.landing, true)
	resolving_motion = false
	_continue_map()

func _animate_attack_departure(previous: Dictionary) -> void :
	var destination: int = rules.battle.at
	var army: Array = rules.battle.armies[rules.battle.attacker]
	var area: Rect2 = unit_areas[destination]
	area.position.y -= card_height * 0.28
	var slots := _unit_slots(area, army.size())
	var flights := []
	for index in army.size():
		var unit: Dictionary = army[index]
		if not previous.has(unit.id): continue
		var start: Dictionary = previous[unit.id]
		_set_unit_visible(start, false)
		flights.append({"start": start, "landing": {"rect": slots[index], "height": 0.54 + index * 0.025, "art": start.art}})
	resolving_motion = true
	await _fly_units(flights)
	resolving_motion = false

func _set_unit_visible(entry: Dictionary, showing: bool) -> void :
	if is_instance_valid(entry.get("mesh")): entry.mesh.visible = showing
	for overlay in entry.get("overlays", []): overlay.visible = showing

func _fly_units(flights: Array) -> void :
	if flights.is_empty() or Motion.skip_visuals(): return
	var blocker := _block_motion_input()
	var motion := Motion.tween(self).set_parallel(true)
	var flying := []
	var traveling := 0
	for index in flights.size():
		var start: Dictionary = flights[index].start
		var landing: Dictionary = flights[index].landing
		var tint := Color.WHITE if landing.get("ready", true) else RECOVERING_TINT
		var card := board.place_card(start.rect, landing.art, float(start.get("height", 0.28)), tint)
		if start.has("pose"): card.global_transform = start.pose
		flying.append(card)
		if flights[index].get("slide", false):
			board.fly_card(motion, card, landing.rect, landing.height, 0.24, 0.04)
		else:
			board.fly_card(motion, card, landing.rect, landing.height, 0.49, 0.7, minf(traveling * 0.05, 0.3))
			traveling += 1
	await motion.finished
	blocker.queue_free()
	for card in flying: card.queue_free()

func _block_motion_input() -> Control:
	var focus := get_viewport().gui_get_focus_owner()
	if is_instance_valid(focus): focus.release_focus()
	var blocker := Control.new()
	blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(blocker)
	blocker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return blocker

func _order_hand(seat: int, rect: Rect2, height := 0.0) -> void :
	if rules.phase == "score": return
	var moves := []
	for action in Rules.ACTIONS:
		for copy in int(rules.players[seat].orders[action]):
			moves.append(action if seat == 0 else "")
	if moves.is_empty(): return
	var can_place := seat == 0 and rules.active == 0 and rules.phase == "planning"
	var width := minf((height if height > 0.0 else card_height) * UNIT_RATIO, rect.size.x * 0.7)
	var gap := clampf((rect.size.x / width - 1.2) / maxi(1, moves.size() - 1), 0.18, 0.7)
	var spread: Dictionary = Fan.fan_row(moves.size(), width, gap, 4.0, 0.024, UNIT_RATIO)
	var bounds: Rect2 = spread.bounds
	var center := rect.get_center()
	for index in moves.size():
		var action: String = moves[index]
		var offset: Vector2 = spread.centers[index] - bounds.get_center()
		if seat == 1: offset.y *= -1
		var size_card := Vector2(width, width / UNIT_RATIO)
		var footprint := Rect2(center + offset - size_card * 0.5, size_card)
		var path: String = rules.data.orders[action] if seat == 0 else "oasis-back"
		var selected_order := seat == 0 and choice == action and choice_index == index
		var height_above_table := 0.14 + index * 0.054
		var card := board.place_card(footprint, path, height_above_table + (0.24 if selected_order else 0.0), Color.WHITE if seat == 0 else COLORS[1])
		var angle: float = spread.angles[index] * (1 if seat == 0 else -1)
		card.rotation.y = - angle
		hand_meshes[seat].append({"action": action, "mesh": card, "rect": footprint})
		if seat != 0: continue
		var pick := _physical_hit(content, footprint, card, _inspect_order.bind(action, card, index))
		pick.tooltip_text = "Inspect " + action
		pick.accessibility_name = action
		_hover_card(pick, card)
		if can_place: _drag(pick, {"kind": "order", "action": action, "hand_index": index}, card)

func _shop_fields_text() -> String:
	var names := []
	for location in rules.fields.size():
		if rules.allows_shop(location): names.append(rules.fields[location].name)
	if names.size() <= 1: return "".join(names) if names.size() == 1 else "nowhere else"
	return ", ".join(names.slice(0, names.size() - 1)) + " or " + names.back()

func _inspect_order(action: String, card: MeshInstance3D, index: int) -> void:
	if placing_order or resolving_motion: return
	var details := ""
	match action:
		"Shop": details = "Recruit units, buy support or Gear, or sell a unit. Place at your base or " + _shop_fields_text() + "."
		"Mobilize": details = "Move units from your base or an adjacent battlefield. Entering an enemy battlefield starts a battle."
		"Produce": details = "Place at your base to gain water and resolve Produce effects from your support."
	_open_inspector(action, details, rules.data.orders[action], card, -1, 1.0 / UNIT_RATIO, action, index)

func _inspect_battlefield(location: int) -> void:
	var field: Dictionary = rules.fields[location]
	var owner: int = rules.control(location)
	var control_text := "Unoccupied" if owner < 0 else "%s hold%s this battlefield" % [Rules.SEATS[owner], "" if owner == 0 else "s"]
	var center := " (center +%d)" % Rules.CENTER_BONUS if location == Rules.CENTER else ""
	var details := "%d VP%s · %s\n%s" % [rules.field_points(location), center, control_text, field.effect]
	_open_inspector(field.name, details, field.art, field_cards[location].mesh, -1, 1.0 / FIELD_RATIO)

func _shop_tray() -> void :
	var near := dock_rect
	var h := minf(110.0, minf(near.size.y - 38, near.size.x * 0.119 / UNIT_RATIO))
	var w := h * UNIT_RATIO
	var compact := near.size.x < 500.0
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _style(Color("#211e18ed"), Color("#ad8c58"), 5))
	_at_rect(content, panel, Rect2(near.position.x, near.position.y - 25, near.size.x, 31))
	var body := VBoxContainer.new()
	panel.add_child(body)
	var controls := HBoxContainer.new()
	body.add_child(controls)
	var phase_text := "Shop" if rules.shop_tier == 0 else "%s Shop" % rules.deck_name(rules.shop_tier)
	label(controls, phase_text, 11 if compact else 16).add_theme_color_override("font_color", Hud.BRASS)
	var budget := label(controls, "%d water · %d buys" % [rules.players[0].water, rules.buys], 11 if compact else 14)
	budget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	budget.clip_text = true
	var cost := rules.upgrade_cost()
	if cost > 0 and rules.shop_tier == 0:
		var tier := int(rules.players[0].unlocked_tier) + 1
		var caption := "Tier %d · %d" % [tier, cost] if compact else "Upgrade to Tier %d · %d water" % [tier, cost]
		var upgrade := button(body if compact else controls, caption, _preview_upgrade.bind(tier, cost))
		Hud.apply(upgrade, "surface", true)
		upgrade.disabled = not rules.can_upgrade_shop()
		upgrade.tooltip_text = "Use this Shop to unlock a tier. All your previous tiers stay open."
	var close := button(controls, "Finish Shop", _finish_order)
	Hud.apply(close, "primary", true)
	var piles_group := Node3D.new()
	board.root.add_child(piles_group)
	for tier in Rules.DECKS:
		if rules.shop_tier != 0 and tier != rules.shop_tier: continue
		var x: float = near.position.x + (tier - 1) * (w + 8)
		var rect := Rect2(x, near.position.y + 33, w, h)
		var stack := Node3D.new()
		piles_group.add_child(stack)
		shop_decks[tier] = {"node": stack, "rect": rect}
		var legal := rules.shop_access(tier)
		for sheet in 3:
			board.place_card(Rect2(rect.position + Vector2( - sheet * 2, sheet * 2), rect.size), "oasis-back", 0.12 + sheet * 0.026,
				Color("#f6d392") if legal else Color("#898580"), Vector2(0, near.size.y) if rules.shop_tier == 0 else Vector2.ZERO, stack)
		if rules.shop_tier != 0: continue
		var choose := _choose_shop_tier.bind(tier)
		var back := _hit(content, rect, choose)
		back.disabled = not legal or rules.shop_tier != 0
		var name: String = rules.deck_name(tier)
		var tag := name
		var button_rect := Rect2(rect.position.x, rect.end.y - 21, rect.size.x + 3, 25)
		var caption := _plate_button(content, tag, button_rect, choose)
		caption.add_theme_font_size_override("font_size", 11 if w < 74 else 13)
		caption.disabled = back.disabled
		caption.tooltip_text = name + (" is available" if legal else " is locked")
		if not legal:
			var lock := label(content, "Locked", 11)
			lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
			lock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_ink(lock)
			_at_rect(content, lock, Rect2(rect.position.x, rect.get_center().y - 9, rect.size.x, 18))
	var pile_rect := Rect2(near.end.x - 2 * w - 12, near.position.y + 33, w, h)
	_harvester_pile(pile_rect, piles_group)
	if rules.shop_tier != 0:
		var drop_width := 2 * w + 24
		var region := Rect2(near.position.x, near.position.y + 20, near.size.x - drop_width, near.size.y - 32)
		var stock: Dictionary = shop_decks[rules.shop_tier]
		var home: Vector3 = board.plane_rect(stock.rect, 0.15).origin
		var current_offers := _fan_offers()
		if is_instance_valid(board_fan):
			stock.node.hide()
			_fan_hits(board_fan, current_offers, true)
		else: _show_fan("Shop", current_offers, region, stock.node, home, true)
	var discard_rect := Rect2(near.end.x - w, near.position.y + 33, w, h)
	board.place_card(discard_rect.grow(-5), "oasis-back", 0.12, Color("#9c8170"))
	var discard := _plate_button(content, "Sell +1", Rect2(discard_rect.position + Vector2(0, h - 23), Vector2(w, 26)), func(): pass)
	discard.tooltip_text = "Drag a ready or recovering base unit here to sell it."
	var discard_hit := _hit(content, discard_rect, func(): pass)
	discard_hit.tooltip_text = discard.tooltip_text
	for receiver in [discard, discard_hit]:
		receiver.set_drag_forwarding(Callable(), func(_p, value): return value is Dictionary and value.kind == "sale",
			func(_p, value): _sell(value.id, discard_rect))

# Offers drawn into the fan: everything but the Moisture Harvester pile.
func _fan_offers() -> Array:
	var offers := rules.shop_offers()
	return offers.slice(0, offers.size() - 1)

# The unlimited Moisture Harvester pile beside the tier decks. Its card is the
# last Shop offer: drag it to buy once a tier is drawn, tap it to read.
func _harvester_pile(rect: Rect2, group: Node3D) -> void:
	var card: Dictionary = rules.cards[Rules.HARVESTER]
	var price := rules.shop_price(Rules.HARVESTER) if rules.shop_tier != 0 else int(card.cost)
	var open: bool = rules.shop_tier != 0 and rules.buys > 0 and rules.players[0].water >= price
	var top: MeshInstance3D
	for sheet in 3:
		top = board.place_card(Rect2(rect.position + Vector2(-sheet * 2, sheet * 2), rect.size), card.art, 0.12 + sheet * 0.026,
			Color.WHITE if open else Color("#a19d97"), Vector2.ZERO, group)
	var index := rules.shop_offers().size() - 1
	var item := _physical_hit(content, rect, top, _open_inspector.bind(card.name, card.text, card.art, top, index if rules.shop_tier != 0 else -1))
	item.tooltip_text = "%s · %d water · never runs out%s" % [card.name, price, "" if rules.shop_tier != 0 else " · draw a deck to buy"]
	_hover_card(item, top)
	if rules.shop_tier != 0:
		shop_sources[index] = {"rect": rect, "mesh": top}
		_drag(item, {"kind": "purchase", "index": index}, top)
	var caption_text := "Harvester · %d" % price if rect.size.x >= 60 else "%d" % price
	var caption := _plate_button(content, caption_text, Rect2(rect.position.x, rect.end.y - 21, rect.size.x + 3, 25), func(): pass)
	caption.add_theme_font_size_override("font_size", 11)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not open: caption.modulate = Color(1, 1, 1, 0.62)

func _preview_upgrade(tier: int, cost: int) -> void :
	if not rules.can_upgrade_shop(): return
	var sheet := _overlay("Unlock Tier %d?" % tier)
	label(sheet, "Spend %d water and finish this Shop." % cost, 16)
	label(sheet, "You can buy from the new tier on a future Shop.", 16)
	var confirm := button(sheet, "Upgrade · %d water" % cost, func():
		if rules.upgrade_shop(): render())
	Hud.apply(confirm, "primary", true)
	button(sheet, "Keep shopping", render)

func _choose_shop_tier(tier: int) -> void :
	if resolving_motion or not rules.choose_shop_tier(tier): return
	if not Motion.skip_visuals() and not shop_decks.is_empty():
		resolving_motion = true
		var blocker := _block_motion_input()
		var motion := Motion.tween(self).set_parallel(true)
		for other in shop_decks:
			if other == tier: continue
			var deck: Dictionary = shop_decks[other]
			var end: Rect2 = deck.rect
			end.position.y = get_viewport_rect().size.y + 12
			for card in deck.node.get_children():
				board.fly_card(motion, card, end, card.position.y, 0.28, 0.2)
		await motion.finished
		blocker.queue_free()
		resolving_motion = false
	render()

func _show_fan(heading: String, names: Array, region: Rect2, group: Node3D, home: Vector3, buying: = false, sources: Array[Node3D] = []) -> void :
	var fan := Fan.new()
	board.root.add_child(fan)
	var art := names.map( func(name): return rules.cards[name].art)
	fan.build(table, art, art, group, home, heading, "", region, sources)
	board_fan = fan
	_fan_hits(fan, names, buying)

func _fan_hits(fan: Fan, names: Array, buying: bool) -> void :
	var parent: Control = modal if is_instance_valid(modal) else content
	for index in names.size():
		var name: String = names[index]
		var card: Dictionary = rules.cards[name]
		var pose: Dictionary = fan.poses[index]
		var footprint := Rect2(pose.center - pose.size * 0.5, pose.size)
		var mesh: Node3D = fan.cards[index].node
		if buying: shop_sources[index] = {"rect": footprint, "mesh": mesh}
		var item := _physical_hit(parent, footprint, mesh, _open_inspector.bind(name, card.text, card.art, mesh, index if buying else -1))
		item.tooltip_text = "%s · %d water" % [name, rules.shop_price(name)] if buying else name
		_hover_card(item, mesh)
		if buying:
			_drag(item, {"kind": "purchase", "index": index}, mesh)
			_offer_caption(fan, index, card, mesh)

func _offer_caption(fan: Fan, index: int, card: Dictionary, mesh: Node3D) -> void :
	var span := maxf(16.0, fan.dock.size.x / maxi(1, fan.cards.size()) - 4.0)
	var width := minf(span, fan.card_pixels * 0.98)
	var price := rules.shop_price(card.name)
	var chip := PanelContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_theme_stylebox_override("panel", _style(Color("#211e18e4"), Color.TRANSPARENT, 3))
	var price_label := label(chip, "%d water" % price if width >= 65 else "%d" % price, 11)
	price_label.add_theme_color_override("font_color", Color("#8dd8ff") if price <= rules.players[0].water else Color("#c8b19e"))
	price_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_at_rect(content, chip, Rect2(fan.poses[index].center.x - width * 0.5, fan.dock.end.y, width, 21))
	offer_captions.append({"node": chip, "card": mesh, "width": width})

func _process(_delta: float) -> void :
	if not is_instance_valid(board_fan): return
	for offer in offer_captions:
		if not is_instance_valid(offer.node) or not is_instance_valid(offer.card): continue
		offer.node.visible = board_fan.ready_for_input and offer.card.visible and offer.card != drag_mesh
		var point: Vector2 = table.cam.unproject_position(offer.card.global_position)
		offer.node.position.x = point.x - offer.width * 0.5

func _buy(index: int, replace_id: = -1) -> void :
	if resolving_motion or rules.phase != "shop" or index < 0 or index >= rules.shop_offers().size(): return
	var previous := unit_visuals.duplicate()
	var paid_offer := index < rules.offers.size()
	var name: String = rules.shop_offers()[index]
	var pickup: Dictionary = shop_sources.get(index, {}).duplicate()
	pickup.name = name
	pickup.at = Rules.BASES[0]
	if pickup.has("mesh") and is_instance_valid(pickup.mesh):
		pickup.pose = pickup.mesh.global_transform
	if rules.buy(index, replace_id):
		_end_drag(false)
		table._show_hover(null)
		_close_inspector()
		var preserve := is_instance_valid(board_fan)
		if preserve:
			var prints := _fan_offers().map( func(offer): return rules.cards[offer].art)
			board_fan.update_docked(prints, index if paid_offer else -1)
		_present_unit_changes(previous, pickup, preserve)
		return
	var card: Dictionary = rules.cards[name]
	if rules.buys <= 0 or rules.players[0].water < rules.shop_price(name): return
	var menu := _overlay("Make room for " + name)
	if card.kind == "unit":
		for unit in rules.at(0, rules.order.at):
			button(menu, "Replace " + unit.name, _buy.bind(index, unit.id))
	elif card.kind == "support":
		for spot in rules.players[0].support.size():
			var old: String = rules.players[0].support[spot]
			button(menu, "Replace " + old, _buy.bind(index, spot))
	button(menu, "Back", render)

func _sell(id: int, discard_rect: Rect2) -> void :
	if resolving_motion: return
	var previous := unit_visuals.duplicate()
	var origin: Dictionary = unit_visuals.get(id, {}).duplicate()
	if is_instance_valid(origin.get("mesh")):
		origin.pose = origin.mesh.global_transform
	if not rules.sell(id): return
	_end_drag(false)
	var departing := {}
	if origin.has("rect"):
		var destination := {"rect": discard_rect, "height": 0.18, "art": origin.art}
		departing = {"start": origin, "landing": destination}
	await _present_unit_changes(previous, {}, is_instance_valid(board_fan), departing)

func _finish_order() -> void :
	if resolving_motion: return
	if rules.phase == "move" and not selected.is_empty(): await _stage_move([])
	rules.finish_order()
	render()

func _holdings(seat: int) -> void :
	if placing_order: return
	var player: Dictionary = rules.players[seat]
	var names: Array = player.support + player.gear
	var heading := "%s’s holdings  ·  %d Might  ·  %d Shield" % [Rules.SEATS[seat], player.arm, player.sh]
	if names.is_empty():
		var sheet := _overlay(heading)
		label(sheet, "No support cards or spare Gear.", 16)
		if not player.discard.is_empty(): button(sheet, "Discard pile", _pile.bind("Discard pile", player.discard))
		button(sheet, "Close", render)
	else:
		_pile(heading, names)
		if not player.discard.is_empty():
			var button_rect := Rect2(129, 13, 105, 37)
			_plate_button(modal, "Discard pile", button_rect, _pile.bind("Discard pile", player.discard))

func _pile(heading: String, names: Array, sources: Array[Node3D] = []) -> void :
	if is_instance_valid(board_fan):
		board_fan.close(false)
		board_fan = null
	if is_instance_valid(modal):
		remove_child(modal)
		modal.queue_free()
	content.hide()
	modal = Control.new()
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(modal)
	modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var viewport := get_viewport_rect().size
	modal.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_close_map_pile())
	_plate_button(modal, "Back to map", Rect2(14, 10, 110, 40), _close_map_pile)
	if names.is_empty():
		_at_rect(modal, label(modal, heading, 22), Rect2(125, 12, viewport.x - 250, 40))
		return
	var home: Vector3 = table._project(viewport * Vector2(0.5, 0.6), 0.1)
	_show_fan(heading, names, Rect2(), null, home, false, sources)

func _close_map_pile() -> void:
	if is_instance_valid(board_fan):
		if board_fan.closing: return
		board_fan.close(true)
		await board_fan.closed
		board_fan = null
	if is_instance_valid(modal):
		remove_child(modal)
		modal.queue_free()
		modal = null
	if is_instance_valid(content): content.show()
	if rendered_size != get_viewport_rect().size: render()
	else: _continue_map()

func _return_to_map() -> void :
	render()

func _score() -> void :
	if animated_score_round != rules.round_number:
		animated_score_round = rules.round_number
		if not Motion.skip_visuals() and rules.round_points.any( func(entry): return entry.points > 0):
			await _animate_points()
	var sheet := _overlay("Round %d scoring" % rules.round_number)
	for points in rules.round_points:
		label(sheet, "%s  ·  %s" % [rules.location_name(points.at),
			"%s +%d VP" % [Rules.SEATS[points.seat], points.points] if points.seat >= 0 else "Unoccupied"], 17)
	label(sheet, "%d – %d VP" % rules.scores, 22)
	if rules.winner >= 0:
		label(sheet, "You win" if rules.winner == 0 else "Rival wins", 24)
		button(sheet, "New Map match", func(): open(rules.target))
		button(sheet, exit_label, func(): exited.emit())
	else: button(sheet, "Recover units and start next round", _start_next_round)

func _animate_points() -> void :
	resolving_motion = true
	var blocker := _block_motion_input()
	var tally := rules.scores.duplicate()
	for entry in rules.round_points:
		if entry.seat >= 0: tally[entry.seat] -= entry.points
	score_label.text = _score_text(tally)
	await get_tree().process_frame
	for entry in rules.round_points:
		if entry.points <= 0: continue
		var field: Rect2 = field_cards[entry.at].rect
		var badge := label(self, "+%d VP" % entry.points, 23)
		badge.add_theme_font_override("font", Hud.TYPE)
		_ink(badge)
		badge.modulate = COLORS[entry.seat].lightened(0.22)
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.z_index = 3
		badge.position = field.get_center() - badge.get_minimum_size() * 0.5
		var score_rect := score_label.get_global_rect()
		var end := Vector2(score_rect.position.x + score_rect.size.x * (0.1 if entry.seat == 0 else 0.62), score_rect.get_center().y)
		var motion := Motion.tween(self)
		motion.tween_interval(0.13)
		motion.tween_property(badge, "position", end - badge.get_minimum_size() * 0.5, 0.48).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		motion.parallel().tween_property(badge, "modulate:a", 0.0, 0.17).set_delay(0.34)
		await motion.finished
		tally[entry.seat] += entry.points
		score_label.text = _score_text(tally)
		badge.queue_free()
	blocker.queue_free()
	resolving_motion = false

func _start_next_round() -> void :
	var home := rules.recovering(0)
	if home.size() > Rules.CAP:
		_choose_units("Choose five units to keep at base", home,
			"The remaining units are discarded. Their Gear returns to your supply.", _resolve_recovery, _score)
	else: _resolve_recovery()

func _resolve_recovery(keep: Array = []) -> void :
	if resolving_motion: return
	var previous := unit_visuals.duplicate()
	if rules.next_round(keep): _present_unit_changes(previous)

# Opening draft: pick one of the face-up Tier 1 cards (snake order).
func _draft_sheet() -> void:
	var sheet := _overlay("Opening draft")
	var mine := Rules.DRAFT_ORDER.slice(rules.draft_pick).filter(func(seat): return (rules.first if seat == 0 else 1 - rules.first) == 0).size()
	label(sheet, "Pick a Tier 1 unit for your base. Order: first player, other, other, first. You have %d pick%s left." % [mine, "" if mine == 1 else "s"], 15)
	for index in rules.draft.size():
		var card: Dictionary = rules.cards[rules.draft[index]]
		var pick := button(sheet, "%s · Power %s · %s" % [card.name, str(card.get("power_text", int(card.power))), card.text], func():
			var previous := unit_visuals.duplicate()
			if rules.draft_unit(index): _present_unit_changes(previous))
		pick.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pick.custom_minimum_size.x = 420

# Mobilize on your base: ready some defeated units now.
func _ready_sheet() -> void:
	var room: int = rules.ready_room()
	var sheet := _overlay("Ready defeated units")
	label(sheet, "Return up to %d defeated unit%s to your base now. The rest return free next round." % [room, "" if room == 1 else "s"], 15)
	var chosen := []
	var confirm := Button.new()
	for unit in rules.players[0].recover:
		var check := CheckButton.new()
		check.text = unit.name + ((" · " + unit.gear) if not unit.gear.is_empty() else "")
		sheet.add_child(check)
		check.toggled.connect(func(on):
			if on: chosen.append(unit.id)
			else: chosen.erase(unit.id)
			confirm.disabled = chosen.is_empty() or chosen.size() > room
			confirm.text = "Ready %d" % chosen.size())
	confirm.text = "Ready 0"
	confirm.disabled = true
	confirm.pressed.connect(func():
		var previous := unit_visuals.duplicate()
		if rules.ready_units(chosen): _present_unit_changes(previous))
	sheet.add_child(confirm)
	Hud.apply(confirm, "primary", true)
	button(sheet, "Skip", _finish_order)

# Scrap Dealer found a gear: buy it for its price or pass.
func _dealer_sheet() -> void:
	var card: Dictionary = rules.cards[rules.dealer]
	var cost := int(card.cost)
	var sheet := _overlay("Scrap Dealer found %s" % card.name)
	label(sheet, card.text, 15)
	var buy := button(sheet, "Buy · %d water" % cost, func():
		if rules.dealer_choice(true): render())
	Hud.apply(buy, "primary", true)
	buy.disabled = int(rules.players[0].water) < cost
	button(sheet, "Pass", func():
		if rules.dealer_choice(false): render())

func _choose_units(title: String, units: Array, detail: String, done: Callable, cancel: = Callable()) -> void :
	var sheet := _overlay(title)
	label(sheet, detail, 15)
	var retained := []
	var confirm := Button.new()
	for unit in units:
		var check := CheckButton.new()
		check.text = unit.name + ((" · " + unit.gear) if not unit.gear.is_empty() else "")
		sheet.add_child(check)
		check.toggled.connect( func(on):
			if on: retained.append(unit.id)
			else: retained.erase(unit.id)
			confirm.disabled = retained.size() != Rules.CAP)
	confirm.text = "Confirm five"
	confirm.disabled = true
	confirm.pressed.connect( func(): done.call(retained))
	sheet.add_child(confirm)
	button(sheet, "Cancel", cancel if cancel.is_valid() else render)

func _formation() -> void :
	focused_field = -1
	table._reset_zoom()
	clear()
	board.reset()
	content = ColorRect.new()
	content.color = Color("#211d18bc")
	add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var player: Dictionary = rules.players[0]
	var bonus := rules.battle_bonuses(0)
	var draft := Draft.new()
	draft.configure_map(rules.combat, rules.battle.armies[0],
		{"arm": player.arm + bonus.arm, "sh": player.sh + bonus.sh, "rec": int(player.get("drifters", 0))}, player.gear)
	var screen := Editor.new()
	content.add_child(screen)
	screen.present(draft, "Battle at " + rules.location_name(rules.battle.at), "Your lineup", "Fight", false, "", map_glossary)
	screen.locked.connect(_launch_battle.bind(screen, draft))

func _launch_battle(editor: Editor, draft: Draft) -> void:
	if resolving_motion or rules.phase != "formation": return
	resolving_motion = true
	var sources := {}
	if not Motion.skip_visuals():
		await editor.gather()
		if not is_instance_valid(editor) or not is_inside_tree(): return
		if is_instance_valid(editor.gather_face):
			sources[0] = editor.gather_face.get_global_rect()
	var formations := [draft.deck, await rival.choose_lineup_async(rules, 1, self)]
	if not is_inside_tree() or rules.phase != "formation": return
	resolving_motion = false
	_playback(rules.enter_battle(formations), sources)

func _playback(state: Dictionary, sources := {}) -> void :
	clear()
	content = ColorRect.new()
	content.color = Color("#211d18bc")
	add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var screen := Playback.new()
	content.add_child(screen)
	screen.present(state, Rules.SEATS, rules.combat, map_glossary)
	screen.proceed.connect( func():
		if resolving_motion or rules.phase != "battle": return
		var previous := unit_visuals.duplicate()
		var field: int = rules.battle.at
		var armies: Array = rules.battle.armies[0] + rules.battle.armies[1]
		var before_recovery: Array = rules.players.map( func(player): return player.recover.size())
		var slots := _unit_slots(unit_areas[field], armies.size())
		for index in armies.size():
			var unit: Dictionary = armies[index]
			previous[unit.id] = {"at": field, "rect": slots[index], "height": 0.23, "ready": true}
		rules.finish_battle(state.battle)
		var owner := rules.control(field)
		var held_line: String = ["You hold", "Rival holds"][owner] if owner >= 0 else "Unoccupied"
		var recovery := int(rules.players[0].recover.size()) - int(before_recovery[0])
		var battle_line: String = "%s · %s" % [rules.location_name(field), held_line]
		if recovery > 0: battle_line += " · %d recovering at base" % recovery
		order_cue = {"at": field, "seat": owner if owner >= 0 else 0, "text": battle_line}
		_present_unit_changes(previous))
	screen.play_entrance(sources)

func _schedule_ai() -> void :
	if pending_ai or placing_order or resolving_motion or focused_field >= 0 or is_instance_valid(inspect) or is_instance_valid(modal): return
	pending_ai = true
	await get_tree().create_timer(0.37).timeout
	if rules.active != 1 or focused_field >= 0 or is_instance_valid(inspect) or is_instance_valid(modal) or rules.phase in ["formation", "battle", "score"]:
		pending_ai = false
		return
	# pending_ai stays set while the rival thinks so no second search starts.
	var phase: String = rules.phase
	var move: Dictionary = await rival.decide_async(rules, self)
	pending_ai = false
	if not is_inside_tree() or rules.active != 1 or rules.phase != phase: return
	if phase == "planning":
		_animate_order(move.action, move.at, 1)
	elif phase == "resolve":
		_reveal_order(move.at)
	else:
		var previous := unit_visuals.duplicate()
		var base := location_rects[Rules.BASES[1]] as Rect2
		var card_size := Vector2(card_height * UNIT_RATIO, card_height)
		var source := Rect2(Vector2(base.end.x + 10, base.position.y + 24), card_size)
		if not Moves.apply(rules, move): rules.finish_order()
		_present_unit_changes(previous, {"rect": source})

func _menu() -> void :
	if placing_order or resolving_motion: return
	var sheet := _overlay("Map match")
	button(sheet, "Resume", _return_to_map)
	button(sheet, exit_label, func(): exited.emit())

func _overlay(title: String, dock_to_bottom: = false) -> VBoxContainer:
	if is_instance_valid(modal):
		remove_child(modal)
		modal.queue_free()
	var cover := ColorRect.new()
	cover.color = Color(0.02, 0.02, 0.02, 0.18 if dock_to_bottom else 0.67)
	modal = cover
	add_child(modal)
	modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center: Container
	if dock_to_bottom:
		var dock := VBoxContainer.new()
		dock.alignment = BoxContainer.ALIGNMENT_END
		center = dock
		cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	else: center = CenterContainer.new()
	modal.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = minf(get_viewport_rect().size.x - 28, 744)
	if dock_to_bottom: panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.add_theme_stylebox_override("panel", _style(Color("#27241d"), Color("#94744c"), 14))
	center.add_child(panel)
	var sheet := VBoxContainer.new()
	sheet.add_theme_constant_override("separation", 7)
	panel.add_child(sheet)
	label(sheet, title, 22)
	return sheet

func _location_receiver(target: Control, location: int) -> void :
	target.set_drag_forwarding(Callable(), func(_position, value): return _can_drop(location, value),
		func(_position, value): _drop(location, value))

func _hover_card(source: Control, mesh: MeshInstance3D) -> void :
	if not mesh.has_meta("slot_pose"): mesh.set_meta("slot_pose", mesh.global_transform)
	source.mouse_entered.connect( func():
		if not placing_order and not resolving_motion and not is_instance_valid(inspect) and not get_viewport().gui_is_dragging():
			table._show_hover(mesh, 18.0))
	source.mouse_exited.connect( func():
		if table.hovered_card == mesh: table._show_hover(null))

func _drag(source: Control, payload: Dictionary, mesh: MeshInstance3D, location: = -1) -> void :
	var start := func(_position):
		if placing_order or resolving_motion or mesh.has_meta("returning_to_slot") or (source is Button and source.disabled): return null
		if not _has_drop_target(payload):
			table.reject_card_drag(mesh)
			return null
		table.begin_map_drag(mesh, pointer)
		drag_mesh = mesh
		if payload.kind == "order": _show_order_targets(payload.action)
		source.set_drag_preview(Control.new())
		return payload
	if location < 0: source.set_drag_forwarding(start, Callable(), Callable())
	else: source.set_drag_forwarding(start, func(_position, value): return _can_drop(location, value),
		func(_position, value): _drop(location, value))

func _has_drop_target(payload: Dictionary) -> bool:
	if rules.active != 0: return false
	match payload.kind:
		"order": return location_rects.keys().any( func(at): return _legal_order_target(at, payload.action))
		"purchase":
			var offers := rules.shop_offers()
			return rules.phase == "shop" and payload.index < offers.size() and rules.buys > 0 and rules.players[0].water >= rules.shop_price(offers[payload.index])
		"sale": return rules.phase == "shop"
		"unit":
			if rules.phase == "produce_move":
				return location_rects.keys().any( func(at): return rules.can_produce_shift(payload.id, at))
			return rules.phase == "move" and _can_drop(rules.order.at, payload)
	return false

func _legal_order_target(location: int, action: String) -> bool:
	return rules.phase == "planning" and rules.active == 0 and rules.legal_order(0, action, location)

func _order_target_quad(location: int) -> PackedVector2Array:
	if location < 3:
		var card: Node3D = field_cards[location].mesh
		return table._face_quad(card.global_transform)
	var rect: Rect2 = location_rects[location]
	return PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])

func _show_order_targets(action: String) -> void :
	drag_action = action
	for location in location_rects:
		if not _legal_order_target(location, action): continue
		var tint := Polygon2D.new()
		tint.polygon = _order_target_quad(location)
		tint.color = Color("#f3dfa542")
		tint.z_index = 2
		add_child(tint)
		drag_guides[location] = tint


	order_drop_surface = Control.new()
	add_child(order_drop_surface)
	order_drop_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	order_drop_surface.mouse_filter = Control.MOUSE_FILTER_STOP
	order_drop_surface.set_drag_forwarding(Callable(),
		func(_at, value): return _order_drop_location(value) >= 0,
		func(_at, value):
			var location := _order_drop_location(value)
			if location >= 0: _drop(location, value))
	_update_order_hover()

func _order_drop_location(value) -> int:
	if not value is Dictionary or value.get("kind") != "order" or value.get("action") != drag_action: return -1
	if placing_order or resolving_motion: return -1
	for location in drag_guides:
		if _legal_order_target(location, drag_action) and Geometry2D.is_point_in_polygon(pointer, drag_guides[location].polygon):
			return location
	return -1

func _update_order_hover() -> void :
	hovered_destination = _order_drop_location({"kind": "order", "action": drag_action})
	for location in drag_guides:
		var guide: Polygon2D = drag_guides[location]
		var targeted: bool = hovered_destination == location
		guide.color = Color("#fff0b780") if targeted else Color("#f3dfa542")

func _end_drag(return_home: = true) -> Tween:
	var motion: Tween
	if is_instance_valid(table): motion = table.end_map_drag(return_home)
	drag_mesh = null
	drag_action = ""
	hovered_destination = -1
	if is_instance_valid(order_drop_surface):
		order_drop_surface.hide()
		order_drop_surface.queue_free()
	order_drop_surface = null
	for guide in drag_guides.values(): guide.queue_free()
	drag_guides.clear()
	return motion

func _style(fill: Color, border: Color, margin: = 6) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	for edge in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]: style.set_content_margin(edge, margin)
	return style

func label(parent: Control, words: String, size_px: int) -> Label:
	var node := Label.new()
	node.text = words
	node.add_theme_font_size_override("font_size", size_px)
	if node.get_parent() == null: parent.add_child(node)
	return node

func button(parent: Control, words: String, action: Callable) -> Button:
	var node := Button.new()
	node.text = words
	Hud.apply(node, "secondary", get_viewport_rect().size.x <= 640)
	if node.get_parent() == null: parent.add_child(node)
	node.pressed.connect(action)
	return node

func _open_inspector(title: String, description: String, art_path: String, source: Node3D, index: = -1, height_to_width: = 1.0 / UNIT_RATIO, order_action := "", order_index := -1) -> void :
	if is_instance_valid(inspect): return
	inspect = Inspector.new()
	add_child(inspect)
	var options := []
	if index >= 0:
		var price := rules.shop_price(title)
		options.append({"id": str(index), "kind": "buy", "price": price, "label": "Buy " + title,
			"enabled": rules.buys > 0 and rules.players[0].water >= price})
		inspect.chosen.connect( func(id, _mesh, _position): _close_inspector();_buy(int(id)))
	if not order_action.is_empty() and rules.active == 0:
		options.append({"id": "order", "kind": "order", "label": "Choose destination", "enabled": true})
		inspect.chosen.connect(func(_id, _mesh, _position):
			inspect.set_meta("chosen_order", order_action)
			inspect.close_animated())
	var origin := {"use_provided_art": true, "height_to_width": height_to_width}
	if is_instance_valid(source):
		origin.node = source
		origin.rest_pose = table._rest_pose(source)
		origin.quad = table._face_quad(source.global_transform)
	if index >= 0:
		origin.drop_zone = func(point): return "own" if location_rects[rules.order.at].has_point(point) else ""
	inspect.dismissed.connect( func():
		var chosen_order: String = inspect.get_meta("chosen_order", "")
		_close_inspector()
		if not chosen_order.is_empty():
			choice = chosen_order
			choice_index = order_index
			render()
		elif rendered_size != get_viewport_rect().size and not is_instance_valid(modal): render()
		elif rules.active == 1: _schedule_ai())
	inspect.display(table, origin, title, description, art_path, options, [description] if not description.is_empty() else [], map_glossary)

func _close_inspector() -> void :
	if not is_instance_valid(inspect): return
	inspect.release_source()
	remove_child(inspect)
	inspect.queue_free()
	inspect = null

func _input(event: InputEvent) -> void :
	if event is InputEventMouse or event is InputEventScreenDrag or event is InputEventScreenTouch:
		pointer = event.position
		if is_instance_valid(table) and is_instance_valid(table.map_drag_card): table._track_drag(pointer)
		if not drag_action.is_empty(): _update_order_hover()
	if get_viewport().gui_is_dragging() and is_instance_valid(drag_mesh) and event.is_action_pressed("ui_cancel"):
		get_viewport().gui_cancel_drag()
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(modal) and is_instance_valid(board_fan) and not board_fan.dock.has_area() and not is_instance_valid(inspect):
		if event.is_action_pressed("ui_cancel"):
			_close_map_pile()
			get_viewport().set_input_as_handled()
		elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			board_fan.scroll(-72 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 72)
			get_viewport().set_input_as_handled()
		return
	if placing_order or resolving_motion or not drag_action.is_empty() or is_instance_valid(inspect) or is_instance_valid(modal) or not rules: return
	if rules.phase == "move" and not selected.is_empty() and event.is_action_pressed("ui_cancel"):
		_stage_move([])
		get_viewport().set_input_as_handled()
		return
	if focused_field >= 0 and event.is_action_pressed("ui_cancel"):
		_unfocus()
		get_viewport().set_input_as_handled()
		return
	if not event is InputEventMouseButton or not event.pressed: return
	if event.button_index == MOUSE_BUTTON_WHEEL_DOWN and focused_field >= 0:
		_unfocus()
		get_viewport().set_input_as_handled()
	elif event.button_index == MOUSE_BUTTON_WHEEL_UP and focused_field < 0 and rules.phase in ["planning", "resolve", "move", "shop"]:
		for location in 3:
			if location_rects.has(location) and location_rects[location].has_point(event.position):
				_focus_field(location)
				get_viewport().set_input_as_handled()
				return

func _focus_field(location: int) -> void :
	if placing_order or resolving_motion or not field_cards.has(location): return
	focused_field = location
	render()

func _unfocus() -> void :
	focused_field = -1
	render()

func _close_focus_panel() -> void :
	if is_instance_valid(focus_panel):
		remove_child(focus_panel)
		focus_panel.queue_free()
	focus_panel = null

func _show_focus() -> void :
	var focus: Dictionary = field_cards[focused_field]
	var card: MeshInstance3D = focus.mesh
	var area: Rect2 = focus.rect
	var viewport := get_viewport_rect().size
	var scale_to := clampf(minf(viewport.x * 0.77 / area.size.x, viewport.y * 0.7 / area.size.y), 1.32, 2.85)
	table._zoom_at(area.get_center(), Vector2(viewport.x * 0.5, viewport.y * 0.48), scale_to)
	content.hide()
	focus_panel = Control.new()
	focus_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(focus_panel)
	focus_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var back := _plate_button(focus_panel, "Full map", Rect2(15, 12, 112, 37), _unfocus)
	back.tooltip_text = "Return to the full map (Escape or scroll down)"
	var field: Dictionary = rules.fields[focused_field]
	var info := PanelContainer.new()
	info.add_theme_stylebox_override("panel", _style(Color("#29251eee"), Color("#d4b57d"), 8))
	_at_rect(focus_panel, info, Rect2(viewport.x * 0.1, viewport.y - 55, viewport.x * 0.8, 44))
	var rule := label(info, field.effect, 16 if viewport.x > 600 else 12)
	rule.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rule.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var corners: PackedVector2Array = table._face_quad(card.global_transform)
	var hit_rect := Rect2(corners[0], Vector2.ZERO)
	for point in corners: hit_rect = hit_rect.expand(point)
	var read_card := _hit(focus_panel, hit_rect, _inspect_battlefield.bind(focused_field))
	read_card.accessibility_name = "Inspect " + field.name
	read_card.tooltip_text = "Inspect " + field.name
