extends SceneTree

const Lab = preload("res://map_lab/map_lab.tscn")
const Motion = preload("res://game_motion.gd")
var s
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, what: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL: ",what)

func space(echo := false) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	key.echo = echo
	root.push_input(key,true)

func click(plate := false) -> void:
	var button = s.table_bell.button
	var at: Vector2 = button.position + button.ground * (button.plate.get_center() if plate else button.center)
	click_at(at)

func click_at(at: Vector2) -> void:
	var mouse := InputEventMouseMotion.new()
	mouse.position = at
	root.push_input(mouse,true)
	for down in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.pressed = down
		event.button_index = MOUSE_BUTTON_LEFT
		root.push_input(event,true)

func start(action: String, site: int) -> void:
	var state = s.rules.state
	for stack in state.board.stacks: stack.clear()
	state.phase = "resolve"
	state.active = 0
	state.board.stacks[0].append({"seat":1,"action":"Produce","at":0})
	state.board.stacks[site].append({"seat":0,"action":action,"at":site})
	s.render()
	await s._reveal_order(site)
	await process_frame
	await process_frame

func run() -> void:
	root.size = Vector2i(1600,900)
	root.content_scale_size = root.size
	Motion.preview["animations"] = false
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	s = app.map_screen
	s.pending_ai = true
	var bell = s.table_bell.button
	check(bell.model.find_child("BellShell",true,false) != null,"Hand-finished bell by default")
	check(bell.visible and bell.disabled,"Bell idle during planning")
	Motion.preview["animations"] = true
	for seat in 2:
		var bowl = s.tabletop.bowls[seat]
		var water: int = s.rules.state.players[seat].water
		var home: Vector3 = bowl.position
		click_at(s.base_badges[seat].get_global_rect().get_center())
		var moved := false
		if bowl.pile.cfg.get("bowl_rigid",0.) >= .5:
			check(bowl.rigid_active(),"Click starts rigid motion")
			for tick in 240:
				await physics_frame
				moved = moved or not bowl.position.is_equal_approx(home)
				if not bowl.rigid_active(): break
		else:
			bowl._process(0.04)
			moved = not bowl.position.is_equal_approx(home)
			bowl._process(4.0)
		check(not is_instance_valid(s.modal) and moved,"Click shakes bowl without opening holdings")
		check(bowl.position.is_equal_approx(home) and s.rules.state.players[seat].water == water,"Shaking preserves water and returns home")
	Motion.preview["animations"] = false
	var slider: HSlider = s.hover_preview.tuning._sliders.bell_size
	var saved := slider.value
	var foot: Vector2 = bell.position + bell._stage_rect().get_center()
	var widths := []
	for value in [45,96,105,155]:
		slider.value = value
		widths.append(bell._stage_rect().size.x)
		check(foot.distance_to(bell.position+bell._stage_rect().get_center()) < .1,"Stable foot")
		var edge: Vector2 = bell.position + bell.ground * bell.plate.end
		check(edge.x < s.tabletop.point(Vector2(1580,450)).x,"Plate stays inside the paper")
		check(bell._has_point(bell.ground * (bell.plate.get_center()+Vector2(72,0))),"Projected plate edge accepts a click")
		check(not bell._has_point(bell.ground * (bell.plate.get_center()-Vector2(81,0))),"Outside projected plate ignores a click")
		check(bell._has_point(bell.ground * (bell.center+Vector2(45*bell.bell_scale,0))),"Rim clickable")
	check(widths[3] > widths[2]*1.4 and widths[3] > widths[0]*3.3,"Diameter extends beyond previous cap")
	slider.value = 155
	await start("Mobilize",1)
	check(bell.words == "Skip" and not bell.disabled,"Empty move may be skipped")
	space(true)
	s.hover_preview.tuning._panel.show()
	space()
	s.hover_preview.tuning._panel.hide()
	check(s.rules.state.phase == "move","Ignore repeats and F6")
	s._menu()
	space()
	check(s.rules.state.phase == "move","Ignore menu")
	s.render()
	await process_frame
	click(true)
	check(s.rules.state.phase == "resolve" and s.rules.state.active == 1,"Single click skips")
	await start("Shop",3)
	check(bell.words == "Finish Shop" and not bell.disabled,"Finish Shop available")
	space()
	await process_frame
	check(s.rules.state.phase == "resolve","Space closes Shop")
	await start("Mobilize",1)
	var src = s.rules.origins(0,1)[0]
	s._stage_move([src.id])
	check(bell.words == "Attack" and not bell.disabled,"Attack available")
	space()
	await process_frame
	await process_frame
	check(s.rules.state.phase == "formation" and bell.words == "Fight","Attack opens formation")
	if s.rules.state.phase == "formation":
		click()
		await process_frame
		check(s.rules.state.phase == "battle","Bell locks formation")
		var battle = s.confirmation.playback
		if is_instance_valid(battle):
			battle._seek(battle.frames.size()-1,false)
			await process_frame
			await process_frame
			check(bell.words == "Return" and not bell.disabled,"Battle exit enabled on final frame")
			space()
			await process_frame
			check(s.rules.state.phase != "battle","Space returns from battle")
	s.rules.state.phase = "score"
	s.rules.state.winner = -1
	s.render()
	await process_frame
	await process_frame
	check(bell.words == "Next round" and not bell.disabled,"Scoring offers recovery")
	var old_round: int = s.rules.state.round_number
	click()
	await process_frame
	check(s.rules.state.round_number == old_round+1,"Bell accepts scoring sheet")
	slider.value = saved
	Motion.preview.clear()
	app.queue_free()
	for frame in 6: await process_frame
	if failures == 0: print("PASS: table bell click, Space, skip, shop, attack, formation and input guards")
	quit(failures)
