extends SceneTree
const App = preload("res://shop.tscn")
const Motion = preload("res://game_motion.gd")
var failures := 0

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		printerr("FAIL: ", message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	Motion.preview["animations"] = false
	for extent in [Vector2i(1280, 720), Vector2i(390, 760), Vector2i(360, 640)]:
		root.content_scale_size = extent
		var app = App.instantiate()
		root.add_child(app)
		await process_frame
		app._start_map(10)
		for pick in 4:
			app.map_screen.rules.pick_draft(pick % 2, 0)
			app.map_screen.rules.deploy_pipewalker(-1)
			app.map_screen.rules.skip_fence()
		var screen = app.map_screen
		screen.pending_ai = true
		var rules = screen.rules
		var state = rules.state
		var market = state.market
		screen._public_market()
		check(screen.board_fan.cards.size() == 5, "Public market available during planning")
		await screen._close_map_pile()
		state.phase = "resolve"
		state.players[0].water = 20
		state.board.stacks[3].append({"action": "Shop", "seat": 0, "at": 3})
		state.board.stacks[4].append({"action": "Shop", "seat": 1, "at": 4})
		rules.reveal(3)
		screen.render()
		await process_frame
		for draw in 2:
			var button = screen.content.find_child("Draw1", true, false)
			check(button != null and not button.disabled, "Same deck available on both draws")
			if screen.on_map:
				for cost in range(1,4):
					var deck = screen.content.find_child("Draw%d" % cost, true, false)
					var gems: Rect2 = screen.merchant._rect((cost-2)*210,-7,82,24)
					check(not deck.get_rect().intersects(gems), "Price gems cannot activate the deck")
					var top = screen.merchant.deck_tops[cost]
					check(deck.get_global_rect().has_point(screen.table.cam.unproject_position(top.global_position)), "Deck face stays clickable")
			if not button: break
			var bar = button.get_parent()
			check(bar.get_global_rect().end.x <= extent.x, "Draw controls fit %s" % extent)
			check(not screen._can_drop(3, {"kind":"purchase", "index":0}), "No buying during draw")
			button.pressed.emit()
			await process_frame
			check(screen.shop_sources.size() == 7 + 2 * draw, "Face-up pair plus shared market")
			for source in screen.shop_sources.values():
				check(screen.dock_rect.encloses(source.rect), "Offer within tray at %s" % extent)
				check(is_instance_valid(screen._front_card(source.rect.get_center())), "Card center is inspectable")
		check(screen.content.find_child("Draw1", true, false) == null, "No third draw button")
		if screen.on_map:
			var hand: Array = market.hand.duplicate()
			market.bonus_offer("Scrap Dealer")
			screen.render()
			check(not market.fence_offers.is_empty(), "Private offer opened")
			screen.merchant.finish(screen)
			check(state.phase == "shop" and market.fence_offers.is_empty() and market.hand == hand, "Bell passes only the current offer")
		check(screen._can_drop(3, {"kind":"purchase", "index":4}), "Shared item can be dragged to base")
		screen._drop(3, {"kind":"purchase", "index":4})
		await process_frame
		check(screen.shop_sources.size() == 8 and market.row.size() == 3, "No instant replenishment")
		screen._drop(3, {"kind":"purchase", "index":0})
		await process_frame
		check(market.unit_buys == 1 and market.market_buys == 0, "Separate allowances")
		screen._finish_order()
		await process_frame
		check(market.row.size() == 4 and market.hand.is_empty(), "Restock and clear hand")
		app.queue_free()
		await process_frame
	Motion.preview.clear()
	if failures == 0: print("PASS: desktop and phone market controls, hands, hit testing and purchases")
	quit(1 if failures else 0)
