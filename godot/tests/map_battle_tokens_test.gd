extends "res://tests/map_formation_battle_test.gd"

func capture(tag: String) -> void:
	if DisplayServer.get_name()=="headless" or "--capture" not in OS.get_cmdline_user_args(): return
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/token-"+tag+".png"))

func run() -> void:
	root.size = Vector2i(1600,900)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	var lab = screen.attack_lab
	var tuning = screen.hover_preview.tuning
	tuning._panel.show()
	tuning.pages.current_tab = 7
	lab._inputs.Unit[0].select(lab.UNITS.find("Warden"))
	lab._inputs.Might[0].value = 1
	lab.start(screen)
	lab.pause()
	var v = lab._view
	if not check(is_instance_valid(v),"Duel starts"):
		quit(1)
		return
	var seen_gain := false
	var seen_loss := false
	for i in lab._frames.item_count:
		lab._frames.select(i)
		lab._select(i)
		var fx = v.tokens
		if not fx.effects: continue
		var change = fx.changes.front()
		if change[2]:
			seen_gain = true
			var item = change[2].front()
			check(not item[0].card.visible,"No premature new token")
			lab.seek(fx.delay+tuning.attack.token_form_ms*0.00065)
			check(item[0].card.visible and item[0].batch.visible,"Sheet forms in drifting sand")
			check(item[0].card.position.distance_to(item[2]) < item[1].distance_to(item[2]) and not item[0].card.position.is_equal_approx(item[2]),"Glides beneath the fighter while forming")
			await capture("forming")
			lab.seek(fx.delay+tuning.attack.token_form_ms*0.001)
			await capture("beside")
			lab.seek(lab.timeline.max_value)
			check(item[0].card.position.is_equal_approx(item[2]),"Token settles in its own slot")
			await capture("tucked")
		if change[0] and v.attack:
			seen_loss = true
			var item = change[0].front()
			check(v.attack.release > v.attack.contact + tuning.attack.hold_ms*0.001,"Extra shared pause for impact")
			check(is_equal_approx(v._damage_time(v.frames[v.step]),v.attack.release),"Damage waits for unfreeze")
			lab.seek(v.attack.home)
			check(item.card.visible and not item.batch.visible,"Shield present through return")
			if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name()!="headless":
				await capture_discard(lab,fx,item,tuning.attack.token_loss_ms*.001)
				change = v.tokens.changes.front()
				item = change[0].front()
			lab.seek(fx.delay+tuning.attack.token_loss_ms*0.0005)
			check(item.batch.visible,"Spent shield erodes at home")
			check(item.batch is GPUParticles3D and item.batch.get_parent()==v.pieces,"Spent grains independent of the card")
			check(item.batch.material_override.get_shader_parameter("cover_count")>=1,"Fighter masks discarded sand")
			var wind = screen.hover_preview.view.wind
			wind.flow_tick.emit(Vector2.ZERO,Vector2.ONE,Vector2(120,0),70.,.016)
			check(is_equal_approx(item.grains.get_shader_parameter("breeze").x,120.*tuning.attack.token_cursor),"Discard follows cursor wind")
			check(is_equal_approx(item.shadow.get_instance_shader_parameter("order_loss"),item.ink.get_shader_parameter("order_loss")),"Shield contact follows lost print")
			await capture("loss")
			lab.seek(lab.timeline.max_value)
			check(not item.card.visible,"Spent shield gone")
			if change[1]:
				for kept in change[1]: check(kept[0].position.is_equal_approx(kept[2]),"Remaining sheets close the gap")
			lab.seek(0.0)
			check(v.tokens.changes[0][0][0].card.visible,"Rewind restores shield")
			check(not is_instance_valid(item.batch) or item.batch.is_queued_for_deletion(),"Rewind removes loose sand")
			break
	check(seen_gain and seen_loss,"Gain and block exercised")
	# A defeated unit leaves the visible set. Its tokens must still be
	# present at their original location until each discard begins.
	lab._inputs.Unit[0].select(lab.UNITS.find("Sellsword"))
	lab._inputs.Unit[1].select(lab.UNITS.find("Sellsword"))
	lab._inputs.Might[0].value = 2
	lab._inputs.Might[1].value = 2
	lab.start(screen)
	lab.pause()
	var defeat := false
	for i in lab._frames.item_count:
		lab._frames.select(i)
		lab._select(i)
		var fx = lab._view.tokens
		if fx.discarded.size()<2: continue
		defeat = true
		var first = fx.discarded[0]
		var second = fx.discarded[1]
		var home: Vector3 = first.card.global_position
		var start := -1.
		for tick in 160:
			var now := tick/60.
			lab.seek(now)
			if start < 0. and first.released:
				start = now
				check(not second.released,"Second Might waits for the cascade")
			if start >= 0. and now-start >= 0.13:
				check(second.released,"Both Might tokens erode")
				check(home.is_equal_approx(first.card.global_position),"Defeated fighter leaves tokens on the table")
				var fighter = first.card.get_parent()
				first.batch._project_covers()
				var corners = first.batch.material_override.get_shader_parameter("cover_edges")
				var expected: Vector2 = screen.table._face_quad(fighter.global_transform)[0]/root.get_visible_rect().size
				check(Vector2(corners[0].x,corners[0].y).is_equal_approx(expected),"Moving fighter masks grains during the flip")
				await capture("cascade")
				break
			if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name()!="headless":
				await RenderingServer.frame_post_draw
		check(start>=0.,"Defeat starts discard")
		lab.seek(lab.timeline.max_value)
		check(not first.card.visible and not second.card.visible,"The cascade completes")
		lab.seek(0.)
		check(lab._view.tokens.discarded[0].card.visible,"Rewind restores Might")
		var prior_loss: float = tuning.attack.token_loss_ms
		var prior_gap: float = tuning.attack.token_cascade_ms
		tuning.attack.token_loss_ms = 1200.
		tuning.attack.token_cascade_ms = 400.
		lab._refresh()
		lab.seek(lab.timeline.max_value)
		for effect in lab._view.tokens.discarded:
			check(effect.complete and not effect.card.visible,"Full wound delay leaves time for the last long discard")
		tuning.attack.token_loss_ms = prior_loss
		tuning.attack.token_cascade_ms = prior_gap
		break
	check(defeat,"Defeat with multiple Might tokens")
	await lab.restore(screen)
	app.queue_free()
	for i in 6: await process_frame
	if not failures: print("PASS: Warden gain, hit-stop, gap closure, occlusion, defeated Might cascade and rewind")
	quit(failures)

func capture_discard(lab,fx,item,seconds: float) -> void:
	var at := Vector2i(screen.table.cam.unproject_position(item.card.global_position))
	var sheet := Image.create(960,560,false,Image.FORMAT_RGB8)
	var crop := Rect2i(at-Vector2i(120,140),Vector2i(240,280))
	var ticks := [0,4,8,12,16,20,26,38]
	for tick in 39:
		lab.seek(fx.delay+minf(seconds,tick/60.))
		await RenderingServer.frame_post_draw
		if tick not in ticks: continue
		var shot := root.get_texture().get_image()
		shot.convert(Image.FORMAT_RGB8)
		var index := ticks.find(tick)
		sheet.blit_rect(shot,crop,Vector2i(index%4*240,floori(index/4.)*280))
	check(sheet.save_png(ProjectSettings.globalize_path("res://../.playtest/token-live.png"))==OK,"Token strip")
	lab.seek(0.)
