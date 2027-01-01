extends SceneTree
const Lab = preload("res://map_lab/map_lab.tscn")
const Layout = preload("res://map_lab/layout.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		printerr("FAIL: ",message)

func check_prints(s, first: int) -> void:
	var shell: MeshInstance3D = s.merchant.group.get_node("MerchantTray")
	var underside := (shell.global_transform * shell.get_aabb()).position.y
	check(s.board.standard_clearance() > 0 and underside > s.board.standard_clearance(),"Solid brass underside clears every standard")
	var cards: Array = []
	for sheets in s.merchant.stacks: cards.append_array(sheets)
	for index in s.shop_sources:
		if index >= first: cards.append(s.shop_sources[index].mesh)
	for mesh in cards:
		var measured := Vector2(mesh.global_basis.x.length(), mesh.global_basis.z.length()) * Layout.Stock.FACE_SIZE
		check(measured.is_equal_approx(Layout.WORLD_CARD),"Tray stock keeps physical size at row %d" % first)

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
	check(not s.merchant.can_finish(s),"Bell waits for the tray and public deal")
	s.merchant.finish(s)
	check(not s.resolving_motion and state.phase == "shop","Premature ring leaves Shop open")
	check(not s.merchant.group.has_node("ServiceBell") and not s.merchant.controls.has_node("MerchantBell"),"Tray carries no second bell")
	for id in poses: check(poses[id].is_equal_approx(s.unit_visuals[id].mesh.global_transform),"Shop entry keeps unit position")
	check(field.is_equal_approx(s.field_cards[1].mesh.global_transform),"Shop entry keeps battlefield position")
	await create_timer(1.05).timeout
	check(s.merchant.can_finish(s),"Bell can close Shop before either draw")
	check_prints(s,0)
	var draw_button: Button = s.merchant.controls.get_node("Draw1")
	var socket: Node3D = s.merchant.group.get_node("Inlay1_0")
	var ring: ShaderMaterial = socket.get_child(1).material_override
	var resting_tint: Color = ring.get_shader_parameter("tint")
	draw_button.mouse_entered.emit()
	check(ring.get_shader_parameter("tint") != resting_tint,"Deck hover brightens the brass ring")
	draw_button.mouse_exited.emit()
	check(ring.get_shader_parameter("tint") == resting_tint,"Deck exit restores brass tint")
	s._draw_units(1)
	check(not s.merchant.can_finish(s),"Bell waits for active deal")
	await create_timer(0.8).timeout
	var tray: MeshInstance3D = s.merchant.group.get_node("MerchantTray")
	var expanded := tray.global_transform
	var size := tray.get_aabb().size
	var support: Transform3D = s.shop_sources[2].mesh.global_transform
	var hand: Transform3D = s.hand_meshes[0][0].mesh.global_transform
	check(is_equal_approx(hand.basis.x.length() * Layout.Stock.FACE_SIZE.x,Layout.WORLD_CARD.x) and hand.origin.y > expanded.origin.y,"Shop hand brings physical stock closer to the camera")
	s._draw_units(2)
	tray = s.merchant.group.get_node("MerchantTray")
	check(expanded.is_equal_approx(tray.global_transform),"Tray stays put at last draw")
	check(support.is_equal_approx(s.shop_sources[4].mesh.global_transform),"Support stays put at last draw")
	check(hand.is_equal_approx(s.hand_meshes[0][0].mesh.global_transform),"Existing hand begins at previous pose")
	await create_timer(1.0).timeout
	check_prints(s,4)
	await create_timer(0.7).timeout
	check_prints(s,4)
	var stock: MeshInstance3D = s.merchant.deck_tops[s.merchant.SHARED_STOCK]
	var first_offer: MeshInstance3D = s.shop_sources[4].mesh
	var stock_quad: PackedVector2Array = s.table._face_quad(stock.global_transform)
	var offer_quad: PackedVector2Array = s.table._face_quad(first_offer.global_transform)
	check(stock_quad[0].y >= 0 and stock_quad[2].x < offer_quad[3].x, "Folded tray retains a separate, fully visible stock deck")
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
	check(s.merchant.can_finish(s),"Bell can close a folded shop")
	s.merchant.finish(s)
	check(not s.merchant.can_finish(s),"Bell cannot start a second exit")
	await create_timer(s.hover_preview.tuning.shop.drag_clear * 0.001 + 0.12).timeout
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
	# Resolve the queued rival order on the same board. The rules can finish
	# the rival's turn before the viewer starts returning their hidden cards.
	check(s.rules.reveal(4),"Open rival base Shop")
	s.render()
	var m = s.merchant
	check(m.controls.position.y > 0,"Rival tray enters from below")
	await m.slide.finished
	var rival_tray: Node3D = m.group.get_node("MerchantTray")
	var rest := rival_tray.global_position
	check(s.table.cam.unproject_position(rest).y > s.rendered_size.y*0.5,"Rival tray on near half")
	for cost in [1,2]:
		m.prepare_draw(s,cost)
		check(s.rules.draw_units(1,cost),"Rival can draw")
		s.render()
		if m.slide.is_running(): await m.slide.finished
		else: await create_timer(m._seconds("deal")+m._seconds("deal_stagger")+0.1).timeout
	rival_tray = m.group.get_node("MerchantTray")
	check(rival_tray.global_position.z > rest.z,"Rival tray folds down")
	check_prints(s,4)
	for point in m._sale_quad(s,m.group.position):
		check(point.y > s.location_rects[1].end.y,"Far mat and battlefield clear for purchases")
	for i in market.hand.size():
		check(s.shop_sources[i].hidden,"Rival hand remains private")
		for point in s.table._face_quad(s.shop_sources[i].mesh.global_transform):
			check(Rect2(Vector2.ZERO,s.rendered_size).has_point(point),"Rival backs stay on screen")
	var strip: float = s.board_access._strip_offset(s)
	m._offset(s,strip)
	var edge: Vector2 = m._sale_quad(s,m.group.position)[0]
	check(absf(edge.y-(s.rendered_size.y-s.board_access.STRIP)) < 1,"Bottom brass strip remains visible")
	m._offset(s,0)
	# The near row is the most vulnerable to cards touching at a steep pitch.
	s.hover_preview.tuning.camera = {"angle":35.0,"height":0.7}
	s.hover_preview.tuning.standards.standard_size = s.hover_preview.tuning.STANDARD_OPTIONS.standard_size[2]
	s.render(true)
	check_prints(s,4)
	var row := [m.deck_tops[m.SHARED_STOCK]]
	for i in range(4,s.shop_sources.size()): row.append(s.shop_sources[i].mesh)
	var right_edge := 0.0
	for card in row:
		var quad: PackedVector2Array = s.table._face_quad(card.global_transform)
		check(minf(quad[0].x,quad[3].x) > right_edge,"Stock and public offers stay separate at maximum pitch")
		right_edge = maxf(quad[1].x,quad[2].x)
	var returns: Array = m.hand_costs(s)
	s.rules.finish_order()
	await m.leave(s,1,returns)
	check(m.controls.position.y > 0,"Exit direction survives turn handoff")
	if failures == 0: print("PASS: shop entry, deal continuity, rigid tray, bell returns before exit")
	quit(failures)
