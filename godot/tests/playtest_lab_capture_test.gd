extends SceneTree

var screen
var panel
var tuning
var failed := false

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, description: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL: ",description)

func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event,true)
	event.pressed = false
	root.push_input(event,true)

func capture(tag: String, lab, visible: bool) -> void:
	var rules = screen.rules
	var tab: int = tuning.pages.current_tab
	if tuning.is_open() != visible: key(KEY_F6)
	await process_frame
	check(tuning.is_open() == visible and lab.active(),tag+" visibility and test")
	key(KEY_F8)
	var t: float = screen.attack_lab._time
	var opening_time: float = screen.opening.elapsed
	for i in 5: await process_frame
	check(paused and panel.backdrop.visible and panel.frame != null and panel.attach.button_pressed,tag+" captures")
	check(screen.opening.elapsed == opening_time and screen.attack_lab._time == t,tag+" freezes")
	if panel.frame and not visible:
		panel.frame.save_png(ProjectSettings.globalize_path("res://../.playtest/clean-"+tag+".png"))
	key(KEY_ESCAPE)
	await process_frame
	check(not paused and not panel.backdrop.visible and screen.rules == rules and lab.active(),tag+" resumes")
	if not visible: key(KEY_F6)
	check(tuning.is_open() and tab == tuning.pages.current_tab,tag+" same tab")

func run() -> void:
	root.size = Vector2i(1600,900)
	var app = load("res://playtest/desktop.tscn").instantiate()
	root.add_child(app)
	for i in 14: await process_frame
	screen = app.map_screen
	panel = app.get_node("Playtest")
	tuning = screen.hover_preview.tuning
	var original = screen.rules
	key(KEY_F6)
	for tag in ["Opening","Shop","Battle","Attack"]:
		for i in tuning.pages.get_tab_count():
			if tuning.pages.get_tab_title(i)==tag: tuning.pages.current_tab=i
		await process_frame
		var lab
		match tag:
			"Opening":
				lab = screen.opening
				lab.preview(screen)
				lab.playing = false
				lab.seek(screen,0.78)
			"Shop":
				lab = screen.shop_lab
				lab.start(screen,0)
			"Battle":
				lab = screen.battle_lab
				lab.start(screen,0)
			"Attack":
				lab = screen.attack_lab
				lab.start(screen)
		for i in 4: await process_frame
		await capture(tag,lab,true)
		await capture(tag,lab,false)
		if tag == "Opening":
			check(not lab.playing and is_equal_approx(lab.elapsed,0.78),"Paused opening holds position")
			tuning._panel.hide()
			key(KEY_F7)
			check(panel.backdrop.visible and panel.frame == null,"F7 note in opening")
			key(KEY_ESCAPE)
			key(KEY_F6)
			lab.finish(screen)
		else: await lab.restore(screen)
		for i in 4: await process_frame
		check(screen.rules == original,tag+" explicit exit restores match")
		if failed: break
	app.queue_free()
	for i in 8: await process_frame
	if not failed: print("PASS: F6 hide/reopen and F8 capture in Opening, Shop, Battle and Attack")
	quit(1 if failed else 0)

