extends "res://tests/map_sale_test.gd"

func open_unit(id: int) -> void:
	var point: Vector2 = screen.unit_visuals[id].rect.get_center()
	mouse(point, false, true)
	mouse(point, true)
	mouse(point, false)
	await create_timer(0.75).timeout
	check(is_instance_valid(screen.board_fan) and screen.board_fan.ready_for_input, "Click a physical pile to inspect")

func lift(id: int, target: Vector2) -> void:
	var fan = screen.board_fan
	var index: int = fan.source_sheets.find(screen.unit_visuals[id].mesh)
	var card = fan.cards[index].node
	var point: Vector2 = fan.poses[index].center
	check(card.has_node("SelectionFX") and card.get_node("SelectionFX")._action_visible(), "Sellable unit lit in inspector")
	mouse(point,false,true)
	mouse(point,true)
	mouse(point + Vector2.UP * 22,true,true)
	await process_frame
	mouse(target,true,true)
	await create_timer(0.5).timeout
	check(root.gui_is_dragging() and screen.drag_mesh == card and root.gui_get_drag_data().id == id, "Inspector drag keeps the exact unit")
	check(fan.retracted and is_zero_approx(fan.shade.albedo_color.a), "Cards and dimmer clear the board")
	for entry in fan.cards:
		if entry.node == card: continue
		check(fan.cam.unproject_position(entry.node.global_position).y > root.size.y, "Other cards retract")
	mouse(target,false)
	await create_timer(1.8).timeout

func _run() -> void:
	root.size = Vector2i(1600,900)
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen.pending_ai = true
	await create_timer(0.65).timeout
	screen.shop_lab.start(screen,2)
	await create_timer(1.2).timeout
	var r = screen.rules
	var player = r.state.players[0]
	var wounded = r.add_unit(0,r.state.market.unit_decks[1].pop_front(),3)
	r.state.board.remove_unit(0,wounded,r.state.board.Removal.BATTLE)
	var fresh = r.add_unit(0,r.state.market.unit_decks[0].pop_front(),3)
	screen.render()
	await create_timer(1.2).timeout
	var budget: int = player.water
	await open_unit(fresh.id)
	var fan = screen.board_fan
	if not is_instance_valid(fan):
		quit(1)
		return
	check(fan.cards.size() > 1 and is_equal_approx(fan.shade.albedo_color.a,0.17), "Ready units share a lightly dimmed inspector")
	await lift(fresh.id, Vector2(65,450))
	check(fan == screen.board_fan and not fan.retracted and player.water == budget and fresh in player.units, "A cancelled sale restores the same inspector")
	for entry in fan.cards:
		check(entry.node.global_transform.is_equal_approx(entry.node.get_meta("slot_pose")), "Every inspected card returns home")
	await lift(fresh.id, screen.merchant._deck_rect(1).get_center())
	check(not is_instance_valid(screen.board_fan) and player.water == budget + 1 and fresh not in player.units, "Successful sale closes the inspector")
	await open_unit(wounded.id)
	await lift(wounded.id, screen.merchant._deck_rect(2).get_center())
	check(wounded not in player.recover and player.water == budget + 2, "Defeated units sell through their own pile")
	if not failures: print("PASS: Ready and Defeated inspector sales, cancel, return and dimming")
	quit(failures)
