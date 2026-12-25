extends SceneTree

const Lab = preload("res://map_lab/map_lab.tscn")
const Hand = preload("res://map/hand_motion.gd")
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",message)

func run() -> void:
	root.size = Vector2i(1600,900)
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var app = Lab.instantiate()
	root.add_child(app)
	await create_timer(0.5).timeout
	var s = app.map_screen
	s.pending_ai = true
	var tuning = s.hover_preview.tuning
	tuning.pages.current_tab = 4
	var slider: HSlider = tuning._sliders.hand_retract_ms
	check(slider.value == 370 and slider.min_value == 100 and slider.max_value == 800, "F6 hand retract range and default")
	for ms in [100,370,800]:
		slider.value = ms
		s._retract_order_hand(s.hand_meshes[0][0].mesh)
		await check_retraction(s, s.hand_meshes[0][1], ms)
		s.render()
	tuning._reset()
	check(Hand.Feel.values.hand_retract_ms == 370 and Hand.Feel.values.return_ms == 470, "Independent retract and return defaults")
	for partial in [false,true]:
		await check_cancel(s,1,partial)
	s.shop_lab.start(s,2)
	await create_timer(1.1).timeout
	tuning.pages.current_tab = 2
	var tray_slider: HSlider = tuning._sliders.tray_drag_ms
	check(tray_slider.value == 470 and tray_slider.max_value >= 1500,"F6 tray pickup range and default")
	tray_slider.value = 1200
	check(tuning.current_settings().tray_drag_ms == 1200 and tuning.shop.drag_clear == 190,"Shop exports independent tray and hand timings")
	for slot in [1,4,8]:
		await check_cancel(s,slot,false)
		await check_cancel(s,slot,true)
	tuning._reset()
	check(tray_slider.value == 470,"Reset restores tray travel")
	tuning.pages.current_tab = 4
	for slot in [1,8]:
		s.shop_lab.start(s,2)
		var market = s.rules.state.market
		market.hand[1] = market.hand[0]
		s.render()
		await create_timer(1.1).timeout
		var played: MeshInstance3D = s.shop_sources[slot].mesh
		slider.value = 800 if slot == 1 else 100
		s.merchant.start_purchase(s,played,slot)
		await check_retraction(s, s.hand_meshes[0][0], int(slider.value))
		var old := Hand.survivors(s.hand_meshes[0],played)
		var offset: Vector2 = s.merchant.controls.position
		s._buy(slot)
		check(s.merchant.controls.position.is_equal_approx(offset),"Early purchase keeps the current tray offset")
		var entries: Array = s.hand_meshes[0]
		check(entries.size() == old.size(),"Purchase keeps the correct surviving slots")
		for i in entries.size():
			check(entries[i].mesh.global_transform.is_equal_approx(old[i]),"No jump on purchase %d" % slot)
		var card: MeshInstance3D = entries[0].mesh
		var rest: Transform3D = s.table._rest_pose(card)
		await create_timer(0.21).timeout
		check(not card.global_transform.is_equal_approx(old[0]) and not card.global_transform.is_equal_approx(rest),"Intermediate return pose")
		await create_timer(0.6).timeout
		check(card.global_transform.is_equal_approx(rest),"Exact landing after reflow")
		check(not s.resolving_motion,"Purchase completes")
	tuning._reset()
	s.shop_lab.start(s,2)
	var state = s.rules.state
	state.active = 1
	state.order.at = 4
	state.players[1].water = 12
	s.render()
	await create_timer(1.1).timeout
	var offers: Array = s.rules.shop_offers()
	var hidden: Dictionary = s._purchase_source(1,1,offers[1])
	check(hidden.hidden and hidden.pose == s.hand_meshes[1][1].mesh.global_transform,"Rival uses its face-down physical slot")
	var shared: Dictionary = s._purchase_source(1,8,offers[8])
	check(not shared.get("hidden",false) and shared.pose == s.shop_sources[8].mesh.global_transform,"Public offer comes from the tray")
	var previous: Dictionary = s.unit_visuals.duplicate()
	check(s.rules.buy(8),"Rival can buy public support")
	s._present_unit_changes(previous,shared)
	check(not s.tabletop.latest_support[1].mesh.visible,"Support waits for incoming card")
	await create_timer(0.8).timeout
	check(s.tabletop.latest_support[1].mesh.visible,"Rival support lands on its own rug")
	if failures == 0: print("PASS: half and full retraction, duplicate offers, tray purchases and rival source privacy")
	quit(failures)

func check_retraction(s, entry: Dictionary, ms: int) -> void:
	var card: MeshInstance3D = entry.mesh
	var start := card.global_position
	await create_timer(0.26).timeout
	var y: float = s.table.cam.unproject_position(card.global_position).y
	var target: float = s.rendered_size.y + entry.rect.size.y * 0.30
	check(not card.global_position.is_equal_approx(start), "Neighbor moves on pickup")
	check(absf(y - target) < 1.0 if ms == 100 else y < target - 1.0, "Retract timing follows F6 at %d ms" % ms)

func check_cancel(s, slot: int, partial: bool) -> void:
	var hand: Array = s.hand_meshes[0]
	var shop: bool = s.merchant.open
	var played: MeshInstance3D = s.shop_sources[slot].mesh if shop else hand[slot].mesh
	var from: Vector2 = s.table.cam.unproject_position(played.global_position)
	s.table.begin_map_drag(played,from,1.2,s.card_height * s.Tabletop.L.HAND_SCALE)
	s.drag_mesh = played
	if shop:
		s.merchant.start_purchase(s,played,slot)
	else:
		s._retract_order_hand(played)
		s.drag_action = hand[slot].action
	s.table._track_drag(Vector2(1350,260))
	s.table._follow_held(0.03)
	await create_timer(0.08 if partial else 0.45).timeout
	if shop and not partial:
		check(s.merchant.slide.is_running() == (slot >= 4),"Only tray offers use slower tray pickup")
		check(s.merchant.controls.position.y < 0,"Tray moves during pickup")
	var neighbor: MeshInstance3D = hand[2].mesh
	var goal: Transform3D = s.table._rest_pose(neighbor)
	var motion: Tween = s._end_drag()
	var duration := float(Hand.Feel.values.return_ms)*0.001
	var closing := false
	while motion.is_valid() and motion.is_running():
		await process_frame
		if not played.has_meta("hand_slot"): continue
		var depth: float = s.table._low_edge_depth(played.global_basis)
		var separation := absf(played.global_position.y - neighbor.global_position.y)
		if separation < depth + s.Tabletop.L.TileStock.CARD_THICKNESS:
			var span := Hand._half_span(played.global_transform) + Hand._half_span(neighbor.global_transform)
			check(neighbor.global_position.x - played.global_position.x >= span, "Higher sheet clears returning card")
		var t := motion.get_total_elapsed_time() / duration
		if t > 0.76 and t < 0.93:
			closing = neighbor.global_position.x < goal.origin.x + Hand._half_span(goal) * 0.75 and neighbor.global_position.z > goal.origin.z
	if played.has_meta("hand_slot"): check(closing,"Fan rises while closing")
	for entry in hand:
		check(entry.mesh.global_transform.is_equal_approx(s.table._rest_pose(entry.mesh)), "Exact resting pose at return deadline")
	check(not s.has_meta("returning_hand"),"No second settling phase")
