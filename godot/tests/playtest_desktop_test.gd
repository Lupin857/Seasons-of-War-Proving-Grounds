extends SceneTree

# Run with a real renderer. All captures and sample notes go to an isolated test folder.
var failures := 0

func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", reason)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var tmp := OS.get_environment("TEMP").path_join("oasis-playtest-" + str(OS.get_process_id()))
	if OS.get_cmdline_user_args().size(): tmp = OS.get_cmdline_user_args()[0]
	var app = load("res://playtest/desktop.tscn").instantiate()
	root.add_child(app)
	for i in 14: await process_frame
	var chat = app.get_node("Playtest")
	chat.reports = load("res://playtest/reports.gd").new(tmp)
	var game = app.map_screen.rules
	var before: String = JSON.stringify([game.state.phase,game.state.active,game.state.board.stacks,game.state.players])
	print("Running on ", RenderingServer.get_current_rendering_method())
	await chat.open(true)
	for i in 6: await process_frame
	check(paused and chat.backdrop.visible and chat.frame != null, "F8 pauses and captures")
	check(chat.frame.get_size() == root.size,"Capture matches the window")
	check(chat.view.phase == "planning" and chat.view.round == 2, "Visible view")
	check(not JSON.stringify(chat.view).contains("Drifter") and not chat.view.has("players"), "Private data omitted")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = chat.preview.size/2
	chat._point(click)
	check(chat.view.pin_percent_from_top_left == [50.0,50.0],"Pin accounts for letterboxing")
	chat.draft.text = "What is the line between these cards?"
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(tmp)
	root.get_texture().get_image().save_png(tmp.path_join("panel.png"))
	chat.submit(false)
	var dir: String = chat.reports.last_dir
	check(FileAccess.file_exists(dir.path_join("frame.png")), "Saved game frame")
	var note = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("note.json")))
	check(note.action=="local" and note.recent.is_empty() and not chat.reports.waiting, "No network on save")
	chat.close()
	check(not paused and before == JSON.stringify([game.state.phase,game.state.active,game.state.board.stacks,game.state.players]), "Opening the panel preserves match state")
	chat.open(false)
	for i in 3: await process_frame
	check(not chat.attach.button_pressed and chat.frame==null, "Text mode never reuses the image")
	chat.draft.text="Local only"
	chat.submit(false)
	check(not FileAccess.file_exists(chat.reports.last_dir.path_join("frame.png")), "No image saved for text")
	# A child process exercises the real bridge handoff without a model call.
	var fixture := tmp.path_join("stub-" + str(Time.get_ticks_usec()))
	DirAccess.make_dir_recursive_absolute(fixture.path_join("tools"))
	var fake := FileAccess.open(fixture.path_join("tools/playtest.cjs"), FileAccess.WRITE)
	fake.store_string("""
const fs=require('fs'), dir=__dirname+'/../.playtest/reports/'+process.argv[2]+'/';
const note=JSON.parse(fs.readFileSync(dir+'note.json','utf8'));
const output=note.message==='fail'?{error:'test offline'}:{reply:'Test response '.repeat(180)};
fs.writeFileSync(dir+'reply.tmp',JSON.stringify(output));
fs.renameSync(dir+'reply.tmp',dir+'reply.json');
""")
	fake.close()
	chat.reports = load("res://playtest/reports.gd").new(fixture)
	chat.draft.text = "Test"
	chat.submit(true)
	check(chat.reports.waiting,"Bridge started")
	chat.close()
	for i in 80:
		if not chat.reports.waiting: break
		await create_timer(0.05).timeout
	chat.open(false)
	for i in 6: await process_frame
	check(chat.log_view.get_parsed_text().contains("Test response") and not chat.reports.waiting,"Asynchronous reply")
	check(chat.send.get_global_rect().end.y <= root.get_visible_rect().end.y,"Long replies scroll inside the panel")
	chat.draft.text = "fail"
	chat.submit(true)
	for i in 80:
		if not chat.reports.waiting: break
		await create_timer(0.05).timeout
	check(chat.draft.text=="fail" and chat.status.text.contains("test offline"),"Error restores draft")
	check(chat.reports.recent.size()==1,"Only successful replies go into context")
	chat.close()
	if failures == 0: print("PASS desktop playtest")
	quit(1 if failures else 0)
