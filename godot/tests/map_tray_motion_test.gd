extends SceneTree
const Lab = preload("res://map_lab/map_lab.tscn")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		printerr("FAIL: ",message)

func _run() -> void:
	root.size = Vector2i(1600,900)
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	var s = app.map_screen
	s.pending_ai = true
	await create_timer(0.5).timeout
	var state = s.rules.state
	state.active = 0
	state.phase = "resolve"
	for stack in state.board.stacks: stack.clear()
	state.board.stacks[3].append({"action":"Shop","seat":0,"at":3})
	state.board.stacks[4].append({"action":"Shop","seat":1,"at":4})
	s.render()
	await process_frame
	var poses := {}
	for id in s.unit_visuals: poses[id] = s.unit_visuals[id].mesh.global_transform
	var field: Transform3D = s.field_cards[1].mesh.global_transform
	check(s.rules.reveal(3),"Open base Shop")
	s.render()
	check(s.merchant.controls.position.y < 0,"Tray enters from above")
	for id in poses: check(poses[id].is_equal_approx(s.unit_visuals[id].mesh.global_transform),"Shop entry keeps unit position")
	check(field.is_equal_approx(s.field_cards[1].mesh.global_transform),"Shop entry keeps battlefield position")
	await create_timer(1.05).timeout
	s._draw_units(1)
	await create_timer(0.8).timeout
	var tray: MeshInstance3D = s.merchant.group.get_node("MerchantTray")
	var expanded := tray.global_transform
	var size := tray.get_aabb().size
	var support: Transform3D = s.shop_sources[2].mesh.global_transform
	var hand: Transform3D = s.hand_meshes[0][0].mesh.global_transform
	s._draw_units(2)
	tray = s.merchant.group.get_node("MerchantTray")
	check(expanded.is_equal_approx(tray.global_transform),"Tray stays put at last draw")
	check(support.is_equal_approx(s.shop_sources[4].mesh.global_transform),"Support stays put at last draw")
	check(hand.is_equal_approx(s.hand_meshes[0][0].mesh.global_transform),"Existing hand begins at previous pose")
	await create_timer(1.7).timeout
	check(size.is_equal_approx(tray.get_aabb().size),"Tray retains physical size")
	var shift := tray.global_position - expanded.origin
	check(shift.z < 0,"Tray retracts")
	check((support.origin + shift).is_equal_approx(s.shop_sources[4].mesh.global_position),"Support travels with tray")
	check(not hand.is_equal_approx(s.hand_meshes[0][0].mesh.global_transform),"Existing hand makes room")
	var market = state.market
	var expected: Array = market.unit_decks.duplicate(true)
	var cards: Array = s.hand_meshes[0].duplicate()
	var costs: Array = s.merchant.hand_costs(s)
	for i in costs.size(): expected[costs[i]-1].append(market.hand[i])
	var last: Transform3D = cards.back().mesh.global_transform
	s._finish_order()
	await create_timer(0.31).timeout
	check(cards.back().mesh.global_transform.is_equal_approx(last), "Stagger holds the last card in place")
	check(not cards[0].mesh.global_transform.is_equal_approx(hand), "First return underway")
	await create_timer(0.53).timeout
	check(tray.global_transform.is_equal_approx(expanded), "Tray waits for the last return")
	check(market.hand.size() == 4, "Animation does not consume cards early")
	await create_timer(0.34).timeout
	for i in cards.size():
		var card: MeshInstance3D = cards[i].mesh
		var top: MeshInstance3D = s.merchant.deck_tops[costs[i]]
		var delta := top.global_position - card.global_position
		check(card.get_parent() == s.merchant.group and card.global_basis.y.y < 0, "Returned face down on tray")
		check(delta.y > 0 and Vector2(delta.x,delta.z).length() < 0.001, "Tucked under correct cost")
	await create_timer(1.05).timeout
	check(market.hand.is_empty() and market.unit_decks == expected, "Each card bottomed exactly once in order")
	if failures == 0: print("PASS: shop entry, deal continuity, rigid tray, bell returns before exit")
	quit(failures)
