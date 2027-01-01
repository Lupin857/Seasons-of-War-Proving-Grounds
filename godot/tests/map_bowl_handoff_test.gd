extends "res://tests/map_bowl_benchmark.gd"

func run() -> void:
	seed(540314)
	rigid = true
	root.size = Vector2i(1600,900)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen._reset_fixture(true)
	screen.pending_ai = true
	await create_timer(2.).timeout
	await _prepare(5)
	var sheet := Image.create(1200,400,false,Image.FORMAT_RGB8)
	for seat in 2:
		var center: Vector2 = screen.base_badges[seat].get_global_rect().get_center()
		var crop := Rect2i((Vector2i(center)-Vector2i(100,100)).clamp(Vector2i.ZERO,root.size-Vector2i(200,200)),Vector2i(200,200))
		var bowl = screen.tabletop.bowls[seat]
		var frames: Array[Image] = []
		for tick in 480:
			if tick in [0,7,11]: _gesture(seat,[0,7,11].find(tick))
			await RenderingServer.frame_post_draw
			if tick==10: check(_active(bowl),"Active drag")
			if tick<20: continue
			frames.append(root.get_texture().get_image().get_region(crop))
			if frames.size()>5: frames.pop_front()
			if not _active(bowl):
				await RenderingServer.frame_post_draw
				frames.append(root.get_texture().get_image().get_region(crop))
				print("Handoff seat ",seat," tick ",tick)
				break
		check(frames.size()==6,"Observed handoff")
		for i in frames.size():
			frames[i].convert(Image.FORMAT_RGB8)
			sheet.blit_rect(frames[i],Rect2i(0,0,200,200),Vector2i(i*200,seat*200))
	check(sheet.save_png(ProjectSettings.globalize_path(DIR+"bowl-handoff.png"))==OK,"Handoff strip")
	app.queue_free()
	for f in 4: await process_frame
	if not failures: print("PASS: bowl handoff")
	quit(failures)
