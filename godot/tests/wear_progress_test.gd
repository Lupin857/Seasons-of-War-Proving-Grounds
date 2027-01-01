extends "res://tests/wear_studio.gd"

var failures := 0

func check(ok:bool,reason:String):
	if not ok:
		print("FAIL ",reason)
		failures += 1

func capture(tag:String):
	for k in 5: await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://../.playtest/wear-duels"+tag+".png")
	check(image.save_png(path) == OK,"Save "+tag)

func start():
	root.size = Vector2i(1920,1080)
	await super.start()
	check(duels.samples.size() == 4,"Four stops")
	check(duels.history.profile(1).get("battles",0)==10,"Ten participation rolls")
	var before: Dictionary = duels.samples.duplicate(true)
	var original: Dictionary = duels.history.profile(1).duplicate(true)
	if original.is_empty() or duels.samples.size() != 4:
		quit(1)
		return
	print("Ten fights ",original)
	tilt = Vector2(8,-12)
	pose()
	await capture("")
	mask = true
	refresh()
	await capture("-mask")
	mask = false
	zoom = 2.5
	refresh()
	await capture("-detail")
	zoom = 1.
	refresh()
	_jump_to_wear()
	await process_frame
	check(scroll.scroll_vertical > 0,"Jump to battle controls")
	_jump_to_wear()
	await process_frame
	check(scroll.scroll_vertical == 0,"Return to battle controls")
	for i in 4:
		var p = duels.panels[i]
		check(p.stage.stock.get_instance_shader_parameter("wear_seed") == duels.panels[0].stage.stock.get_instance_shader_parameter("wear_seed"),"Matched base seed")
		check(p.stage.stock.rotation == duels.panels[0].stage.stock.rotation,"Matched tilt")
		check(p.stage.key.light_energy == duels.panels[0].stage.key.light_energy,"Matched light")
		if i > 0: check(duels.samples[p.n][1].get("battles",0) == p.n,"Snapshot at "+str(p.n))
	for i in 4:
		duels.inspect(i)
		tilt = Vector2(8,-12)
		pose()
		for f in 5: await RenderingServer.frame_post_draw
		var shot: Image = duels.panels[0].stage.get_texture().get_image()
		check(shot.save_png(ProjectSettings.globalize_path("res://../.playtest/wear-card-%d.png" % duels.STOPS[i])) == OK,"Card export")
		duels.inspect(0)
	duels.select_view(duels.LAND)
	check(duels.panels[0].stage.stock.mesh == Tile.meshes[true],"Battlefield uses battlefield stock")
	await capture("-field")
	duels.select_view(duels.COMPARE)
	reset_view()
	await capture("-flat")
	var old := duels.right.selected
	duels.right.select(duels.names.find("Fencer"))
	duels.advance(1)
	await capture("-live")
	check(duels.history.profile(1).battles == 11,"Change opponent and continue")
	check(duels.samples == before,"Stable historical stops")
	duels.restart(0)
	check(duels.history.profile(1).is_empty(),"Reset")
	duels.right.select(old)
	duels.advance(10)
	duels.switch_view.pressed.emit()
	check(duels.viewing.selected == duels.COMPARE,"Jump from live to comparison")
	check(duels.history.profile(1)==original,"Reproducible seeded progression")
	sliders.wear_hit.value = 100.
	check(duels.history.profile(1).scratches.size() >= 10,"Force scratches")
	restore()
	check(duels.history.profile(1)==original,"Restore controls")
	duels.select_view(duels.LIBRARY)
	check(photo.visible,"Classic viewer")
	print("PASS: wear progress comparison, checkpoints and duel" if not failures else "FAIL: wear progress")
	quit(failures)
