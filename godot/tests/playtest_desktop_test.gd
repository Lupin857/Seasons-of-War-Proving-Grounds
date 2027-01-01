extends SceneTree

# Run with a real renderer. All captures and sample notes go to an isolated test folder.
var failures := 0

func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", reason)

func _initialize() -> void:
	call_deferred("_run")

func press_key(code: Key, control := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.ctrl_pressed = control
	event.pressed = true
	root.push_input(event, true)

func mouse(point: Vector2, down: bool, motion: bool) -> void:
	var event: InputEventMouse
	if motion:
		event = InputEventMouseMotion.new()
		event.relative = point - root.get_mouse_position()
	else:
		event = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
	event.position = point
	event.global_position = point
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	root.push_input(event, true)

func _run() -> void:
	var tmp := OS.get_environment("TEMP").path_join("oasis-playtest-" + str(OS.get_process_id()))
	var args := OS.get_cmdline_user_args()
	if not args.is_empty() and args[0].is_absolute_path(): tmp = args[0]
	var app = load("res://playtest/desktop.tscn").instantiate()
	root.add_child(app)
	for i in 14: await process_frame
	var panel = app.get_node("Playtest")
	panel.reports = load("res://playtest/reports.gd").new(tmp)
	var game = app.map_screen.rules
	var before: String = JSON.stringify([game.state.phase,game.state.active,game.state.board.stacks,game.state.players])
	print("Running on ", RenderingServer.get_current_rendering_method())
	press_key(KEY_F8)
	for i in 6: await process_frame
	check(paused and panel.backdrop.visible and panel.frame != null, "F8 pauses and captures")
	check(panel.frame.get_size() == root.size,"Capture matches the window")
	check(panel.view.phase == "planning" and panel.view.round == 2, "Visible view")
	check(not JSON.stringify(panel.view).contains("Drifter") and not panel.view.has("players"), "Private data omitted")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = panel.preview.size/2
	panel._point(click)
	check(panel.view.pin_percent_from_top_left == [50.0,50.0],"Pin accounts for letterboxing")
	panel.draft.text = "What is the line between these cards?"
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(tmp)
	root.get_texture().get_image().save_png(tmp.path_join("panel.png"))
	panel.save.pressed.emit()
	var dir: String = panel.reports.last_dir
	check(FileAccess.file_exists(dir.path_join("frame.png")), "Saved game frame")
	var note = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("note.json")))
	check(note.action=="local" and note.recent.is_empty(), "Save note stays local")
	check(note.image and note.view.pin_percent_from_top_left == [50.0,50.0], "Marked screenshot saved")
	check(panel.draft.text.is_empty() and panel.log_view.get_parsed_text().contains(note.message), "Catalog shows the note")
	panel.attach.button_pressed = false
	panel.draft.text = "Exclude this screenshot"
	panel.save.pressed.emit()
	var unmarked = JSON.parse_string(FileAccess.get_file_as_string(panel.reports.last_dir.path_join("note.json")))
	check(not unmarked.image and not unmarked.view.has("pin_percent_from_top_left"), "Unchecking screenshot removes image and mark")
	check(not FileAccess.file_exists(panel.reports.last_dir.path_join("frame.png")), "Excluded image stays out of the archive")
	press_key(KEY_ESCAPE)
	check(not paused and before == JSON.stringify([game.state.phase,game.state.active,game.state.board.stacks,game.state.players]), "Opening the panel preserves match state")
	press_key(KEY_F7)
	for i in 3: await process_frame
	check(paused and panel.backdrop.visible, "F7 opens notes")
	check(not panel.attach.button_pressed and panel.frame==null, "Text mode never reuses the image")
	panel.draft.text="Local only"
	panel.save.pressed.emit()
	var text_dir: String = panel.reports.last_dir
	var text_note = JSON.parse_string(FileAccess.get_file_as_string(text_dir.path_join("note.json")))
	check(text_dir != dir and text_note.action == "local" and text_note.message == "Local only", "Save button files a new local note")
	check(not FileAccess.file_exists(text_dir.path_join("frame.png")), "No image saved for text")
	check(panel.note_count == 3, "Session catalog contains three saved notes")
	press_key(KEY_ENTER, true)
	check(panel.reports.last_dir == text_dir and panel.note_count == 3, "An empty draft cannot duplicate a note")
	panel.draft.text = "Keep this draft"
	var archive: String = panel.reports.archive
	panel.reports.archive = text_dir.path_join("note.json")
	panel.submit(false)
	check(panel.draft.text == "Keep this draft" and panel.note_count == 3, "Save failure preserves draft")
	panel.reports.archive = archive
	# Exercise delivery with a local stand-in, including failed sends.
	var fixture := tmp.path_join("stub-" + str(Time.get_ticks_usec()))
	var presets = preload("res://map/tabletop_defaults.gd")
	var path: String = fixture.path_join("godot").path_join(presets.FILE)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var seed := FileAccess.open(path, FileAccess.WRITE)
	seed.store_string(FileAccess.get_file_as_string("res://" + presets.FILE))
	seed.close()
	var prior_settings: Dictionary = presets.read(path)
	DirAccess.make_dir_recursive_absolute(fixture.path_join("tools"))
	var fake := FileAccess.open(fixture.path_join("tools/playtest.cjs"), FileAccess.WRITE)
	fake.store_string("""
const fs=require('fs'), dir=__dirname+'/../.playtest/reports/'+process.argv[2]+'/';
const note=JSON.parse(fs.readFileSync(dir+'note.json','utf8'));
const output=note.message==='fail'?{error:'test offline'}:{received:true,category:'interaction',reply:'HIDDEN_TEXT'};
fs.writeFileSync(dir+'reply.tmp',JSON.stringify(output));
fs.renameSync(dir+'reply.tmp',dir+'reply.json');
""")
	fake.close()
	panel.reports = load("res://playtest/reports.gd").new(fixture)
	panel.draft.text = "Delivery test"
	press_key(KEY_ENTER, true)
	check(panel.reports.waiting and panel.send.disabled, "Ctrl + Enter sends once")
	var sent = JSON.parse_string(FileAccess.get_file_as_string(panel.reports.last_dir.path_join("note.json")))
	check(sent.action == "send" and sent.recent.is_empty(), "Only the current report is sent")
	panel.close()
	for i in 80:
		if not panel.reports.waiting: break
		await create_timer(0.05).timeout
	press_key(KEY_F7)
	for i in 3: await process_frame
	var catalog: String = panel.log_view.get_parsed_text()
	check(not panel.reports.waiting and catalog.contains("Received") and catalog.contains("Delivery test"), "Catalog retains delivery status")
	check(not catalog.contains("HIDDEN_TEXT") and not catalog.contains("interaction"), "Only status appears with the note")
	panel.draft.text = "fail"
	panel.send.pressed.emit()
	for i in 80:
		if not panel.reports.waiting: break
		await create_timer(0.05).timeout
	check(panel.draft.text == "fail" and panel.status.text.contains("test offline"), "Delivery failure restores draft")
	panel.close()
	var screen = app.map_screen
	press_key(KEY_F6)
	for i in 4: await process_frame
	var tuning = screen.hover_preview.tuning
	check(is_instance_valid(panel.settings_button) and panel.settings_button.is_visible_in_tree(),"F6 desktop send action")
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(tmp.path_join("settings.png"))
	tuning._sliders.hover.value = 205
	var keys := {}
	var tab_indices := {}
	for index in tuning.pages.get_tab_count():
		tuning.pages.current_tab = index
		var values: Dictionary = tuning.current_settings()
		var tab_name: String = tuning.pages.get_current_tab_control().name
		if tab_name == "Performance":
			check(values.is_empty() and not tuning._copy.get_parent().visible, "Performance has no savable settings")
			continue
		tab_indices[tab_name] = index
		check(values == prior_settings[tab_name] if tab_name != "Hover" else values.hover == 205, "Correct settings for " + tab_name)
		check(values.keys().size() == prior_settings[tab_name].size(),"Complete settings for " + tab_name)
		for key in values:
			check(prior_settings[tab_name].has(key),"Only active tab values sent")
			keys[tab_name + "/" + key] = true
	check(keys.size() == tuning._sliders.size() + tuning.attack_sliders.size(),"All sliders covered")
	check(tab_indices.size() == prior_settings.size(), "All settings tabs accessible")
	tuning.pages.current_tab = tab_indices.Opening
	tuning._sliders.paper_ms.value = 2700
	check(tuning.current_settings().paper_ms == 2700, "Opening timing is adjustable")
	tuning._reset()
	check(tuning.current_settings() == prior_settings.Opening, "Opening reset is isolated")
	tuning.pages.current_tab = tab_indices.Attack
	tuning.attack_sliders.lift.value = 11
	tuning.attack_sliders.return_ms.value = 245
	tuning.attack_sliders.slam_on.button_pressed = false
	var attack_values: Dictionary = tuning.current_settings()
	check(attack_values.lift == 11 and attack_values.return_ms == 245 and attack_values.slam_on == 0,"Independent numeric Attack values")
	check(panel.reports.save_tab("Attack",attack_values),"Save Attack independently")
	check(presets.read(path)["Card Motion"] == prior_settings["Card Motion"],"Attack preserves shared key names on Card Motion")
	prior_settings.Attack = attack_values
	tuning.attack_sliders.slam_on.button_pressed = true
	tuning._reset()
	check(not tuning.attack_sliders.slam_on.button_pressed and tuning.attack == attack_values,"Saved Attack switch restored")
	tuning.pages.current_tab = tab_indices.Hover
	panel.settings_button.pressed.emit()
	var settings_dir: String = panel.reports.last_dir
	panel.settings_button.pressed.emit()
	check(panel.reports.waiting and panel.settings_button.disabled and panel.reports.last_dir == settings_dir,"One send at a time")
	var report = JSON.parse_string(FileAccess.get_file_as_string(settings_dir.path_join("note.json")))
	var snapshot = JSON.parse_string(report.message.trim_prefix("Oasis Hover "))
	check(not report.image and report.action == "send" and not report.message.contains("fail"),"F6 sends settings without screenshot or draft")
	check(snapshot.hover == 205 and not snapshot.has("density") and snapshot.size() == tuning.current_settings().size(),"Live settings for Hover only")
	for i in 80:
		if not panel.reports.waiting: break
		await create_timer(0.05).timeout
	check(panel.settings_button.text == "Applied + sent" and panel.draft.text == "fail" and not paused,"F6 receipt preserves draft and play")
	var saved: Dictionary = presets.read(path)
	check(report.view.defaults_saved and saved.Hover.hover == 205,"Sent value survives disk reload")
	for tab in prior_settings:
		if tab != "Hover": check(saved[tab] == prior_settings[tab],"Sending Hover preserves " + tab)
	tuning._sliders.hover.value = 300
	tuning._reset()
	check(tuning.timings.hover == 205,"Reset uses sent defaults")
	check(not panel.reports.save_tab("Hover",{"hover":50}) and presets.read(path) == saved,"Partial payload cannot replace defaults")
	for tab in ["Sand","Shop","Selection FX","Card Motion","Camera"]:
		var values: Dictionary = saved[tab].duplicate()
		var key: String = {"Sand":"density","Shop":"tray_drag_ms","Selection FX":"glow","Card Motion":"grip","Camera":"angle"}[tab]
		values[key] = 785 if tab == "Shop" else (0.35 if tab == "Card Motion" else 1.65)
		check(panel.reports.save_tab(tab,values),"Persist " + tab)
		saved[tab] = values
		check(presets.read(path) == saved,"Reload all settings after " + tab)
	var fresh = load("res://map/mirage_tuning.gd").new()
	check(fresh.shop == saved.Shop and fresh.camera == saved.Camera and fresh.timings == saved.Hover.merged(saved.Sand) and fresh.attack == saved.Attack,"Fresh F6 instance uses saved values")
	fresh.free()
	tuning._sliders.hover.value = 150
	press_key(KEY_F6)
	var order = screen.hand_meshes[0].back()
	var start: Vector2 = order.rect.get_center()
	var target: Vector2 = screen.field_cards[0].rect.get_center()
	mouse(start, false, true)
	mouse(start, true, false)
	mouse(start + Vector2.UP * 28, true, true)
	mouse(target, true, true)
	await create_timer(0.45).timeout
	check(root.gui_is_dragging() and screen.hovered_destination == 0, "Drag over legal drop target")
	press_key(KEY_F8)
	check(panel.in_capture and root.gui_is_dragging(), "Keep lifted card through capture")
	mouse(target, false, false)
	for i in 5: await process_frame
	check(panel.backdrop.visible and panel.frame != null and panel.attach.button_pressed, "Capture mid-drag")
	check(not root.gui_is_dragging() and screen.drag_mesh == null, "Capture ends drag safely")
	if panel.frame: panel.frame.save_png(tmp.path_join("drag.png"))
	press_key(KEY_ESCAPE)
	await create_timer(0.6).timeout
	check(before == JSON.stringify([game.state.phase,game.state.active,game.state.board.stacks,game.state.players]), "F8 over legal destination spends no order")
	if failures == 0: print("PASS desktop playtest")
	quit(1 if failures else 0)
