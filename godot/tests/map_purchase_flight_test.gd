extends SceneTree

const Lab = preload("res://map_lab/map_lab.tscn")
const Feel = preload("res://map/feel.gd")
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
	# Exercise the case where the rim is still fading as the sheet lands.
	Feel.values.fade_out_ms = 975
	s.hover_preview.tuning.shop.purchase_flip = 400
	for slot in [4,1,5]:
		s.shop_lab.start(s,2)
		if slot == 5:
			var market = s.rules.state.market
			market.row[1] = market.gear_names[0]
			s.render()
		await create_timer(1.1).timeout
		var card: MeshInstance3D = s.shop_sources[slot].mesh
		var glow = card.get_node("SelectionFX")
		var origin: Vector2 = s.table.cam.unproject_position(card.global_position)
		s.table.begin_map_drag(card,origin,1.2,s.card_height * s.Tabletop.L.HAND_SCALE)
		s.drag_mesh = card
		s.merchant.start_purchase(s,card,slot)
		var destination: Rect2 = s.tabletop.gear_areas[0] if slot == 5 else s.location_rects[3]
		s.table._track_drag(destination.get_center())
		s.table._follow_held(0.03)
		await create_timer(0.55).timeout
		var start := card.global_transform
		s._buy(slot)
		await create_timer(0.16).timeout
		check(is_instance_valid(card) and card.is_visible_in_tree() and not card.global_transform.is_equal_approx(start),
			"Purchase moves the original sheet for slot %d" % slot)
		check(is_instance_valid(glow) and glow.get_parent() == card and glow._fade > 0 and glow._fade < 1,
			"Fading rim follows the traveling sheet for slot %d" % slot)
		await create_timer(0.33).timeout
		check(is_instance_valid(glow) and glow.is_visible_in_tree() and glow._fade > 0 and glow._fade < 0.6,
			"Rim continues fading on the settled print for slot %d" % slot)
		await create_timer(0.65).timeout
		check(not is_instance_valid(glow) and not is_instance_valid(card) and not s.resolving_motion,
			"Purchase clears temporary nodes and releases input for slot %d" % slot)
		if slot == 5:
			check(s.tabletop.latest_gear.has(0) and s.tabletop.latest_gear[0].rect == destination,"Gear lands in stitched area")
	if failures == 0: print("PASS: support, gear and unit flight continuity, rim fade through landing and cleanup")
	quit(failures)
