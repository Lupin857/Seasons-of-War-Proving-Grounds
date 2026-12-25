extends RefCounted

# A short-lived view builder. The screen owns the nodes and the rules own all stock.
const Hud = preload("res://game_hud_style.gd")
const RATIO := preload("res://card_shape.gd").PRINT_RATIO

static func build(screen) -> void:
	var market = screen.rules.state.market
	var viewport: Vector2 = screen.get_viewport_rect().size
	var area: Rect2 = screen.dock_rect
	var compact := area.size.x < 520.0
	var market_area := area
	var units := area
	if compact:
		units.size.y = floorf(area.size.y / 2)
		market_area.position.y += units.size.y
		market_area.size.y -= units.size.y
	else:
		units.size.x = floorf(area.size.x * 0.45) - 6
		market_area.position.x = units.end.x + 12
		market_area.size.x = area.end.x - market_area.position.x
	if not market.fence_offers.is_empty():
		var detail := "1 water off" if market.offer_source == "The Fence" else ("Free gear" if market.offer_source == "Scrap Dealer" else "Buy one at cost")
		_group(screen, area, market.offer_source + "  ·  " + detail, 0, market.fence_offers.size(), 4)
	elif market.workshop:
		_group(screen, area, "Mobile Workshop  ·  %d left" % market.market_buys, 0, market.public_cards().size(), 5)
	else:
		var title := "Units  ·  %d buys left" % market.unit_buys
		if not market.ready():
			title = "Draw two units" if market.draws == 0 else "Draw again  ·  any deck"
		elif market.fallback: title = "Fallback  ·  %d buy total" % market.unit_buys
		_group(screen, units, title, 0, market.hand.size(), 4)
		var shared := "Support / Gear" if compact else "Shared Support / Gear"
		var status := "Shared" if not market.ready() else "%d left" % market.market_buys
		_group(screen, market_area, shared + "  ·  " + status, market.hand.size(), market.public_cards().size(), 5)
	_actions(screen, viewport, market)

static func _group(screen, area: Rect2, title: String, start: int, count: int, slots: int) -> void:
	var market = screen.rules.state.market
	var offers: Array = screen.rules.shop_offers()
	var header = screen.label(screen.content, title, 12 if area.size.x < 350 else 15)
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen._ink(header)
	header.add_theme_color_override("font_color", Hud.BRASS)
	screen._at_rect(screen.content, header, Rect2(area.position, Vector2(area.size.x, 22)))
	var spacing := 5.0
	var width := minf((area.size.x - spacing * (slots - 1)) / slots, (area.size.y - 41) * RATIO)
	var height := width / RATIO
	var left := area.get_center().x - (slots * (width + spacing) - spacing) * 0.5
	for slot in slots:
		var rect := Rect2(left + slot * (width + spacing), area.position.y + 23, width, height)
		var index := start + slot
		# Reserve the far-right slot for the permanent pile even before refill.
		var permanent := slots == 5 and slot == 4
		if permanent: index = start + count - 1
		elif slot >= count or (slots == 5 and slot == count - 1):
			screen.board.card_slot(rect.grow(-1), Color("#493c2e"))
			continue
		var card: Dictionary = screen.rules.state.cards[offers[index]]
		var legal: bool = screen.rules.can_start_purchase(0, index)
		var price: int = screen.rules.shop_price(card.name)
		var tint := Color.WHITE if legal or not market.ready() else Color("#aba59b")
		var mesh: MeshInstance3D = screen.board.place_card(rect, card.art, 0.14, tint)
		screen.shop_sources[index] = {"rect": rect, "mesh": mesh}
		var hit = screen._physical_hit(screen.content, rect, mesh, screen._buy.bind(index) if legal else func(): pass)
		hit.accessibility_name = "%s · %d water" % [card.name, price]
		screen.hover_preview.register(hit, mesh, RATIO, card.art)
		screen._hover_card(hit, mesh)
		if legal: screen._drag(hit, {"kind": "purchase", "index": index}, mesh)
		var text := "%d water" % price if width >= 61 else str(price)
		if permanent: text = "∞  " + str(price)
		var caption = screen.label(screen.content, text, 11)
		caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		screen._ink(caption)
		caption.add_theme_color_override("font_color", Color("#99dfff") if legal or not market.ready() else Color("#c2b3a6"))
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		screen._at_rect(screen.content, caption, Rect2(rect.position.x, rect.end.y, width, 17))

static func _actions(screen, viewport: Vector2, market) -> void:
	var compact := viewport.x < 680
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 3 if compact else 9)
	screen._at_rect(screen.content, bar, Rect2(6, viewport.y - 42, viewport.x - 12, 38))
	if not market.ready():
		for cost in range(1, 4):
			var caption := "%d-cost" % cost if compact else "Draw %d-cost units" % cost
			var draw = screen.button(bar, caption, screen._draw_units.bind(cost))
			draw.name = "Draw%d" % cost
			_sale_deck(screen,draw,cost)
			draw.disabled = not market.can_draw(cost)
			draw.tooltip_text = "%d left in this deck" % market.unit_decks[cost - 1].size()
			Hud.apply(draw, "surface", true)
			draw.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		var water: int = screen.rules.state.players[0].water
		var budget = screen.label(bar, "%d water" % water, 14 if compact else 17)
		budget.add_theme_color_override("font_color", Color("#99dfff"))
		budget.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		budget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if market.can_sell():
			for cost in range(1,4):
				var deck = screen.button(bar,"%d" % cost if compact else "%d-cost deck" % cost,func(): pass)
				Hud.apply(deck,"surface",true)
				deck.tooltip_text = "Drag a matching unit here to sell for +1 Water."
				_sale_deck(screen,deck,cost)
	if not market.fence_offers.is_empty():
		Hud.apply(screen.button(bar, "Pass offer", screen._skip_fence), "primary", true)
	else:
		var finish = screen.button(bar, "Finish" if compact else "Finish Shop", screen._finish_order)
		Hud.apply(finish, "primary", true)

static func _sale_deck(screen, deck: Button, cost: int) -> void:
	deck.set_drag_forwarding(Callable(),
		func(_p,value): return value is Dictionary and value.kind == "sale" and screen.rules.sale_cost(value.id) == cost,
		func(_p,value): screen._sell(value.id,deck.get_global_rect(),cost))
