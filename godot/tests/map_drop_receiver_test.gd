extends SceneTree

const Lab = preload("res://map_lab/map_lab.tscn")
const Motion = preload("res://game_motion.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	Motion.preview["animations"] = false
	root.size = Vector2i(1600, 900)
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	var s = app.map_screen
	s.pending_ai = true
	var rules = s.rules
	var state = rules.state
	s.pointer = s.field_cards[0].rect.get_center()
	s._show_order_targets("Shop")
	var old_receiver = s.drop_surface
	check(old_receiver.destination({"kind":"order","action":"Shop","hand_index":0}) == 0, "Matches an order with slot metadata")
	check(old_receiver.destination({"kind":"order","action":"Produce"}) == -1, "Rejects a different held order")
	s._end_drag(false)
	s._show_order_targets("Shop")
	check(old_receiver.destination({"kind":"order","action":"Shop"}) == -1, "Retired receiver cannot commit into a new drag")
	s._end_drag(false)

	s.shop_lab.start(s,2)
	s.pointer = s.location_rects[3].get_center()
	s.merchant.start_purchase(s,s.shop_sources[0].mesh,0)
	var receiver = s.drop_surface
	var purchase := {"kind":"purchase","index":0}
	check(receiver.destination(purchase) == 3 and s.hovered_destination == 3, "Shop guide and drop agree")
	check(receiver.destination({"kind":"purchase","index":1}) == -1, "Rejects a different offer")
	var player: Dictionary = s.rules.state.players[0]
	var initial: int = player.water
	player.water = 0
	receiver._drop_data(Vector2.ZERO,purchase)
	check(s.rules.state.market.hand.size() == 4, "Revalidate price at drop time")
	player.water = initial
	receiver._drop_data(Vector2.ZERO,purchase)
	check(s.rules.state.market.hand.size() == 3, "Drop commits an affordable purchase")
	s.shop_lab.restore(s)

	state.phase = "move"
	state.active = 0
	state.order = {"at":1,"action":"Produce","seat":0,"pack_origin":0,"pack_limit":1}
	s.render()
	var a = rules.at(0,0)[0]
	var b = rules.at(0,0)[1]
	var drag := {"kind":"unit","id":b.id}
	check(not rules.can_stage_move(1,1,[a.id]) and not rules.can_stage_move(0,0,[a.id]), "Wrong seat and destination")
	check(not rules.can_stage_move(0,1,[rules.at(1,1)[0].id]), "Rival cannot be staged")
	s._unit_click(a,0)
	check(s.selected == [a.id] and not s._can_drop(1,drag), "Click fills the pack and rejects the next preview")
	s._drop(1,drag)
	check(s.selected == [a.id] and not rules.move([a.id,b.id]), "Direct drop and command both respect pack limit")
	s._unit_click(a,0)
	check(s.selected.is_empty() and s._can_drop(1,drag), "Click unstages the unit and enables drop")
	s._drop(1,drag)
	s._unit_click(a,0)
	check(s.selected == [b.id], "Click respects a pack filled by dragging")
	state.order.pack_limit = 2
	check(not s._can_drop(1,drag) and not rules.move([b.id,b.id]), "A duplicate ID cannot fill two slots")
	s._unit_click(a,0)
	check(s.selected == [b.id,a.id] and rules.move(s.selected), "Two-unit pack commits the staged members")
	Motion.preview.clear()
	if failures == 0: print("PASS: receiver identity, stale drags, click/drop and movement parity")
	quit(failures)
