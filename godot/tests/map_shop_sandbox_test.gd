extends SceneTree
const Lab = preload("res://map_lab/map_lab.tscn")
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
	var tuning = s.hover_preview.tuning
	var lab = s.shop_lab
	var original = s.rules
	var snapshot = original.state.players.duplicate(true)
	tuning.pages.current_tab = 2
	tuning._panel.show()
	await process_frame
	check(tuning.shop.tray_enter == 950 and tuning.shop.retract == 950, "New shop timing defaults")
	lab._army.select(3)
	lab.start(s,0)
	await create_timer(0.8).timeout
	check(lab.active() and s.rules != original and s.rules.state.phase == "shop", "Isolated shop")
	check(s.rules.at(0,3).size() == 3, "Configured units")
	check(s.rules.state.market.draws == 0, "Initial stage")
	s._draw_units(1)
	await create_timer(0.55).timeout
	s._draw_units(2)
	await create_timer(0.95).timeout
	check(s.rules.state.market.hand.size() == 4 and s.merchant.folded, "Both draws settle")
	var sandbox = s.rules
	lab.replay(s)
	await create_timer(0.8).timeout
	check(s.rules == sandbox and s.rules.state.market.hand.size() == 4, "Replay keeps offers")
	s._buy(0)
	await create_timer(1.3).timeout
	check(s.rules.at(0,3).size() == 4 and s.rules.state.players[0].water >= lab.WATER, "Buy and refill")
	lab.start(s,1)
	check(s.rules.state.market.draws == 1 and s.rules.state.market.hand.size() == 2, "One draw preset")
	lab._army.select(0)
	lab.start(s,2)
	check(s.rules.state.market.ready() and s.rules.at(0,3).is_empty(), "Empty base and purchase stage")
	lab.restore(s)
	check(not lab.active() and s.rules == original and s.rules.state.players == snapshot, "Restores original match")
	lab.start(s,0)
	await create_timer(1.1).timeout
	await s.merchant.finish(s)
	check(s.rules == original and not lab.active() and s.rules.state.phase == "planning", "Bell returns to original planning")
	if failures == 0: print("PASS: sandbox stages, shop purchase, replay, refill and return")
	quit(failures)
