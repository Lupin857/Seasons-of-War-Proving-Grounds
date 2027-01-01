extends "res://tests/map_formation_battle_test.gd"

var rendered := DisplayServer.get_name()!="headless" and "--capture" in OS.get_cmdline_user_args()
const DIR := "res://../.playtest/"

func _record(lab) -> void:
	if not rendered: return
	var strip := Image.create(1760,1320,false,Image.FORMAT_RGB8)
	var times := [0.,.17,.35,.42,.62,.80,1.,.32,.42,.68,.85,1.]
	for i in times.size():
		if i==7 or i==8:
			lab.outcome.select(2 if i==7 else 1)
			lab.replay()
		lab._seek(times[i]/lab.take.duration())
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var frame: Image = lab.stage.get_texture().get_image()
		frame.convert(Image.FORMAT_RGB8)
		frame.resize(440,440,Image.INTERPOLATE_LANCZOS)
		strip.blit_rect(frame,Rect2i(0,0,440,440),Vector2i(i%4*440,i/4*440))
	check(strip.save_png(ProjectSettings.globalize_path(DIR+"standard-takeover.png"))==OK,"Saved preview strip")
	var ui := root.get_texture().get_image()
	check(ui.save_png(ProjectSettings.globalize_path(DIR+"standard-preview.png"))==OK,"Saved preview controls")

func run() -> void:
	Motion.preview = {"animations":false,"battle_sounds":false}
	await stage(Vector2i(1600,900))
	ring()
	for i in 3: await process_frame
	var field = screen.board.root.get_node("Standard1")
	check(field.clock.seat==1 and screen.board.root.has_node("Standard0"),"Defender and other field intact")
	ring()
	for i in 3: await process_frame
	var replay = screen.confirmation.playback
	var pair = replay.showdown
	check(pair.markers[1]==field and pair.markers[0].visible,"Real defender and arriving attacker")
	check(pair.markers[0].position.x<pair.origin.x and pair.markers[1].position.x>pair.origin.x,"Diagonal battle corners")
	if rendered:
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(ProjectSettings.globalize_path(DIR+"standard-battle.png"))==OK,"Battle capture")
	var tuning = screen.hover_preview.tuning
	tuning._panel.show()
	tuning.pages.current_tab = tuning.pages.get_node("Standards").get_index()
	await process_frame
	var lab = tuning.get_node("StandardPreview")
	var state = screen.rules.state
	var board_id: int = state.board.get_instance_id()
	for key in preload("res://map/standard_settings.gd").OPTIONS:
		var slider: HSlider = tuning._sliders[key]
		var saved := slider.value
		slider.value = slider.max_value
		check(is_equal_approx(tuning.standards[key],slider.max_value) and not slider.tooltip_text.is_empty(),"Live F6 "+key)
		slider.value = saved
	for outcome in 3:
		lab.outcome.select(outcome)
		lab.layers.value = 8
		lab.replay()
		var take = lab.take
		if not check(is_instance_valid(take),"Preview starts"):
			quit(1)
			return
		lab._seek(take.strike()/take.duration())
		if outcome!=2:
			var feet: float = take.markers[0].holder.global_position.distance_to(take.markers[1].holder.global_position)
			check(absf(feet-field.RADIUS*(take._size(0)+take._size(1)))<.003,"Feet meet before either falls")
		else:
			lab._seek(.18/take.duration())
			for marker in take.markers: check(marker.holder.basis.y.y<.98,"Both fall together")
		lab._seek(1.)
		for seat in 2:
			check(take.markers[seat].visible==(seat==outcome),"Winner or neutral")
			if seat==outcome:
				check(take.markers[seat].global_position.is_equal_approx(take._home(seat)),"Map landing")
		lab._seek(.0)
		for marker in take.markers: check(marker.visible and marker.holder.rotation.is_zero_approx(),"Reverse restores both")
		lab.looping.button_pressed = true
		lab._toggle()
		lab._process(take.duration()+.5)
		check(lab.time==0. and lab.playing,"Preview loops")
		lab.close()
		await process_frame
	lab.outcome.select(0)
	lab.replay()
	await _record(lab)
	tuning._panel.hide()
	await process_frame
	check(not is_instance_valid(lab.take) and screen.rules.state.board.get_instance_id()==board_id and state.phase=="battle","Preview cleanup leaves battle intact")
	replay._seek(replay.frames.size()-1,false)
	await process_frame
	check(field.is_visible_in_tree() and pair.markers[0].visible,"Both stand until Finish")
	Motion.preview.animations = true
	ring()
	await process_frame
	check(screen.resolving_motion and pair.phase==2,"Finish starts the showdown before rule commit")
	if rendered and is_instance_valid(pair):
		for moment in ["contact","fall"]:
			var at: float = pair.strike()+(.0 if moment=="contact" else .30)
			while is_instance_valid(pair) and pair.elapsed<at: await process_frame
			await RenderingServer.frame_post_draw
			check(root.get_texture().get_image().save_png(ProjectSettings.globalize_path(DIR+"standard-"+moment+".png"))==OK,"Live "+moment)
	mouse(Vector2(900,510),true,true)
	mouse(Vector2(900,510),false,true)
	check(is_equal_approx(pair.speed,tuning.standards.standard_fast),"Second click accelerates")
	await create_timer(1.6).timeout
	check(state.phase!="battle" and not screen.resolving_motion,"Single Finish returns to map")
	Motion.preview.clear()
	if failures==0: print("PASS: diagonal standards, base strike, draw, victory, accelerated Finish, F6 seek and cleanup")
	quit(failures)
