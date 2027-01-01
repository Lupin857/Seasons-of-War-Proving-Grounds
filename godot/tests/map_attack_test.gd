extends "res://tests/map_formation_battle_test.gd"

func run() -> void:
	root.size=Vector2i(1600,900)
	root.content_scale_size=root.size
	var app=Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen=app.map_screen
	var tuning=screen.hover_preview.tuning
	tuning._panel.show()
	for i in tuning.pages.get_tab_count():
		if tuning.pages.get_tab_title(i)=="Attack":tuning.pages.current_tab=i
	var lab=screen.attack_lab
	var original=screen.rules
	var snapshot=original.state.players.duplicate(true)
	lab._inputs.Wounds[0].value=1
	lab._inputs.Gear[0].select(1)
	lab._inputs.Shields[1].value=1
	lab.start(screen)
	if not check(lab.active() and is_instance_valid(lab._view),"Opened duel"):
		quit(1)
		return
	await process_frame
	lab.pause()
	check(lab._view.frames[lab._index].kind=="Fight","Starts with fight")
	check(lab.timeline.max_value>0.0,"Positive timeline")
	lab.seek(lab.timeline.max_value*0.5)
	await process_frame
	await process_frame

	var view = lab._view
	var cam = screen.table.cam
	lab.seek(0.0)
	var rest := Vector2(cam.h_offset,cam.v_offset)
	var first = view.attack.fighters[0]
	var second = view.attack.fighters[1]
	check(first.sheets.size() >= 1,"Test has attachments")
	check(second.weight == 0 and view.attack.strength > 0,"Blocked hit contributes force without recoil")
	lab.seek(view.attack.wind)
	for fighter in view.attack.fighters:
		check(fighter.mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED,"Fighter casts through lunge")
		for sheet in fighter.sheets:
			check(sheet[0].cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED,"Attachments cast through lunge")
	check(first.mesh.position.z > first.start.origin.z and second.mesh.position.z < second.start.origin.z,"Both pull back")
	check(first.mesh.basis.z.y > 0 and second.mesh.basis.z.y < 0,"Owner edges raised")
	lab.seek(view.attack.contact+0.001)
	check(is_zero_approx(first.mesh.basis.z.y) and is_zero_approx(second.mesh.basis.z.y),"Level contact")
	check(is_equal_approx(first.mesh.position.z-second.mesh.position.z,view.L.WORLD_CARD.y),"Card edges meet")
	check(is_zero_approx(first.sheets.front()[0].position.z),"Stack closes")
	check(not is_equal_approx(cam.v_offset,rest.y),"Shared impact impulse")
	lab.seek(view.attack.end)
	for fighter in view.attack.fighters:
		check(fighter.shadow.transform == Transform3D.IDENTITY and not fighter.shadow.has_meta("rest_state"),"Landed shadow restored")
		for sheet in fighter.sheets:
			check(sheet[0].get_node("ContactShadow").visible == sheet[3] and sheet[0].cast_shadow == sheet[2],"Sheet shadow restored")
	check(first.mesh.transform.is_equal_approx(first.start) and second.mesh.transform.is_equal_approx(second.start),"Return to both charge slots")
	check(first.sheets.front()[0].position.is_equal_approx(first.sheets.front()[1]),"Attachment restored")
	lab.seek(view.attack.contact+0.001)
	lab.seek(0.0)
	check(rest.is_equal_approx(Vector2(cam.h_offset,cam.v_offset)),"Camera resets when rewinding")
	tuning.attack_sliders.contact_pitch.value=10
	lab.seek(view.attack.contact+0.001)
	check(view.attack.fighters[0].mesh.basis.z.y > 0,"Contact angle is adjustable")
	var interrupted = view.attack.fighters[0]
	var sheet_state = interrupted.sheets.front()
	view.preview_end()
	check(not interrupted.shadow.has_meta("rest_state"),"Interrupted attack restores shadow material")
	check(sheet_state[0].cast_shadow == sheet_state[2] and sheet_state[0].get_node("ContactShadow").visible == sheet_state[3],"Interrupted attack restores sheet shadows")
	lab.seek(lab.timeline.max_value*0.5)
	var at:float=lab._time
	lab._advance(1.0/60.0)
	check(lab._time>at,"Frame step")
	lab._loop.button_pressed=true
	lab.play()
	lab._tick(lab.timeline.max_value)
	lab.pause()
	check(is_equal_approx(lab._time,at+1.0/60.0),"Loops without drift")
	tuning.attack_changed.emit()
	await process_frame
	for i in lab._frames.item_count:
		lab._select(i)
		lab.seek(lab.timeline.max_value*0.5)
		await process_frame
	lab.start(screen)
	await process_frame
	await lab.restore(screen)
	await process_frame
	check(not lab.active() and screen.rules==original and original.state.players==snapshot,"Restored match")
	check(lab._last.is_empty(),"Synthetic replay never enters history")
	app.queue_free()
	await process_frame
	await process_frame
	if failures==0:print("PASS attack lab")
	quit(failures)

