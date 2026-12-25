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
	for slot in [1,8]:
		s.shop_lab.start(s,2)
		var market = s.rules.state.market
		market.hand[1] = market.hand[0]
		s.render()
		await create_timer(1.1).timeout
		var played: MeshInstance3D = s.shop_sources[slot].mesh
		s.merchant.start_purchase(s,played,slot)
		await create_timer(0.08 if slot == 1 else 0.3).timeout
		var old := Hand.survivors(s.hand_meshes[0],played)
		s._buy(slot)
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
