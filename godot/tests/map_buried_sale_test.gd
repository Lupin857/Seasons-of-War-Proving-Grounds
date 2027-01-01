extends "res://tests/map_inspector_sale_test.gd"

func _run() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	for dims in [Vector2i(1600,900), Vector2i(3440,1377)]:
		root.size = dims
		root.content_scale_size = dims
		var app = Lab.instantiate()
		root.add_child(app)
		await process_frame
		await process_frame
		screen = app.map_screen
		screen.pending_ai = true
		await create_timer(0.65).timeout
		await _exercise()
		app.queue_free()
		await process_frame
		await process_frame
	if not failures: print("PASS: Escape and exact buried duplicate sale at both desktop sizes")
	quit(failures)

func _exercise() -> void:
	screen.shop_lab._army.select(0)
	screen.shop_lab.start(screen,2)
	await create_timer(1.2).timeout
	var rules = screen.rules
	var player: Dictionary = rules.state.players[0]
	var market = rules.state.market
	var deck: Array = market.unit_decks[0]
	var pair := deck.find_custom(func(title): return deck.count(title) >= 2)
	check(pair >= 0, "Two copies available in the one-water deck")
	if pair < 0: return
	# Choose the second copy, with a different unit covering it. Neither
	# first-by-name nor top-of-pile selection can pass the sale checks.
	var twin: Dictionary = rules.add_unit(0,deck.pop_at(pair),3)
	deck.erase(twin.name)
	var buried: Dictionary = rules.add_unit(0,twin.name,3)
	var top: Dictionary = rules.add_unit(0,market.unit_decks[1].pop_front(),3)
	screen.render()
	await create_timer(1.2).timeout
	var budget: int = player.water
	var roster: Array = player.units.duplicate(true)
	var decks: Array = market.unit_decks.duplicate(true)
	await open_unit(top.id)
	var fan = screen.board_fan
	if not is_instance_valid(fan): return
	var index: int = fan.source_sheets.find(screen.unit_visuals[buried.id].mesh)
	check(index == 1 and fan.cards.size() == 3, "Middle card in a three-unit inspector")
	if index != 1: return
	var point: Vector2 = fan.poses[index].center
	var target: Vector2 = screen.merchant._deck_rect(1).get_center()
	mouse(point,false,true)
	mouse(point,true)
	mouse(point + Vector2.UP * 22,true,true)
	await process_frame
	mouse(target,true,true)
	await create_timer(0.5).timeout
	check(root.gui_is_dragging() and root.gui_get_drag_data().id == buried.id, "Lift the exact buried copy")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	root.push_input(escape,true)
	check(not root.gui_is_dragging(), "Escape cancels before release over the deck")
	escape.pressed = false
	root.push_input(escape,true)
	mouse(target,false)
	await create_timer(1.8).timeout
	check(player.water == budget and player.units == roster and market.unit_decks == decks, "Escape leaves all stock, units and water intact")
	check(is_instance_valid(fan) and screen.board_fan == fan and not fan.retracted, "Escape restores the inspector")
	if not is_instance_valid(fan) or screen.board_fan != fan: return
	for entry in fan.cards:
		check(entry.node.global_transform.is_equal_approx(entry.node.get_meta("slot_pose")), "Each copy returns to its slot")
	await lift(buried.id, screen.merchant._deck_rect(1).get_center())
	roster.erase(buried)
	decks[0].append(buried.name)
	check(player.units == roster and twin in player.units and top in player.units, "Only the selected copy leaves the pile")
	check(player.water == budget + 1 and market.unit_decks == decks, "One water and one card at the bottom of the correct deck")
	check(not is_instance_valid(screen.board_fan), "Sale closes the inspector")
